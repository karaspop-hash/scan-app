import ARKit
import CoreImage
import simd

/// The parts of one camera frame we need, without holding on to the frame itself.
/// ARKit has only a few frames to give out, so keeping them stalls the camera.
struct FrameSnapshot: @unchecked Sendable {
    let image: CVPixelBuffer
    let depth: CVPixelBuffer?
    let confidence: CVPixelBuffer?
    /// Where the camera was for the picture.
    let pose: CameraPose
    /// Where the camera was for the depth reading, which can come from a neighbouring frame.
    let depthPose: CameraPose
    let time: TimeInterval
    let exif: [String: Any]

    init(_ frame: ARFrame, depthFrom other: FrameSnapshot? = nil) {
        image = frame.capturedImage
        pose = CameraPose(frame.camera)
        time = frame.timestamp
        exif = frame.exifData
        if let own = frame.sceneDepth {
            depth = own.depthMap
            confidence = own.confidenceMap
            depthPose = pose
        } else {
            depth = other?.depth
            confidence = other?.confidence
            depthPose = other?.depthPose ?? pose
        }
    }

    var isDepthBorrowed: Bool { depthPose != pose }
    /// The build expects depth and picture from the same place, so depth from elsewhere is left out.
    var isDepthAligned: Bool {
        simd_distance(depthPose.position, pose.position) < 0.005 && simd_dot(depthPose.forward, pose.forward) > 0.99996
    }

    /// The middle reading of a small patch, in metres.
    func distance(at upright: CGPoint) -> Float? {
        var values: [Float] = []
        readDepth(step: 1) { spot, metres, _ in
            if abs(spot.x - upright.x) < 0.02, abs(spot.y - upright.y) < 0.015 { values.append(metres) }
        }
        return values.isEmpty ? nil : values.sorted()[values.count / 2]
    }

    /// Reliable surface points inside the mask, in world space.
    func surface(in mask: Mask) -> [SIMD3<Float>] {
        var points: [SIMD3<Float>] = []
        readDepth(step: 1) { spot, metres, sure in
            guard sure else { return }
            let world = depthPose.world(at: spot, depth: metres)
            // Depth from a neighbouring frame has to be lined up with this picture first.
            guard let inPicture = isDepthBorrowed ? pose.upright(world) : spot else { return }
            if mask.containsWell(inPicture) { points.append(world) }
        }
        return points
    }

    private func readDepth(step: Int, _ body: (CGPoint, Float, Bool) -> Void) {
        guard let depth else { return }
        CVPixelBufferLockBaseAddress(depth, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depth, .readOnly) }
        if let confidence { CVPixelBufferLockBaseAddress(confidence, .readOnly) }
        defer { if let confidence { CVPixelBufferUnlockBaseAddress(confidence, .readOnly) } }
        guard let base = CVPixelBufferGetBaseAddress(depth) else { return }
        let sure = confidence.flatMap { CVPixelBufferGetBaseAddress($0) }
        let width = CVPixelBufferGetWidth(depth), height = CVPixelBufferGetHeight(depth)
        let row = CVPixelBufferGetBytesPerRow(depth), sureRow = confidence.map { CVPixelBufferGetBytesPerRow($0) } ?? 0
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) {
                let metres = base.load(fromByteOffset: y * row + x * 4, as: Float32.self)
                guard metres.isFinite, metres > 0 else { continue }
                let level = sure.map { Int($0.load(fromByteOffset: y * sureRow + x, as: UInt8.self)) } ?? ARConfidenceLevel.high.rawValue
                let spot = CGPoint(x: 1 - (Double(y) + 0.5) / Double(height), y: (Double(x) + 0.5) / Double(width))
                body(spot, metres, level >= ARConfidenceLevel.high.rawValue)
            }
        }
    }
}

extension CameraPose {
    init(_ camera: ARCamera) {
        self.init(transform: camera.transform, intrinsics: camera.intrinsics, resolution: camera.imageResolution)
    }
}
