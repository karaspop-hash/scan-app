import Foundation
import simd

/// The ring around the object. A tick is lit only when a photo was saved from that side.
struct Ring: Equatable {
    static let ticks = 40
    enum Turn { case left, right }

    private(set) var taken: Set<Int> = []

    var fraction: Double { Double(taken.count) / Double(Self.ticks) }
    var isFull: Bool { taken.count == Self.ticks }

    /// The widest angle between two sides with a photo, in degrees, up to 180.
    var sweep: Float {
        var widest = 0
        for a in taken {
            for b in taken {
                let apart = abs(a - b)
                widest = max(widest, min(apart, Self.ticks - apart))
            }
        }
        return Float(widest) * 360 / Float(Self.ticks)
    }

    /// From less than a quarter turn, the depth hasn't really been seen, so a size would be a guess.
    var canMeasure: Bool { sweep >= 90 }

    static func angle(of camera: SIMD3<Float>, around centre: SIMD3<Float>) -> Float {
        let offset = camera - centre
        let angle = atan2(offset.x, offset.z)
        return angle < 0 ? angle + 2 * .pi : angle
    }

    static func tick(at angle: Float) -> Int {
        Int(angle / (2 * .pi) * Float(ticks)) % ticks
    }

    /// Middle of a tick, as a direction from the centre.
    static func direction(of tick: Int) -> SIMD3<Float> {
        let angle = (Float(tick) + 0.5) / Float(ticks) * 2 * .pi
        return SIMD3(sin(angle), 0, cos(angle))
    }

    mutating func light(_ tick: Int) { taken.insert(tick) }

    /// The shortest way to a side that has no photo yet. Angles grow as the person steps to their right.
    func nextTurn(from tick: Int, keeping current: Turn) -> Turn {
        guard !isFull else { return current }
        func steps(_ way: Int) -> Int {
            (1...Self.ticks).first { !taken.contains((tick + way * $0 + Self.ticks * 2) % Self.ticks) } ?? Self.ticks
        }
        let right = steps(1), left = steps(-1)
        if right == left { return current }
        return right < left ? .right : .left
    }

    /// Groups of neighbouring sides with no photo.
    var gaps: Int {
        guard !taken.isEmpty else { return 1 }
        return (0..<Self.ticks).filter { !taken.contains($0) && taken.contains(($0 + 1) % Self.ticks) }.count
    }
}
