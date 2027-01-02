import CoreImage
import Vision

/// Where to look for the object in one picture. Positions are upright, from the top left.
struct Aim: Sendable {
    var seed: CGPoint
    /// Parts the user added or left out with Fix outline.
    var added: [CGPoint] = []
    var removed: [CGPoint] = []
}

/// Apple's on-device tool that finds an object from a tap.
enum ObjectFinder {
    typealias Quality = GenerateIterativeSegmentationRequest.QualityLevel

    enum FinderError: Error { case noBuffer, downloadStalled }

    static let context = CIContext(options: [.cacheIntermediates: false])

    /// Nil when there is nothing to outline at that spot.
    static func find(in image: CVPixelBuffer, aim: Aim, quality: Quality) async throws -> CGImage? {
        // Vision gets an already upright picture, so there's no doubt about which way its positions run.
        var picture = CIImage(cvPixelBuffer: image).oriented(.right)
        let scale = 1024 / max(picture.extent.width, picture.extent.height)
        picture = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        picture = picture.transformed(by: CGAffineTransform(translationX: -picture.extent.minX, y: -picture.extent.minY))
        guard let buffer = PixelBuffers.make(width: Int(picture.extent.width), height: Int(picture.extent.height),
                                             format: kCVPixelFormatType_32BGRA) else { throw FinderError.noBuffer }
        context.render(picture, to: buffer)

        let request = GenerateIterativeSegmentationRequest(seedPoint: vision(aim.seed))
        request.qualityLevel = quality
        // Vision allows 13 points in all, and one is the seed.
        let inPicture: (CGPoint) -> Bool = { (0...1).contains($0.x) && (0...1).contains($0.y) }
        for point in aim.added.filter(inPicture).prefix(6) { try request.addIncludedPoint(vision(point)) }
        for point in aim.removed.filter(inPicture).prefix(6) { try request.addExcludedPoint(vision(point)) }
        let observation = try await ImageRequestHandler(buffer, orientation: .up).perform(request)
        return try observation?.cgImage
    }

    /// Vision counts from the lower left, so y flips here and nowhere else.
    private static func vision(_ point: CGPoint) -> NormalizedPoint { NormalizedPoint(x: point.x, y: 1 - point.y) }

    /// Downloads the tool the first time. `waiting` is called once if there is something to wait for.
    static func prepare(waiting: @Sendable () async -> Void) async throws {
        let request = GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: 0.5, y: 0.5))
        var told = false
        for _ in 0..<300 {
            try Task.checkCancellation()
            switch await request.assetStatus {
            case .ready:
                AppLog.shared.write("Outline tool ready.")
                return
            case .error(let error):
                throw error
            case .notReady:
                if !told { await waiting(); told = true }
                AppLog.shared.write("Downloading the outline tool.")
                try await request.downloadAssets()
            default:
                if !told { await waiting(); told = true }
            }
            try await Task.sleep(for: .seconds(1))
        }
        throw FinderError.downloadStalled
    }
}

enum PixelBuffers {
    static func make(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attributes, &buffer)
        return buffer
    }
}
