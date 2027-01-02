import Foundation
import simd

enum LengthUnit: String, CaseIterable, Identifiable {
    case centimetres, inches
    var id: String { rawValue }
    var label: String { self == .centimetres ? "cm" : "inches" }

    static var regional: LengthUnit { Locale.current.measurementSystem == .us ? .inches : .centimetres }

    func text(_ metres: Float) -> String {
        self == .centimetres ? String(format: "%.1f cm", metres * 100) : String(format: "%.1f in", metres / 0.0254)
    }

    /// For readings that are only good to about a centimetre.
    func rough(_ metres: Float) -> String {
        self == .centimetres ? "About \(Int((metres * 100).rounded())) cm" : String(format: "About %.1f in", (metres / 0.0254 * 2).rounded() / 2)
    }

    func text(_ size: ObjectSize) -> String {
        let parts = [size.width, size.height, size.depth].map {
            String(format: "%.1f", self == .centimetres ? $0 * 100 : $0 / 0.0254)
        }
        return parts.joined(separator: " × ") + (self == .centimetres ? " cm" : " in")
    }
}

/// The triangles of a finished model, for finding the exact spot that was tapped.
struct TriangleMesh {
    var points: [SIMD3<Float>] = []
    var indices: [UInt32] = []

    /// Nearest hit along a ray, or nil.
    func hit(from origin: SIMD3<Float>, along direction: SIMD3<Float>) -> SIMD3<Float>? {
        var nearest = Float.infinity
        var at = 0
        while at + 2 < indices.count {
            let a = points[Int(indices[at])], b = points[Int(indices[at + 1])], c = points[Int(indices[at + 2])]
            at += 3
            let ab = b - a, ac = c - a, p = simd_cross(direction, ac), det = simd_dot(ab, p)
            guard abs(det) > 1e-12 else { continue }
            let offset = origin - a, u = simd_dot(offset, p) / det
            guard u >= 0, u <= 1 else { continue }
            let q = simd_cross(offset, ab), v = simd_dot(direction, q) / det
            guard v >= 0, u + v <= 1 else { continue }
            let distance = simd_dot(ac, q) / det
            if distance > 0, distance < nearest { nearest = distance }
        }
        return nearest.isFinite ? origin + direction * nearest : nil
    }
}
