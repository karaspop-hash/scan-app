import ARKit
import Observation
import RealityKit
import SwiftUI

/// Runs one scan: the camera, the outline, the photos and the dots.
/// Screens only read from it. It never invents progress: every tick and dot comes from a saved photo.
@MainActor @Observable final class ScanSession: NSObject {
    enum Phase: Equatable {
        case starting, downloading, choosing, tracing, locked, fixing, scanning, paused, lost, roundDone
        case failed(String)
    }

    enum Warning { case tooFast, tooDark, lostPlace }

    struct Dot {
        var position: SIMD3<Float>
        var facing: SIMD3<Float>
        var isGood: Bool
    }

    /// The last outline, and where the object was in the picture when it was made.
    /// Between updates it slides with the object, so it doesn't lag behind the camera.
    struct Outline {
        var lines: [[CGPoint]]
        var anchor: CGPoint
        var centre: SIMD3<Float>
        var distance: Float
    }

    private(set) var phase = Phase.starting
    private(set) var warning: Warning?
    /// A short reason why the last tap didn't work.
    private(set) var hint: String?
    private(set) var round = 1
    private(set) var ring = Ring()
    private(set) var tick = 0
    private(set) var turn = Ring.Turn.left
    private(set) var dots: [Dot] = []
    private(set) var box: ObjectBox?
    private(set) var outline: Outline?
    private(set) var pose: CameraPose?
    private(set) var distance: Float = 0
    private(set) var scan: Scan
    private(set) var hasFixes = false

    @ObservationIgnored let view: ARView
    @ObservationIgnored private let session = ARSession()
    @ObservationIgnored private let store: ScanStore
    @ObservationIgnored private let log = AppLog.shared
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var setup: Task<Void, Never>?
    @ObservationIgnored private var tracker: ObjectTracker?
    @ObservationIgnored private var map = SurfaceMap()
    @ObservationIgnored private var fixes: [Fix] = []
    @ObservationIgnored private var seedOffset = CGVector.zero
    @ObservationIgnored private var newTap = false
    @ObservationIgnored private var lastFrame: (time: TimeInterval, position: SIMD3<Float>, forward: SIMD3<Float>)?
    @ObservationIgnored private var speed: Float = 0
    @ObservationIgnored private var turning: Float = 0
    @ObservationIgnored private var warnedAt: TimeInterval = 0
    @ObservationIgnored private var saving = false
    @ObservationIgnored private var ticket = 0
    @ObservationIgnored private var requestedAt: TimeInterval = 0
    @ObservationIgnored private var requestFailures = 0
    @ObservationIgnored private var saveFailures = 0
    @ObservationIgnored private var nextIndex = 0
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var lookTimes: [Double] = []

    /// A part the user added or left out, and the side they saw it from.
    private struct Fix {
        var point: SIMD3<Float>
        var seenFrom: SIMD3<Float>
        var isAdded: Bool
    }

    static var isSupported: Bool {
        ARWorldTrackingConfiguration.isSupported && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    init(scan: Scan, store: ScanStore) {
        self.scan = scan
        self.store = store
        #if targetEnvironment(simulator)
        view = ARView(frame: .zero)
        #else
        view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        view.session = session
        #endif
        super.init()
    }

    // MARK: Starting and stopping

    func start() {
        guard setup == nil else { return }
        guard Self.isSupported else {
            phase = .failed("This iPhone doesn’t have the laser scanner K Scan needs.")
            return
        }
        guard Phone.freeBytes > 1_000_000_000 else {
            phase = .failed("Your iPhone is almost full. Free up 1 GB, then try again.")
            return
        }
        log.write("SCAN START \(scan.id). \(Phone.health)")
        session.delegate = self
        run(reset: true)
        setup = Task {
            do {
                try await ObjectFinder.prepare { await MainActor.run { self.phase = .downloading } }
                guard !Task.isCancelled else { return }
                // The camera may have failed while the tool was downloading.
                guard phase == .starting || phase == .downloading else { return }
                phase = .choosing
                looking = Task { await look() }
            } catch {
                guard !Task.isCancelled else { return }
                log.write("Outline tool failed: \(describe(error))")
                phase = .failed("The tool that finds objects couldn’t download. Check your internet, then try again.")
            }
        }
    }

    /// Only the first call does anything: later ones could overwrite a newer record.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        setup?.cancel()
        looking?.cancel()
        ticket += 1
        session.pause()
        if scan.photoCount > 0 { store.save(scan) }
        log.write("SCAN END round \(round), \(scan.photoCount) photos, ring \(ring.taken.count)/\(Ring.ticks). \(Phone.health)")
    }

    private func run(reset: Bool) {
        let configuration = ARWorldTrackingConfiguration()
        configuration.frameSemantics.insert(.sceneDepth)
        if let format = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            configuration.videoFormat = format
        }
        session.run(configuration, options: reset ? [.resetTracking, .removeExistingAnchors] : [])
        log.write("Camera \(Int(configuration.videoFormat.imageResolution.width))x\(Int(configuration.videoFormat.imageResolution.height)) at \(configuration.videoFormat.framesPerSecond) fps.")
    }

    // MARK: What the buttons do

    func tap(_ point: CGPoint, in size: CGSize) {
        guard let frame = session.currentFrame else { return }
        let snapshot = FrameSnapshot(frame)
        let spot = PictureFit(picture: snapshot.pose.uprightSize, view: size).toUpright(point)
        guard let metres = snapshot.distance(at: spot) else {
            hint = "Couldn’t measure that spot. Move a little closer."
            return
        }
        let world = snapshot.pose.world(at: spot, depth: metres)
        hint = nil
        switch phase {
        case .choosing, .tracing, .locked, .lost:
            // Once photos exist, only the same object may be picked again.
            if !ring.taken.isEmpty, let tracker, simd_distance(world, box?.centre ?? tracker.centre) > tracker.reach + 0.05 {
                hint = "That’s a different object. Tap the one you were scanning."
                return
            }
            log.write(String(format: "Tapped at %.2f, %.2f, %.2f m away.", spot.x, spot.y, metres))
            if ring.taken.isEmpty {
                fixes = []
                hasFixes = false
            }
            outline = nil
            tracker = ObjectTracker(centre: world, reach: tracker?.reach ?? 0.3, area: 0, time: snapshot.time)
            seedOffset = .zero
            newTap = true
            phase = .tracing
        case .fixing:
            guard let outline, let tracker, fixes.count < 12 else { return }
            guard simd_distance(world, tracker.centre) < tracker.reach * 1.5 + 0.05 else {
                hint = "That’s too far from the object."
                return
            }
            let add = !Self.contains(Self.place(spot, in: outline, from: snapshot.pose), in: outline.lines)
            fixes.append(Fix(point: world, seenFrom: simd_normalize(snapshot.pose.position - world), isAdded: add))
            hasFixes = true
            newTap = true
            log.write("Fix outline: \(add ? "added" : "left out") a part.")
        default:
            break
        }
    }

    func beginFixing() { phase = .fixing }

    func undoFix() {
        _ = fixes.popLast()
        hasFixes = !fixes.isEmpty
        newTap = true
    }

    func endFixing() {
        hint = nil
        phase = .locked
    }

    func resume() {
        guard phase == .locked || phase == .paused else { return }
        // The last photo may have finished saving while the scan was paused.
        if ring.isFull {
            finishRound()
            return
        }
        phase = .scanning
        log.write("Scanning, round \(round).")
    }

    func pause() {
        guard phase == .scanning else { return }
        phase = .paused
        warning = nil
    }

    /// Enough sides for a model, though some are missing. The review screen says how many.
    var canFinishEarly: Bool { phase == .paused && ring.fraction >= 0.7 }

    func finishRound() {
        guard phase == .paused || phase == .scanning else { return }
        warning = nil
        phase = .roundDone
        countSides()
        store.save(scan)
        Haptics.done()
        log.write("Round \(round) done: \(ring.taken.count) sides, \(ring.gaps) gaps, \(dots.count) dots, \(dots.filter(\.isGood).count) green. Outline step median \(median(lookTimes)) ms. \(Phone.health)")
    }

    /// The object was turned over, so nothing seen so far lines up any more. Its photos are kept.
    func beginSecondRound() {
        round = 2
        clearProgress()
        run(reset: true)
        phase = .choosing
        if looking == nil || looking?.isCancelled == true { looking = Task { await look() } }
    }

    /// Throws away this round's photos only.
    func startOver() {
        let removed = PhotoStore(folder: scan.photos).delete(round: round)
        log.write("Started round \(round) again. \(removed) photos removed.")
        scan.photoCount = PhotoStore(folder: scan.photos).records().count
        if round == 1 { scan.roughSize = nil }
        clearProgress()
        countSides()
        if scan.photoCount > 0 { store.save(scan) } else { store.forget(scan) }
        // Also the way out when the phone can't find its place again.
        run(reset: true)
        phase = .choosing
    }

    /// Goes back to the first round's photos, which are enough for a model without its underside.
    func dropSecondRound() {
        stop()
        PhotoStore(folder: scan.photos).delete(round: 2)
        scan.photoCount = PhotoStore(folder: scan.photos).records().count
        scan.bottomSides = 0
        store.save(scan)
        log.write("Second round skipped.")
    }

    /// Enough photos to try a model with.
    var canKeep: Bool { scan.photoCount >= 10 }

    private func countSides() {
        if round == 1 { scan.sides = ring.taken.count } else { scan.bottomSides = ring.taken.count }
    }

    private func clearProgress() {
        ticket += 1
        saving = false
        requestedAt = 0
        requestFailures = 0
        saveFailures = 0
        lastFrame = nil
        speed = 0
        turning = 0
        ring = Ring()
        map = SurfaceMap()
        tracker = nil
        fixes = []
        hasFixes = false
        dots = []
        box = nil
        outline = nil
        warning = nil
        hint = nil
    }

    // MARK: Following the object

    private func look() async {
        while !Task.isCancelled {
            let active: Bool = switch phase {
            case .tracing, .locked, .fixing, .scanning, .paused: true
            default: false
            }
            if phase == .tracing, let frame = session.currentFrame, !isTracking(frame), tracker?.isLost(at: frame.timestamp) == true {
                refuse("Your phone is still finding its place. Move it slowly from side to side, then tap again.")
            }
            guard active, phase != .choosing, phase != .lost, !saving, let tracker, let frame = session.currentFrame, isTracking(frame) else {
                try? await Task.sleep(for: .milliseconds(80))
                continue
            }
            let snapshot = FrameSnapshot(frame), first = newTap, before = ticket
            newTap = false
            guard let aim = aim(at: tracker, from: snapshot.pose) else {
                checkLost(at: snapshot.time)
                try? await Task.sleep(for: .milliseconds(80))
                continue
            }
            let began = ContinuousClock.now
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try await Look(snapshot, aim: aim, quality: first ? .balanced : .fast)
                }.value
                lookTimes = lookTimes.suffix(199) + [Double((ContinuousClock.now - began) / .milliseconds(1))]
                // Anything the user did meanwhile makes this answer stale.
                guard !Task.isCancelled, before == ticket, !newTap else { continue }
                apply(result, first: first, pose: snapshot.pose, time: snapshot.time)
            } catch {
                log.write("Outline failed: \(describe(error))")
                checkLost(at: snapshot.time)
                try? await Task.sleep(for: .milliseconds(300))
            }
            // A short rest keeps the phone cool and the camera smooth.
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    private func aim(at tracker: ObjectTracker, from pose: CameraPose) -> Aim? {
        guard let middle = pose.upright(tracker.centre) else { return nil }
        let seed = CGPoint(x: middle.x + seedOffset.dx, y: middle.y + seedOffset.dy)
        guard (0.01...0.99).contains(seed.x), (0.01...0.99).contains(seed.y) else { return nil }
        // A fix only makes sense from roughly the side it was made on.
        let visible = fixes.filter { simd_dot($0.seenFrom, simd_normalize(pose.position - $0.point)) > 0.6 }
        return Aim(seed: seed, added: visible.filter(\.isAdded).compactMap { pose.upright($0.point) },
                   removed: visible.filter { !$0.isAdded }.compactMap { pose.upright($0.point) })
    }

    private func apply(_ result: Look?, first: Bool, pose: CameraPose, time: TimeInterval) {
        guard let result, var tracker else {
            if phase == .tracing { refuse("Couldn’t outline and measure it. Move a little closer, or tap a different spot on it.") } else { checkLost(at: time) }
            return
        }
        if phase == .tracing {
            guard result.mask.coverage < 0.6 else {
                refuse("That looks like the background. Tap the object itself.")
                return
            }
            guard let found = SurfaceMap.box(around: result.surface) else {
                refuse("Couldn’t measure it. Move a little closer, then tap it again.")
                return
            }
            if ring.taken.isEmpty {
                // Only the front is visible so far, so the real middle is a little further back.
                var away = result.middle - pose.position
                away.y = 0
                let back = simd_length(away) > 0.01 ? simd_normalize(away) * found.size.width * 0.3 : .zero
                let centre = SIMD3(found.centre.x, found.centre.y, found.centre.z) + back
                tracker = ObjectTracker(centre: centre, reach: max(found.size.longest, 0.04), area: result.area, time: time)
                box = ObjectBox(centre: centre, size: found.size, widthAxis: found.widthAxis)
                phase = .locked
            } else if let box {
                tracker = ObjectTracker(centre: box.centre, reach: max(box.size.longest, 0.04), area: result.area, time: time)
                phase = .paused
            }
            Haptics.lock()
            log.write(String(format: "Locked on. Front about %.0f x %.0f mm, covers %.0f%% of the picture.",
                             found.size.width * 1000, found.size.height * 1000, result.mask.coverage * 100))
        } else if phase == .fixing || first {
            tracker.reset(area: result.area, time: time)
            if ring.taken.isEmpty, let found = SurfaceMap.box(around: result.surface) {
                tracker = ObjectTracker(centre: tracker.centre, reach: max(found.size.longest, 0.04), area: result.area, time: time)
            }
        } else if !tracker.accept(middle: result.middle, area: result.area, time: time) {
            checkLost(at: time)
            return
        }
        self.tracker = tracker
        guard let anchor = pose.upright(tracker.centre) else { return }
        if let seed = result.mask.nearestInside(to: anchor) {
            seedOffset = CGVector(dx: seed.x - anchor.x, dy: seed.y - anchor.y)
        }
        outline = Outline(lines: result.lines, anchor: anchor, centre: tracker.centre, distance: simd_distance(pose.position, tracker.centre))
    }

    private func refuse(_ reason: String) {
        hint = reason
        phase = ring.taken.isEmpty ? .choosing : .lost
        log.write("Tap refused: \(reason)")
    }

    private func checkLost(at time: TimeInterval) {
        guard let tracker, tracker.isLost(at: time) else { return }
        if phase == .tracing {
            refuse("Keep the object in view, then tap it again.")
            return
        }
        guard [.locked, .scanning, .paused].contains(phase) else { return }
        outline = nil
        warning = nil
        phase = ring.taken.isEmpty ? .choosing : .lost
        if ring.taken.isEmpty { hint = "The outline slipped. Tap the object again." }
        Haptics.warn()
        log.write("Object lost at tick \(tick).")
    }

    private func isTracking(_ frame: ARFrame) -> Bool {
        if case .normal = frame.camera.trackingState { true } else { false }
    }

    // MARK: Every camera frame

    private func update(_ frame: ARFrame) {
        let pose = CameraPose(frame.camera)
        self.pose = pose
        if let last = lastFrame {
            let dt = Float(frame.timestamp - last.time)
            if dt > 0 {
                let angle = acos(min(1, max(-1, simd_dot(pose.forward, last.forward))))
                speed += (simd_distance(pose.position, last.position) / dt - speed) * 0.2
                turning += (angle / dt - turning) * 0.2
            }
        }
        lastFrame = (frame.timestamp, pose.position, pose.forward)
        guard let tracker else { return }
        distance = simd_distance(pose.position, tracker.centre)

        let here = Ring.tick(at: Ring.angle(of: pose.position, around: tracker.centre))
        if here != tick {
            tick = here
            turn = ring.nextTurn(from: here, keeping: turn)
        }
        guard phase == .scanning else { return }
        judge(frame)
        if saving {
            // iOS can fail to answer a full-size photo request. Don't let that end the scan.
            if requestedAt > 0, frame.timestamp - requestedAt > 5 {
                log.write("Full-size photo request got no answer in 5 s.")
                requestFailures += 1
                ticket += 1
                requestedAt = 0
                doneSaving()
            }
            return
        }
        guard warning == nil, isTracking(frame), tracker.isFresh(at: frame.timestamp), distance > 0.12,
              !ring.taken.contains(here) else { return }
        takePhoto(frame)
    }

    private func judge(_ frame: ARFrame) {
        let now: Warning? = if !isTracking(frame) {
            .lostPlace
        } else if speed > 0.4 || turning > 0.7 {
            .tooFast
        } else if let light = frame.lightEstimate, light.ambientIntensity < 200 {
            .tooDark
        } else {
            nil
        }
        if let now {
            if warning != now { Haptics.warn() }
            warning = now
            warnedAt = frame.timestamp
        } else if warning != nil, frame.timestamp - warnedAt > 0.8 {
            // Holding it briefly stops the words from flickering.
            warning = nil
        }
    }

    // MARK: Photos

    private func takePhoto(_ frame: ARFrame) {
        saving = true
        ticket += 1
        let mine = ticket, near = FrameSnapshot(frame)
        guard requestFailures < 3 else {
            save(near, ticket: mine)
            return
        }
        requestedAt = frame.timestamp
        session.captureHighResolutionFrame { [weak self] photo, error in
            let full = photo.map { FrameSnapshot($0, depthFrom: near) }
            Task { @MainActor in
                guard let self, self.ticket == mine else { return }
                self.requestedAt = 0
                if let full {
                    self.requestFailures = 0
                    if full.isDepthBorrowed { self.log.write("Photo has no depth of its own. Lined up: \(full.isDepthAligned).") }
                    self.save(full, ticket: mine)
                } else {
                    self.requestFailures += 1
                    self.doneSaving()
                    self.log.write("Full-size photo failed: \(error.map(describe) ?? "no reason given")")
                }
            }
        }
    }

    private struct Saved: Sendable {
        var map: SurfaceMap
        var dots: [Dot]
        var box: ObjectBox?
        var colour: (red: Double, green: Double, blue: Double)?
    }

    private func doneSaving() {
        saving = false
        if let lastFrame { tracker?.excuse(until: lastFrame.time) }
    }

    private func save(_ photo: FrameSnapshot, ticket mine: Int) {
        guard let tracker, let aim = aim(at: tracker, from: photo.pose) else {
            doneSaving()
            return
        }
        // Where the photo was really taken, which can be a step on from where it was asked for.
        let tick = Ring.tick(at: Ring.angle(of: photo.pose.position, around: tracker.centre))
        let photos = PhotoStore(folder: scan.photos), index = nextIndex, round = round, map = map
        let wantsColour = scan.photoCount == 0
        // Never reused, so a late clean-up can't touch a newer photo.
        nextIndex += 1
        Task {
            do {
                let saved = try await Task.detached(priority: .userInitiated) { () -> Saved? in
                    guard let picture = try await ObjectFinder.find(in: photo.image, aim: aim, quality: .balanced),
                          let look = Look(photo, picture: picture) else { return nil }
                    // The mask must still be the same object, or the photo would spoil the model.
                    var check = tracker
                    guard check.accept(middle: look.middle, area: look.area, time: photo.time) else { return nil }
                    try photos.save(photo, mask: picture, index: index, round: round, tick: tick)
                    var grown = map
                    grown.add(look.surface, seenFrom: photo.depthPose.position)
                    let dots = grown.patches.values.map { Dot(position: $0.position, facing: $0.facing, isGood: $0.isGood) }
                    return Saved(map: grown, dots: dots, box: grown.box(),
                                 colour: wantsColour ? PhotoStore.averageColour(of: photo, mask: picture) : nil)
                }.value
                guard ticket == mine else {
                    // The round was started again or left while this photo was being saved.
                    if saved != nil { photos.delete(index: index) }
                    return
                }
                if let saved { keep(saved, tick: tick) }
            } catch {
                log.write("Saving photo \(index) failed: \(describe(error))")
                saveFailures += 1
                if saveFailures >= 5 {
                    pause()
                    phase = .failed(Phone.freeBytes < 300_000_000
                        ? "Your iPhone is full, so photos can’t be saved."
                        : "Several photos in a row couldn’t be saved.")
                }
            }
            if ticket == mine { doneSaving() }
        }
    }

    private func keep(_ saved: Saved, tick: Int) {
        map = saved.map
        dots = saved.dots
        saveFailures = 0
        if let colour = saved.colour { scan.tint = Tint.nearest(red: colour.red, green: colour.green, blue: colour.blue) }
        ring.light(tick)
        // Until a quarter turn, the first guess at the middle is better than a box with no depth.
        if let found = saved.box, ring.canMeasure {
            box = found
            tracker?.refine(found)
            if round == 1 { scan.roughSize = found.size }
        }
        turn = ring.nextTurn(from: self.tick, keeping: turn)
        scan.photoCount += 1
        countSides()
        // The very first photo too, so a crash can't orphan it.
        if scan.photoCount == 1 || scan.photoCount % 5 == 0 { store.save(scan) }
        if scan.photoCount % 5 == 0 { Haptics.tick() }
        if scan.photoCount % 10 == 0 { log.write("\(scan.photoCount) photos, \(dots.count) dots. \(Phone.health)") }
        if ring.isFull, phase == .scanning { finishRound() }
    }

    // MARK: Small helpers

    /// The outline slides with the object. This takes a tap back to where the outline was made.
    private static func place(_ spot: CGPoint, in outline: Outline, from pose: CameraPose) -> CGPoint {
        guard let now = pose.upright(outline.centre), outline.distance > 0.01 else { return spot }
        let shrink = CGFloat(simd_distance(pose.position, outline.centre) / outline.distance)
        return CGPoint(x: outline.anchor.x + (spot.x - now.x) * shrink, y: outline.anchor.y + (spot.y - now.y) * shrink)
    }

    static func contains(_ point: CGPoint, in lines: [[CGPoint]]) -> Bool {
        lines.contains { line in
            var path = Path()
            path.addLines(line)
            path.closeSubpath()
            return path.contains(point)
        }
    }

    private func median(_ values: [Double]) -> Int { values.isEmpty ? 0 : Int(values.sorted()[values.count / 2]) }
}

/// What one look at one picture found.
private struct Look: Sendable {
    let mask: Mask
    let lines: [[CGPoint]]
    let surface: [SIMD3<Float>]
    /// Middle of the visible surface.
    let middle: SIMD3<Float>
    /// Real area facing the camera, in square metres.
    let area: Float

    init?(_ frame: FrameSnapshot, aim: Aim, quality: ObjectFinder.Quality) async throws {
        guard let picture = try await ObjectFinder.find(in: frame.image, aim: aim, quality: quality) else { return nil }
        self.init(frame, picture: picture)
    }

    init?(_ frame: FrameSnapshot, picture: CGImage) {
        guard let mask = Mask(picture) else { return nil }
        let surface = frame.surface(in: mask)
        guard surface.count >= 40 else { return nil }
        self.mask = mask
        self.surface = surface
        lines = mask.outlines()
        func median(_ values: [Float]) -> Float { values.sorted()[values.count / 2] }
        middle = SIMD3(median(surface.map(\.x)), median(surface.map(\.y)), median(surface.map(\.z)))
        let away = simd_distance(middle, frame.depthPose.position), lens = frame.pose
        let wholePicture = Float(lens.resolution.width * lens.resolution.height) / (lens.intrinsics[0][0] * lens.intrinsics[1][1])
        area = Float(mask.coverage) * wholePicture * away * away
    }
}

extension ScanSession: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) { update(frame) }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        log.write("Tracking: \(camera.trackingState)")
    }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        log.write("Camera failed: \(describe(error))")
        phase = .failed("The camera stopped.")
    }

    func sessionWasInterrupted(_ session: ARSession) {
        log.write("Camera interrupted.")
        pause()
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        log.write("Camera is back.")
        // With no photos yet there is no place to return to, so start fresh.
        guard ring.taken.isEmpty, [.choosing, .tracing, .locked, .fixing, .scanning, .paused, .lost].contains(phase) else { return }
        clearProgress()
        phase = .choosing
        run(reset: true)
    }

    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }
}

struct CameraView: UIViewRepresentable {
    let view: ARView
    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ view: ARView, context: Context) {}
}
