import ARKit
import CoreImage
import CoreMotion
import ImageIO
import RealityKit

/// Everything known about one saved photo. Written next to it as JSON.
struct FrameRecord: Codable {
    var index: Int
    var photo: String
    var depth: String?
    var confidence: String?
    var depthWidth: Int
    var depthHeight: Int
    var width: Int
    var height: Int
    /// Camera position and direction, 16 numbers, column by column.
    var pose: [Float]
    /// Lens values scaled to the saved photo, 9 numbers, column by column.
    var intrinsics: [Float]
    var gravity: [Float]
    var angleDegrees: Float
    var elevationDegrees: Float
    var distanceMetres: Float
    var time: Double
    var highResolution: Bool
}

enum FrameStore {
    /// Half of the usual 4032, to keep memory low while building on the phone.
    static let longSide: CGFloat = 2016

    enum StoreError: Error { case noBuffer, noColourSpace, noPhotos }

    static func save(index: Int, frame: ARFrame, depthData: ARDepthData?, angle: Float, elevation: Float,
                     distance: Float, highResolution: Bool) throws -> FrameRecord {
        let name = String(format: "%03d", index)
        let buffer = frame.capturedImage
        let fullWidth = CGFloat(CVPixelBufferGetWidth(buffer)), fullHeight = CGFloat(CVPixelBufferGetHeight(buffer))
        let scale = min(1, longSide / max(fullWidth, fullHeight))
        let properties: [String: Any] = [
            kCGImagePropertyOrientation as String: Int(CGImagePropertyOrientation.right.rawValue),
            kCGImagePropertyExifDictionary as String: frame.exifData
        ]
        let image = CIImage(cvPixelBuffer: buffer)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .settingProperties(properties)
        guard let space = CGColorSpace(name: CGColorSpace.displayP3) else { throw StoreError.noColourSpace }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try FrameMath.context.writeHEIFRepresentation(
            of: image, to: Folders.photos.appending(path: name + ".heic"),
            format: .RGBA8, colorSpace: space, options: [quality: 0.9])

        var record = FrameRecord(
            index: index, photo: name + ".heic", depth: nil, confidence: nil, depthWidth: 0, depthHeight: 0,
            width: Int(image.extent.width), height: Int(image.extent.height),
            pose: flat(frame.camera.transform), intrinsics: [], gravity: [],
            angleDegrees: angle, elevationDegrees: elevation, distanceMetres: distance,
            time: frame.timestamp, highResolution: highResolution)

        let k = frame.camera.intrinsics
        let shrink = Float(CGFloat(record.width) / frame.camera.imageResolution.width)
        record.intrinsics = [k[0] * shrink, k[1] * shrink, SIMD3(k[2].x * shrink, k[2].y * shrink, 1)]
            .flatMap { [$0.x, $0.y, $0.z] }
        let gravity = FrameMath.gravity(frame.camera)
        record.gravity = [gravity.x, gravity.y, gravity.z]

        if let depthData {
            let map = depthData.depthMap
            record.depthWidth = CVPixelBufferGetWidth(map)
            record.depthHeight = CVPixelBufferGetHeight(map)
            record.depth = name + "-depth.bin"
            try bytes(of: map, perPixel: 4).write(to: Folders.data.appending(path: name + "-depth.bin"))
            if let confidence = depthData.confidenceMap {
                record.confidence = name + "-confidence.bin"
                try bytes(of: confidence, perPixel: 1).write(to: Folders.data.appending(path: name + "-confidence.bin"))
            }
        }
        // The record goes last, so an interrupted save never leaves a record without its files.
        try JSONEncoder().encode(record).write(to: Folders.data.appending(path: name + ".json"), options: .atomic)
        return record
    }

    static func records() -> [FrameRecord] {
        Folders.files(in: Folders.data).filter { $0.pathExtension == "json" }.compactMap {
            guard let data = try? Data(contentsOf: $0) else { return nil }
            return try? JSONDecoder().decode(FrameRecord.self, from: data)
        }
    }

    static func sample(_ record: FrameRecord) -> PhotogrammetrySample? {
        // Core Image leaves the picture landscape here, which matches the depth map.
        guard let image = CIImage(contentsOf: Folders.photos.appending(path: record.photo)),
              let buffer = FrameMath.makeBuffer(width: Int(image.extent.width), height: Int(image.extent.height),
                                                format: kCVPixelFormatType_32BGRA) else {
            TestLog.shared.write("Could not read photo \(record.photo)")
            return nil
        }
        FrameMath.context.render(image, to: buffer)
        var sample = PhotogrammetrySample(id: record.index, image: buffer)
        sample.metadata = image.properties
        sample.orientation = .right
        if record.gravity.count == 3 {
            sample.gravity = CMAcceleration(x: Double(record.gravity[0]), y: Double(record.gravity[1]), z: Double(record.gravity[2]))
        }
        if let name = record.depth {
            sample.depthDataMap = readBuffer(name, record.depthWidth, record.depthHeight, 4, kCVPixelFormatType_DepthFloat32)
        }
        if let name = record.confidence {
            sample.depthConfidenceMap = readBuffer(name, record.depthWidth, record.depthHeight, 1, kCVPixelFormatType_OneComponent8)
        }
        return sample
    }

    private static func flat(_ m: simd_float4x4) -> [Float] {
        [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
    }

    /// Copies row by row, because buffers often carry padding at the end of each row.
    private static func bytes(of buffer: CVPixelBuffer, perPixel: Int) throws -> Data {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw StoreError.noBuffer }
        let row = CVPixelBufferGetWidth(buffer) * perPixel
        var data = Data(capacity: row * CVPixelBufferGetHeight(buffer))
        for y in 0..<CVPixelBufferGetHeight(buffer) {
            data.append(base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt8.self), count: row)
        }
        return data
    }

    private static func readBuffer(_ name: String, _ width: Int, _ height: Int, _ perPixel: Int, _ format: OSType) -> CVPixelBuffer? {
        guard let data = try? Data(contentsOf: Folders.data.appending(path: name)), data.count == width * height * perPixel,
              let buffer = FrameMath.makeBuffer(width: width, height: height, format: format) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let row = width * perPixel
        data.withUnsafeBytes { source in
            for y in 0..<height {
                memcpy(base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)), source.baseAddress!.advanced(by: y * row), row)
            }
        }
        return buffer
    }
}
