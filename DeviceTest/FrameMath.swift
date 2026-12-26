import ARKit
import CoreImage
import simd

/// Positions here are "upright": 0 to 1 across the portrait picture, origin at the top left.
/// The camera's own buffer is landscape, turned a quarter turn from that.
enum FrameMath {
    static let context = CIContext(options: [.cacheIntermediates: false])

    static func uprightSize(_ frame: ARFrame) -> CGSize {
        let raw = frame.camera.imageResolution
        return CGSize(width: raw.height, height: raw.width)
    }

    /// Middle value of a small patch of LiDAR depth, in metres.
    static func depth(_ frame: ARFrame, at upright: CGPoint) -> Float? {
        guard let map = frame.sceneDepth?.depthMap else { return nil }
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
        let width = CVPixelBufferGetWidth(map), height = CVPixelBufferGetHeight(map)
        let stride = CVPixelBufferGetBytesPerRow(map)
        let cx = Int(upright.y * CGFloat(width)), cy = Int((1 - upright.x) * CGFloat(height))
        var values: [Float] = []
        for y in max(0, cy - 3)...min(height - 1, max(0, cy + 3)) {
            for x in max(0, cx - 3)...min(width - 1, max(0, cx + 3)) {
                let value = base.advanced(by: y * stride + x * 4).load(as: Float32.self)
                if value.isFinite, value > 0 { values.append(value) }
            }
        }
        guard !values.isEmpty else { return nil }
        return values.sorted()[values.count / 2]
    }

    static func worldPoint(_ frame: ARFrame, at upright: CGPoint) -> SIMD3<Float>? {
        guard let depth = depth(frame, at: upright) else { return nil }
        let size = frame.camera.imageResolution
        let k = frame.camera.intrinsics
        let u = Float(upright.y * size.width), v = Float((1 - upright.x) * size.height)
        let local = SIMD4<Float>((u - k[2][0]) * depth / k[0][0], -(v - k[2][1]) * depth / k[1][1], -depth, 1)
        let world = frame.camera.transform * local
        return SIMD3(world.x, world.y, world.z)
    }

    static func upright(_ point: SIMD3<Float>, in frame: ARFrame) -> CGPoint? {
        // Behind the camera there is no position on screen.
        let local = frame.camera.transform.inverse * SIMD4<Float>(point, 1)
        guard local.z < 0 else { return nil }
        let size = uprightSize(frame)
        let p = frame.camera.projectPoint(point, orientation: .portrait, viewportSize: size)
        return CGPoint(x: p.x / size.width, y: p.y / size.height)
    }

    /// Gravity in the phone's own axes, the convention Core Motion uses.
    static func gravity(_ camera: ARCamera) -> SIMD3<Float> {
        let m = camera.transform
        let inCamera = SIMD3<Float>(-m.columns.0.y, -m.columns.1.y, -m.columns.2.y)
        return SIMD3(inCamera.y, -inCamera.x, inCamera.z)
    }

    static func makeBuffer(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attributes, &buffer)
        return buffer
    }
}
