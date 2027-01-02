import RealityKit
import simd

extension TriangleMesh {
    /// Every triangle of a model, in `space`.
    @MainActor init(_ root: Entity, relativeTo space: Entity?) {
        self.init()
        add(root, space)
    }

    @MainActor private mutating func add(_ entity: Entity, _ space: Entity?) {
        if let part = entity.components[ModelComponent.self] {
            let place = entity.transformMatrix(relativeTo: space)
            for model in part.mesh.contents.models {
                for piece in model.parts {
                    let start = UInt32(points.count)
                    for point in piece.positions.elements {
                        let moved = place * SIMD4<Float>(point, 1)
                        points.append(SIMD3<Float>(moved.x, moved.y, moved.z))
                    }
                    if let corners = piece.triangleIndices { indices += corners.elements.map { $0 + start } }
                }
            }
        }
        for child in entity.children { add(child, space) }
    }
}

/// Turns a model square to its own sides and puts its middle at zero.
/// Returns its triangles and its size along x, y and z.
@MainActor func squareUp(_ model: Entity, turn: SIMD4<Float>?) -> (mesh: TriangleMesh, extents: SIMD3<Float>) {
    if let turn {
        model.transform = Transform(matrix: simd_float4x4(simd_quatf(vector: turn)) * model.transform.matrix)
    }
    var mesh = TriangleMesh(model, relativeTo: model.parent)
    var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
    for point in mesh.points {
        low = simd_min(low, point)
        high = simd_max(high, point)
    }
    guard !mesh.points.isEmpty else { return (mesh, .zero) }
    let middle = (low + high) / 2
    model.position -= middle
    mesh.points = mesh.points.map { $0 - middle }
    return (mesh, high - low)
}
