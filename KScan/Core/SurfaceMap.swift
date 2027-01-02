import Foundation
import simd

/// Width, height and depth in metres. Width is the longer horizontal side.
struct ObjectSize: Codable, Equatable {
    var width: Float
    var height: Float
    var depth: Float

    var longest: Float { max(width, height, depth) }
    /// Big to small, for comparing two measurements that may be turned differently.
    var sorted: [Float] { [width, height, depth].sorted(by: >) }
}

/// An upright box around the object, turned to fit it.
struct ObjectBox: Equatable {
    var centre: SIMD3<Float>
    var size: ObjectSize
    /// Unit direction of the width, flat on the table.
    var widthAxis: SIMD3<Float>

    var depthAxis: SIMD3<Float> { SIMD3(-widthAxis.z, 0, widthAxis.x) }
    var base: Float { centre.y - size.height / 2 }
}

/// Every small patch of surface the camera has really seen. Nothing here is guessed or timed.
struct SurfaceMap {
    struct Patch {
        var position: SIMD3<Float>
        /// Average direction towards the cameras that saw it.
        var facing: SIMD3<Float>
        /// Directions it was seen from, at least 8 degrees apart.
        var views: [SIMD3<Float>]

        var isGood: Bool { views.count >= SurfaceMap.goodViews }
    }

    static let goodViews = 3
    static let minimumAngle: Float = cos(8 * .pi / 180)

    let cell: Float
    private(set) var patches: [SIMD3<Int32>: Patch] = [:]
    private(set) var viewCount = 0

    init(cell: Float = 0.004) { self.cell = cell }

    /// Adds the surface points of one saved photo.
    mutating func add(_ points: [SIMD3<Float>], seenFrom camera: SIMD3<Float>) {
        guard !points.isEmpty else { return }
        viewCount += 1
        var sums: [SIMD3<Int32>: (sum: SIMD3<Float>, count: Float)] = [:]
        for point in points {
            let scaled = (point / cell).rounded(.down)
            let key = SIMD3<Int32>(Int32(scaled.x), Int32(scaled.y), Int32(scaled.z))
            let old = sums[key] ?? (.zero, 0)
            sums[key] = (old.sum + point, old.count + 1)
        }
        for (key, value) in sums {
            let position = value.sum / value.count
            let direction = simd_normalize(camera - position)
            if var patch = patches[key] {
                if patch.views.allSatisfy({ simd_dot($0, direction) < Self.minimumAngle }), patch.views.count < 6 {
                    patch.views.append(direction)
                }
                let blend = patch.facing + direction
                patch.facing = simd_length(blend) > 0.001 ? simd_normalize(blend) : direction
                patch.position += (position - patch.position) * 0.3
                patches[key] = patch
            } else {
                patches[key] = Patch(position: position, facing: direction, views: [direction])
            }
        }
    }

    /// The box that fits the surface seen so far. The outermost 1% is ignored as noise.
    func box() -> ObjectBox? { Self.box(around: patches.values.map(\.position)) }

    /// `trim` is how many percent of the outermost points to ignore. `precise` finds the angle to a quarter degree.
    static func box(around points: [SIMD3<Float>], trim: Int = 1, precise: Bool = false) -> ObjectBox? {
        guard points.count >= 30 else { return nil }
        let (low, high) = range(points.map(\.y), trim)
        var best: (area: Float, axis: SIMD3<Float>, x: (Float, Float), z: (Float, Float))?
        var turned: Float = 0
        func attempt(_ degrees: Float) {
            let angle = degrees * .pi / 180
            let axis = SIMD3<Float>(cos(angle), 0, sin(angle)), across = SIMD3<Float>(-axis.z, 0, axis.x)
            let x = range(points.map { simd_dot($0, axis) }, trim), z = range(points.map { simd_dot($0, across) }, trim)
            let area = (x.1 - x.0) * (z.1 - z.0)
            if area < (best?.area ?? .infinity) {
                best = (area, axis, x, z)
                turned = degrees
            }
        }
        for degrees in stride(from: Float(0), to: 90, by: 3) { attempt(degrees) }
        if precise {
            let coarse = turned
            for more in stride(from: Float(-3), through: 3, by: 0.25) { attempt(coarse + more) }
        }
        guard let best else { return nil }
        let across = SIMD3<Float>(-best.axis.z, 0, best.axis.x)
        let midX: Float = (best.x.0 + best.x.1) / 2, midZ: Float = (best.z.0 + best.z.1) / 2
        var centre: SIMD3<Float> = best.axis * midX + across * midZ
        centre.y = (low + high) / 2
        let first = best.x.1 - best.x.0, second = best.z.1 - best.z.0
        return ObjectBox(centre: centre,
                         size: ObjectSize(width: max(first, second), height: high - low, depth: min(first, second)),
                         widthAxis: first >= second ? best.axis : across)
    }

    private static func range(_ values: [Float], _ trim: Int) -> (Float, Float) {
        guard trim > 0 else { return (values.min() ?? 0, values.max() ?? 0) }
        let sorted = values.sorted(), skip = sorted.count * trim / 100
        return (sorted[skip], sorted[sorted.count - 1 - skip])
    }
}
