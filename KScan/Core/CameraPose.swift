import CoreGraphics
import simd

/// Where the camera was and how its lens maps the world onto a picture.
///
/// "Upright" positions run 0 to 1 across the portrait picture, from the top left.
/// The camera's own picture is landscape, a quarter turn from that. Every conversion lives here.
struct CameraPose: Equatable {
    var transform: simd_float4x4
    var intrinsics: simd_float3x3
    /// Size of the landscape picture the intrinsics belong to.
    var resolution: CGSize

    var position: SIMD3<Float> {
        SIMD3(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }

    /// The way the camera looks.
    var forward: SIMD3<Float> {
        -SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
    }

    var uprightSize: CGSize { CGSize(width: resolution.height, height: resolution.width) }

    func world(at upright: CGPoint, depth: Float) -> SIMD3<Float> {
        let u = Float(upright.y * resolution.width), v = Float((1 - upright.x) * resolution.height)
        let local = SIMD4<Float>((u - intrinsics[2][0]) * depth / intrinsics[0][0],
                                 -(v - intrinsics[2][1]) * depth / intrinsics[1][1], -depth, 1)
        let world = transform * local
        return SIMD3(world.x, world.y, world.z)
    }

    /// Nil when the point is behind the camera.
    func upright(_ point: SIMD3<Float>) -> CGPoint? {
        let local = transform.inverse * SIMD4<Float>(point, 1)
        guard local.z < -0.001 else { return nil }
        let u = intrinsics[0][0] * local.x / -local.z + intrinsics[2][0]
        let v = intrinsics[1][1] * -local.y / -local.z + intrinsics[2][1]
        return CGPoint(x: 1 - CGFloat(v) / resolution.height, y: CGFloat(u) / resolution.width)
    }

    /// Gravity in the phone's own axes, the convention Core Motion uses.
    var gravity: SIMD3<Float> {
        let inCamera = SIMD3<Float>(-transform.columns.0.y, -transform.columns.1.y, -transform.columns.2.y)
        return SIMD3(inCamera.y, -inCamera.x, inCamera.z)
    }
}

/// The camera picture fills the screen and is cropped evenly. This converts between the two.
struct PictureFit {
    var picture: CGSize
    var view: CGSize

    private var scale: CGFloat { max(view.width / picture.width, view.height / picture.height) }

    func toView(_ upright: CGPoint) -> CGPoint {
        CGPoint(x: (upright.x - 0.5) * picture.width * scale + view.width / 2,
                y: (upright.y - 0.5) * picture.height * scale + view.height / 2)
    }

    func toUpright(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - view.width / 2) / (picture.width * scale) + 0.5,
                y: (point.y - view.height / 2) / (picture.height * scale) + 0.5)
    }
}
