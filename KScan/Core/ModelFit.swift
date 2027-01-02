import Foundation
import simd

/// The true width, height and depth of a finished model, however it happens to be turned in its file.
struct ModelFit {
    var size: ObjectSize
    /// Turns the model so its width runs along x, its height along y and its depth along z.
    var turn: simd_quatf

    /// For a model whose up direction is known, so its height stays vertical.
    static func upright(_ points: [SIMD3<Float>]) -> ModelFit? {
        guard let box = SurfaceMap.box(around: points, trim: 0, precise: true) else { return nil }
        let angle = atan2(box.widthAxis.z, box.widthAxis.x)
        return ModelFit(size: box.size, turn: simd_quatf(angle: angle, axis: SIMD3(0, 1, 0)))
    }

    /// For a model with no known up direction: the smallest box at any angle.
    /// The laser's rough size then tells which side is the height.
    static func anyWayUp(_ points: [SIMD3<Float>], like rough: ObjectSize?) -> ModelFit? {
        guard points.count >= 30 else { return nil }
        let step = max(1, points.count / 3000)
        let some = stride(from: 0, to: points.count, by: step).map { points[$0] }
        var best = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        var smallest = Float.infinity
        // Several starts, because a search from one angle can settle on a box that isn't the smallest.
        for start in starts {
            var turn = start
            var volume = Self.volume(some, turn)
            var degrees: Float = 16
            while degrees > 0.1 {
                var improved = false
                for axis in [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, 1, 0), SIMD3<Float>(0, 0, 1)] {
                    for way in [Float(-1), Float(1)] {
                        let next = simd_normalize(simd_quatf(angle: way * degrees * .pi / 180, axis: axis) * turn)
                        let new = Self.volume(some, next)
                        if new < volume * 0.9999 {
                            turn = next
                            volume = new
                            improved = true
                        }
                    }
                }
                if !improved { degrees /= 2 }
            }
            if volume < smallest {
                smallest = volume
                best = turn
            }
        }
        let back = best.inverse, long = extents(points, best)
        let axes = [back.act(SIMD3(1, 0, 0)), back.act(SIMD3(0, 1, 0)), back.act(SIMD3(0, 0, 1))]
        var pick: (cost: Float, width: Int, height: Int, depth: Int)?
        for height in 0..<3 {
            let others = [0, 1, 2].filter { $0 != height }.sorted { long[$0] > long[$1] }
            let cost: Float
            if let rough {
                let wide = abs(long[others[0]] - rough.width), tall = abs(long[height] - rough.height)
                cost = wide + tall + abs(long[others[1]] - rough.depth)
            } else {
                cost = 1 - abs(axes[height].y)
            }
            if cost < (pick?.cost ?? .infinity) { pick = (cost, others[0], height, others[1]) }
        }
        guard let pick else { return nil }
        let x = axes[pick.width]
        // Of the two ways up, keep the one closer to how the file was.
        let y = axes[pick.height].y < 0 ? -axes[pick.height] : axes[pick.height]
        return ModelFit(size: ObjectSize(width: long[pick.width], height: long[pick.height], depth: long[pick.depth]),
                        turn: simd_quatf(simd_float3x3(rows: [x, y, simd_cross(x, y)])))
    }

    private static let starts: [simd_quatf] = {
        var all: [simd_quatf] = []
        for around in [Float(0), 30, 60] {
            for tilt in [Float(0), 30, 60] {
                all.append(simd_quatf(angle: tilt * .pi / 180, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: around * .pi / 180, axis: SIMD3(0, 1, 0)))
            }
        }
        return all
    }()

    static func extents(_ points: [SIMD3<Float>], _ turn: simd_quatf) -> SIMD3<Float> {
        let matrix = simd_float3x3(turn)
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for point in points {
            let turned = matrix * point
            low = simd_min(low, turned)
            high = simd_max(high, turned)
        }
        return high - low
    }

    private static func volume(_ points: [SIMD3<Float>], _ turn: simd_quatf) -> Float {
        let long = extents(points, turn)
        return long.x * long.y * long.z
    }
}
