import CoreImage
import CoreMotion
import ImageIO
import RealityKit

/// Everything known about one saved photo, written next to it.
struct PhotoRecord: Codable, Sendable {
    var index: Int
    /// 1, or 2 after the object was turned over.
    var round: Int
    var tick: Int
    var width: Int
    var height: Int
    var depthWidth = 0
    var depthHeight = 0
    /// Camera position and direction, 16 numbers, column by column.
    var pose: [Float]
    /// Lens values scaled to the saved photo, 9 numbers, column by column.
    var intrinsics: [Float]
    var gravity: [Float]
    var time: Double
}

/// Saves photos as they are taken, so an interruption can't lose the scan, and reads them back for building.
struct PhotoStore: Sendable {
    let folder: URL

    /// Half of the usual 4032, to keep memory low while building on the phone.
    static let longSide: CGFloat = 2016

    enum StoreError: Error { case noBuffer, noColourSpace }

    private func file(_ index: Int, _ ending: String) -> URL {
        folder.appending(path: String(format: "%03d", index) + ending)
    }

    func save(_ frame: FrameSnapshot, mask: CGImage, index: Int, round: Int, tick: Int) throws {
        let full = CGSize(width: CVPixelBufferGetWidth(frame.image), height: CVPixelBufferGetHeight(frame.image))
        let scale = min(1, Self.longSide / max(full.width, full.height))
        let picture = CIImage(cvPixelBuffer: frame.image)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .settingProperties([kCGImagePropertyOrientation as String: Int(CGImagePropertyOrientation.right.rawValue),
                                kCGImagePropertyExifDictionary as String: frame.exif])
        guard let colour = CGColorSpace(name: CGColorSpace.displayP3) else { throw StoreError.noColourSpace }
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try ObjectFinder.context.writeHEIFRepresentation(of: picture, to: file(index, ".heic"), format: .RGBA8,
                                                         colorSpace: colour, options: [quality: 0.9])
        try ObjectFinder.context.writePNGRepresentation(of: CIImage(cgImage: mask), to: file(index, "-mask.png"),
                                                        format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())

        let k = frame.pose.intrinsics, shrink = Float(picture.extent.width / frame.pose.resolution.width)
        let gravity = frame.pose.gravity, m = frame.pose.transform
        var record = PhotoRecord(
            index: index, round: round, tick: tick, width: Int(picture.extent.width), height: Int(picture.extent.height),
            pose: [m.columns.0, m.columns.1, m.columns.2, m.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] },
            intrinsics: [k[0].x * shrink, 0, 0, 0, k[1].y * shrink, 0, k[2].x * shrink, k[2].y * shrink, 1],
            gravity: [gravity.x, gravity.y, gravity.z], time: frame.time)
        if let depth = frame.depth, frame.isDepthAligned {
            record.depthWidth = CVPixelBufferGetWidth(depth)
            record.depthHeight = CVPixelBufferGetHeight(depth)
            try bytes(of: depth, perPixel: 4).write(to: file(index, "-depth.bin"))
            if let confidence = frame.confidence {
                try bytes(of: confidence, perPixel: 1).write(to: file(index, "-confidence.bin"))
            }
        }
        // The record goes last, so an interrupted save never leaves a record without its files.
        try JSONEncoder().encode(record).write(to: file(index, ".json"), options: .atomic)
    }

    func records() -> [PhotoRecord] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(PhotoRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.index < $1.index }
    }

    func delete(index: Int) {
        for ending in [".json", ".heic", "-mask.png", "-depth.bin", "-confidence.bin"] {
            try? FileManager.default.removeItem(at: file(index, ending))
        }
    }

    /// Returns how many were removed.
    @discardableResult func delete(round: Int) -> Int {
        let old = records().filter { $0.round == round }
        for record in old { delete(index: record.index) }
        return old.count
    }

    #if !targetEnvironment(simulator)
    /// `useGravity` is off after a flip: up in one round is down in the other.
    func sample(_ record: PhotoRecord, useGravity: Bool) -> PhotogrammetrySample? {
        // Core Image leaves the picture landscape here, which matches the depth map.
        guard let image = CIImage(contentsOf: file(record.index, ".heic")),
              let buffer = render(image, format: kCVPixelFormatType_32BGRA) else {
            AppLog.shared.write("Could not read photo \(record.index).")
            return nil
        }
        var sample = PhotogrammetrySample(id: record.index, image: buffer)
        sample.metadata = image.properties
        if useGravity, record.gravity.count == 3 {
            sample.gravity = CMAcceleration(x: Double(record.gravity[0]), y: Double(record.gravity[1]), z: Double(record.gravity[2]))
        }
        if record.depthWidth > 0 {
            sample.depthDataMap = read(file(record.index, "-depth.bin"), width: record.depthWidth, height: record.depthHeight)
        }
        // The mask was made from an upright picture. Turn it back and stretch it to the photo's size.
        if let mask = CIImage(contentsOf: file(record.index, "-mask.png"))?.oriented(.left) {
            let stretch = CGAffineTransform(scaleX: image.extent.width / mask.extent.width, y: image.extent.height / mask.extent.height)
            var fitted = mask.transformed(by: stretch)
            fitted = fitted.transformed(by: CGAffineTransform(translationX: -fitted.extent.minX, y: -fitted.extent.minY))
            sample.objectMask = render(fitted, format: kCVPixelFormatType_OneComponent8,
                                       width: Int(image.extent.width), height: Int(image.extent.height))
        }
        return sample
    }
    #endif

    private func render(_ image: CIImage, format: OSType, width: Int? = nil, height: Int? = nil) -> CVPixelBuffer? {
        guard let buffer = PixelBuffers.make(width: width ?? Int(image.extent.width), height: height ?? Int(image.extent.height),
                                             format: format) else { return nil }
        ObjectFinder.context.render(image, to: buffer)
        return buffer
    }

    /// Copies row by row, because buffers often carry padding at the end of each row.
    private func bytes(of buffer: CVPixelBuffer, perPixel: Int) throws -> Data {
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

    private func read(_ url: URL, width: Int, height: Int) -> CVPixelBuffer? {
        let row = width * 4
        guard let data = try? Data(contentsOf: url), data.count == row * height,
              let buffer = PixelBuffers.make(width: width, height: height, format: kCVPixelFormatType_DepthFloat32) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        data.withUnsafeBytes { source in
            guard let start = source.baseAddress else { return }
            for y in 0..<height {
                memcpy(base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)), start.advanced(by: y * row), row)
            }
        }
        return buffer
    }

    /// The object's own average colour, from inside the mask only.
    static func averageColour(of frame: FrameSnapshot, mask: CGImage) -> (red: Double, green: Double, blue: Double)? {
        let picture = CIImage(cvPixelBuffer: frame.image).oriented(.right)
        let cover = CIImage(cgImage: mask)
        let fitted = cover.transformed(by: CGAffineTransform(scaleX: picture.extent.width / cover.extent.width,
                                                             y: picture.extent.height / cover.extent.height))
            .transformed(by: CGAffineTransform(translationX: picture.extent.minX, y: picture.extent.minY))
        func average(_ image: CIImage) -> [Double] {
            // Numbers with decimals: a small object averages out to almost nothing in 0 to 255.
            var pixel = [Float](repeating: 0, count: 4)
            let one = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: picture.extent)])
            ObjectFinder.context.render(one, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                        format: .RGBAf, colorSpace: nil)
            return pixel.map { Double($0) }
        }
        let black = CIImage(color: .black).cropped(to: picture.extent)
        let object = picture.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: black, kCIInputMaskImageKey: fitted])
        let share = average(fitted)[0]
        guard share > 0.004 else { return nil }
        let sum = average(object)
        return (min(1, sum[0] / share), min(1, sum[1] / share), min(1, sum[2] / share))
    }
}
