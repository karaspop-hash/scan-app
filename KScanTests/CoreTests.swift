import CoreGraphics
import Testing
import simd
@testable import KScan

struct CameraPoseTests {
    private var pose: CameraPose {
        var transform = simd_float4x4(simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3(0.2, 1, 0.1))))
        transform.columns.3 = SIMD4(0.3, 1.2, -0.4, 1)
        return CameraPose(transform: transform,
                          intrinsics: simd_float3x3(SIMD3(1500, 0, 0), SIMD3(0, 1500, 0), SIMD3(960, 720, 1)),
                          resolution: CGSize(width: 1920, height: 1440))
    }

    @Test(arguments: [CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.1, y: 0.8), CGPoint(x: 0.93, y: 0.07)])
    func `a spot in the picture comes back to the same spot`(spot: CGPoint) throws {
        let back = try #require(pose.upright(pose.world(at: spot, depth: 0.6)))
        #expect(abs(back.x - spot.x) < 0.001)
        #expect(abs(back.y - spot.y) < 0.001)
    }

    @Test func `points behind the camera have no place on screen`() {
        #expect(pose.upright(pose.position - pose.forward) == nil)
    }

    @Test func `an upright phone feels gravity towards its bottom edge`() {
        // Portrait: the camera's own picture is turned, so its x axis points down.
        let portrait = simd_float4x4(SIMD4(0, -1, 0, 0), SIMD4(1, 0, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))
        let gravity = CameraPose(transform: portrait, intrinsics: matrix_identity_float3x3, resolution: .zero).gravity
        #expect(simd_distance(gravity, SIMD3(0, -1, 0)) < 0.001)
    }

    @Test func `the screen crop can be undone`() {
        let fit = PictureFit(picture: CGSize(width: 1440, height: 1920), view: CGSize(width: 402, height: 874))
        let back = fit.toUpright(fit.toView(CGPoint(x: 0.4, y: 0.7)))
        #expect(abs(back.x - 0.4) < 0.0001)
        #expect(abs(back.y - 0.7) < 0.0001)
        #expect(fit.toView(CGPoint(x: 0.5, y: 0.5)) == CGPoint(x: 201, y: 437))
    }
}

struct MaskTests {
    private func mask(_ rows: [String]) -> Mask {
        Mask(width: rows[0].count, height: rows.count, inside: rows.flatMap { $0.map { $0 == "#" } })
    }

    private func disc(_ size: Int, radius: Double, hole: Double = 0) -> Mask {
        Mask(width: size, height: size, inside: (0..<size * size).map {
            let x = Double($0 % size) + 0.5 - Double(size) / 2, y = Double($0 / size) + 0.5 - Double(size) / 2
            let distance = (x * x + y * y).squareRoot()
            return distance <= radius && distance >= hole
        })
    }

    @Test func `the outline of a disc hugs its edge`() throws {
        let outline = try #require(disc(100, radius: 30).outlines().first)
        #expect(outline.count > 100)
        for point in outline {
            let distance = hypot(point.x - 0.5, point.y - 0.5)
            #expect(abs(distance - 0.3) < 0.02)
        }
    }

    @Test func `the outline runs clockwise`() throws {
        let line = try #require(disc(100, radius: 30).outlines().first)
        var area = 0.0
        for (a, b) in zip(line, line.dropFirst() + line.prefix(1)) { area += Double(a.x * b.y - b.x * a.y) }
        #expect(area > 0)
    }

    @Test func `awkward shapes finish tracing`() {
        #expect(mask(["#"]).outlines().count == 1)
        #expect(mask(["#.", ".#"]).outlines().count == 2)
        #expect(mask(["###", "#.#", "###"]).outlines().count == 1)
        #expect(mask(["...", "..."]).outlines().isEmpty)
    }

    @Test func `specks are dropped`() {
        var inside = disc(100, radius: 30).inside
        inside[0] = true
        #expect(Mask(width: 100, height: 100, inside: inside).pieces().count == 1)
    }

    @Test func `the middle of a ring is found on the ring`() throws {
        let ring = disc(100, radius: 40, hole: 20)
        let spot = try #require(ring.nearestInside(to: CGPoint(x: 0.5, y: 0.5)))
        #expect(ring.containsWell(spot))
    }
}

struct SurfaceMapTests {
    /// Points on the four sides and top of a box, turned on the table.
    private func box(_ size: SIMD3<Float>, turned angle: Float) -> [SIMD3<Float>] {
        var points: [SIMD3<Float>] = []
        let turn = simd_quatf(angle: angle, axis: SIMD3(0, 1, 0))
        for i in 0...40 {
            for j in 0...40 {
                let a = Float(i) / 40 - 0.5, b = Float(j) / 40 - 0.5
                let sides: [SIMD3<Float>] = [SIMD3(a, b, 0.5), SIMD3(a, b, -0.5), SIMD3(0.5, a, b), SIMD3(-0.5, a, b), SIMD3(a, 0.5, b)]
                for unit in sides {
                    points.append(turn.act(unit * size) + SIMD3(1, 0.8, -2))
                }
            }
        }
        return points
    }

    @Test(arguments: [Float(0), 0.4, 1.1])
    func `a box is measured whichever way it is turned`(angle: Float) throws {
        let found = try #require(SurfaceMap.box(around: box(SIMD3(0.14, 0.08, 0.05), turned: angle)))
        #expect(abs(found.size.width - 0.14) < 0.005)
        #expect(abs(found.size.height - 0.08) < 0.003)
        #expect(abs(found.size.depth - 0.05) < 0.005)
        #expect(simd_distance(found.centre, SIMD3(1, 0.8, -2)) < 0.004)
    }

    @Test func `a dot turns green only after three different views`() {
        var map = SurfaceMap()
        let point = [SIMD3<Float>(0.001, 0.001, 0.001)]
        map.add(point, seenFrom: SIMD3(0, 0, 1))
        map.add(point, seenFrom: SIMD3(0.02, 0, 1))
        map.add(point, seenFrom: SIMD3(0.01, 0, 1))
        #expect(map.patches.values.allSatisfy { !$0.isGood })
        map.add(point, seenFrom: SIMD3(0.3, 0, 1))
        #expect(map.patches.values.allSatisfy { !$0.isGood })
        map.add(point, seenFrom: SIMD3(0.7, 0, 1))
        #expect(map.patches.values.allSatisfy { $0.isGood })
    }

    @Test func `too little surface gives no size`() {
        #expect(SurfaceMap.box(around: [.zero]) == nil)
    }
}

struct RingTests {
    @Test func `every direction lands on its own tick`() {
        for tick in 0..<Ring.ticks {
            #expect(Ring.tick(at: Ring.angle(of: Ring.direction(of: tick) * 0.5, around: .zero)) == tick)
        }
    }

    @Test func `stepping right moves up the ring`() {
        let here = Ring.angle(of: SIMD3(0.01, 0, 1), around: .zero), right = Ring.angle(of: SIMD3(0.3, 0, 1), around: .zero)
        #expect(right > here)
    }

    @Test func `the instruction points at the nearest empty side`() {
        var ring = Ring()
        for tick in 0...10 { ring.light(tick) }
        #expect(ring.nextTurn(from: 9, keeping: .left) == .right)
        #expect(ring.nextTurn(from: 1, keeping: .right) == .left)
        #expect(ring.nextTurn(from: 5, keeping: .left) == .left)
        #expect(ring.gaps == 1)
    }

    @Test func `sizes wait for a quarter turn`() {
        var ring = Ring()
        for tick in 36..<40 { ring.light(tick) }
        for tick in 0..<5 { ring.light(tick) }
        #expect(!ring.canMeasure)
        ring.light(6)
        #expect(ring.canMeasure)
    }

    @Test func `a full ring has no gaps`() {
        var ring = Ring()
        for tick in 0..<Ring.ticks { ring.light(tick) }
        #expect(ring.isFull)
        #expect(ring.gaps == 0)
    }
}

struct ObjectTrackerTests {
    private var tracker: ObjectTracker { ObjectTracker(centre: .zero, reach: 0.15, area: 0.01, time: 0) }

    @Test func `the same object is followed`() {
        var tracker = tracker
        let same = tracker.accept(middle: SIMD3(0.05, 0, 0), area: 0.008, time: 1)
        #expect(same)
        #expect(!tracker.isLost(at: 1.5))
    }

    @Test func `time spent saving a photo does not lose the object`() {
        var tracker = tracker
        tracker.excuse(until: 3)
        #expect(!tracker.isLost(at: 3.5))
        #expect(!tracker.isFresh(at: 3.5))
        #expect(tracker.isLost(at: 5))
    }

    @Test func `another object is refused and then reported lost`() {
        var tracker = tracker
        let far = tracker.accept(middle: SIMD3(0.4, 0, 0), area: 0.01, time: 1)
        let big = tracker.accept(middle: .zero, area: 0.2, time: 1)
        #expect(!far)
        #expect(!big)
        #expect(tracker.isLost(at: 1.5))
    }
}

struct ModelFitTests {
    /// The eight corners and some edge points of a 14 x 8 x 5 cm box.
    private func block(_ turn: simd_quatf) -> [SIMD3<Float>] {
        var points: [SIMD3<Float>] = []
        for x in [Float(-0.07), 0, 0.07] {
            for y in [Float(-0.04), -0.02, 0.02, 0.04] {
                for z in [Float(-0.025), 0, 0.025] { points.append(turn.act(SIMD3(x, y, z))) }
            }
        }
        return points
    }

    @Test(arguments: [Float(0), 15, 45, 100, 170])
    func `a standing model is measured along its own sides`(degrees: Float) throws {
        let points = block(simd_quatf(angle: degrees * .pi / 180, axis: SIMD3(0, 1, 0)))
        let fit = try #require(ModelFit.upright(points))
        #expect(abs(fit.size.width - 0.14) < 0.001)
        #expect(abs(fit.size.height - 0.08) < 0.001)
        #expect(abs(fit.size.depth - 0.05) < 0.001)
        // Turned square, a plain box must agree.
        #expect(simd_distance(ModelFit.extents(points, fit.turn), SIMD3(0.14, 0.08, 0.05)) < 0.002)
    }

    @Test(arguments: [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0.3, 0.8, 0.5), SIMD3<Float>(0, 0.6, -0.8)])
    func `a tipped model is measured and stood up`(axis: SIMD3<Float>) throws {
        let points = block(simd_quatf(angle: 0.9, axis: simd_normalize(axis)))
        let fit = try #require(ModelFit.anyWayUp(points, like: ObjectSize(width: 0.13, height: 0.09, depth: 0.05)))
        #expect(abs(fit.size.width - 0.14) < 0.001)
        #expect(abs(fit.size.height - 0.08) < 0.001)
        #expect(abs(fit.size.depth - 0.05) < 0.001)
        #expect(simd_distance(ModelFit.extents(points, fit.turn), SIMD3(0.14, 0.08, 0.05)) < 0.002)
    }
}

struct MeasureTests {
    @Test func `sizes read naturally`() {
        #expect(LengthUnit.centimetres.text(0.138) == "13.8 cm")
        #expect(LengthUnit.inches.text(0.0254) == "1.0 in")
        #expect(LengthUnit.centimetres.rough(0.138) == "About 14 cm")
        #expect(LengthUnit.centimetres.text(ObjectSize(width: 0.138, height: 0.077, depth: 0.034)) == "13.8 × 7.7 × 3.4 cm")
    }

    @Test func `a tap finds the front of the model, not the back`() throws {
        let mesh = TriangleMesh(points: [SIMD3(-1, -1, 0), SIMD3(1, -1, 0), SIMD3(0, 1, 0), SIMD3(-1, -1, -1), SIMD3(1, -1, -1), SIMD3(0, 1, -1)],
                                indices: [3, 4, 5, 0, 1, 2])
        let hit = try #require(mesh.hit(from: SIMD3(0, 0, 2), along: SIMD3(0, 0, -1)))
        #expect(abs(hit.z) < 0.0001)
        #expect(mesh.hit(from: SIMD3(5, 0, 2), along: SIMD3(0, 0, -1)) == nil)
    }
}
