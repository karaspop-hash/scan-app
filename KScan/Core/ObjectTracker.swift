import Foundation
import simd

/// Decides whether a new outline is still the same object, so it never jumps to something else.
struct ObjectTracker {
    private(set) var centre: SIMD3<Float>
    private(set) var reach: Float
    /// Real area facing the camera, in square metres, averaged over accepted looks.
    private var area: Float
    private var lastAccepted: TimeInterval
    /// While a photo is being saved nobody looks, so that time doesn't count as losing the object.
    private var excusedUntil: TimeInterval = 0

    static let patience: TimeInterval = 1.2

    init(centre: SIMD3<Float>, reach: Float, area: Float, time: TimeInterval) {
        self.centre = centre
        self.reach = reach
        self.area = area
        lastAccepted = time
    }

    /// `middle` is the middle of the visible surface, which moves over the object as the person walks.
    mutating func accept(middle: SIMD3<Float>, area new: Float, time: TimeInterval) -> Bool {
        let moved = simd_distance(middle, centre)
        // A thin object seen from the side can show a third of its widest face.
        guard moved < reach * 0.75 + 0.03, new > area * 0.2, new < area * 3 else { return false }
        area += (new - area) * 0.15
        lastAccepted = time
        return true
    }

    /// The saved photos know the shape better than one look does.
    mutating func refine(_ box: ObjectBox) {
        centre = box.centre
        reach = max(box.size.longest, 0.04)
    }

    /// Fixing the outline changes how big the object is on purpose.
    mutating func reset(area: Float, time: TimeInterval) {
        self.area = area
        lastAccepted = time
    }

    mutating func excuse(until time: TimeInterval) { excusedUntil = time }

    func isLost(at time: TimeInterval) -> Bool { time - max(lastAccepted, excusedUntil) > Self.patience }
    func isFresh(at time: TimeInterval) -> Bool { time - lastAccepted < 0.7 }
}
