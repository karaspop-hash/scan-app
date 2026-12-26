import ARKit
import RealityKit
import SwiftUI

struct CameraPreview: UIViewRepresentable {
    let view: ARView
    func makeUIView(context: Context) -> ARView { view }
    func updateUIView(_ view: ARView, context: Context) {}
}

enum CameraSetup {
    static func configuration() -> ARWorldTrackingConfiguration {
        let configuration = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics.insert(.sceneDepth)
        }
        if let format = ARWorldTrackingConfiguration.recommendedVideoFormatForHighResolutionFrameCapturing {
            configuration.videoFormat = format
        }
        let format = configuration.videoFormat
        TestLog.shared.write("ARKit video \(Int(format.imageResolution.width))x\(Int(format.imageResolution.height)) at \(format.framesPerSecond) fps, scene depth \(configuration.frameSemantics.contains(.sceneDepth)).")
        return configuration
    }
}

@MainActor final class CaptureModel: NSObject, ObservableObject {
    @Published private(set) var message = "Starting the camera."
    @Published private(set) var stage = Stage.waiting
    @Published private(set) var saved = 0

    enum Stage { case waiting, ready, capturing, saving, over }

    let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    private let log = TestLog.shared
    private let maximum = 60
    private var centre = SIMD3<Float>.zero
    private var directions: Set<Int> = []
    private var withDepth = 0
    private var fullResolution = 0
    private var attempt = 0
    private var busy = false
    private var requestedAt: TimeInterval = 0
    private var requestFailures = 0
    private var lastFrame: (time: TimeInterval, position: SIMD3<Float>, forward: SIMD3<Float>)?
    private var speed: Float = 0
    private var turning: Float = 0
    private var skippedFast = 0
    private var skippedTracking = 0

    func start() {
        guard stage == .waiting else { return }
        log.begin(.capture)
        guard ARWorldTrackingConfiguration.isSupported else {
            finish(.fail, "ARKit world tracking isn't supported.")
            return
        }
        view.session.delegate = self
        view.session.run(CameraSetup.configuration(), options: [.resetTracking, .removeExistingAnchors])
        stage = .ready
        message = "Stand about half a metre from the object. Put it in the middle of the screen, then press Start."
    }

    func begin() {
        guard let frame = view.session.currentFrame,
              let point = FrameMath.worldPoint(frame, at: CGPoint(x: 0.5, y: 0.5)) else {
            message = "No LiDAR depth in the middle yet. Hold still, then press Start again."
            log.write("Start pressed, but there was no depth at the centre. Tracking \(frameState).")
            return
        }
        centre = point
        // Replaces photos from an earlier run of this same test.
        Folders.makeEmpty(Folders.photos)
        Folders.makeEmpty(Folders.data)
        log.write(String(format: "Object found %.2f m away. Capture started.", simd_distance(position(frame), point)))
        stage = .capturing
        message = "Walk slowly all the way around it, keeping it in the middle."
    }

    func done() {
        stage = .saving
        message = "Saving the last photo."
        Task {
            for _ in 0..<60 where busy { try? await Task.sleep(for: .milliseconds(100)) }
            view.session.pause()
            let detail = "\(saved) photos, \(withDepth) with depth, \(fullResolution) full resolution, \(directions.count) directions. Skipped frames: \(skippedFast) too fast, \(skippedTracking) poor tracking."
            finish(withDepth >= 30 ? .pass : .fail, detail)
        }
    }

    func close() {
        view.session.pause()
        if stage != .over { finish(.stopped, "Closed by hand with \(saved) photos.") }
    }

    private var frameState: String { view.session.currentFrame.map { "\($0.camera.trackingState)" } ?? "no frame" }

    private func position(_ frame: ARFrame) -> SIMD3<Float> {
        let p = frame.camera.transform.columns.3
        return SIMD3(p.x, p.y, p.z)
    }

    private func updateMotion(_ frame: ARFrame) {
        let here = position(frame)
        let axis = frame.camera.transform.columns.2
        let forward = SIMD3(axis.x, axis.y, axis.z)
        if let last = lastFrame {
            let dt = Float(frame.timestamp - last.time)
            if dt > 0 {
                let angle = acos(min(1, max(-1, simd_dot(forward, last.forward))))
                speed += (simd_distance(here, last.position) / dt - speed) * 0.2
                turning += (angle / dt - turning) * 0.2
            }
        }
        lastFrame = (frame.timestamp, here, forward)
    }

    private func update(_ frame: ARFrame) {
        updateMotion(frame)
        guard stage == .capturing else { return }
        if busy {
            // iOS can fail to answer a full-size photo request. Don't let that end the test.
            if requestedAt > 0, frame.timestamp - requestedAt > 5 {
                log.write("Full-size photo request got no answer in 5 s.")
                requestFailures += 1
                attempt += 1
                requestedAt = 0
                busy = false
            }
            return
        }
        guard case .normal = frame.camera.trackingState else { skippedTracking += 1; return }
        let offset = position(frame) - centre
        let distance = simd_length(offset)
        guard distance > 0.05 else { return }
        let degrees = atan2(offset.x, offset.z) * 180 / .pi + 180
        let elevation = asin(offset.y / distance) * 180 / .pi
        // One slot for every 10 degrees, with a second ring for photos taken from higher up.
        let slot = Int(degrees / 10) % 36 + (elevation >= 35 ? 36 : 0)
        guard !directions.contains(slot) else { return }
        guard speed < 0.4, turning < 0.7 else {
            skippedFast += 1
            message = "\(saved) photos. Slow down a little."
            return
        }
        take(frame, slot: slot, angle: degrees, elevation: elevation, distance: distance)
    }

    private func take(_ frame: ARFrame, slot: Int, angle: Float, elevation: Float, distance: Float) {
        busy = true
        attempt += 1
        let ticket = attempt
        let nearbyDepth = frame.sceneDepth
        guard requestFailures < 3 else {
            requestedAt = 0
            store(frame, nearbyDepth, slot, angle, elevation, distance, full: false)
            return
        }
        requestedAt = frame.timestamp
        view.session.captureHighResolutionFrame { [weak self] photo, error in
            Task { @MainActor in
                guard let self, self.attempt == ticket else { return }
                self.requestedAt = 0
                if let photo {
                    self.store(photo, photo.sceneDepth ?? nearbyDepth, slot, angle, elevation, distance, full: true)
                } else {
                    self.requestFailures += 1
                    self.log.write("Full-size photo failed: \(error.map(describe) ?? "no reason given")")
                    self.busy = false
                }
            }
        }
    }

    private func store(_ frame: ARFrame, _ depth: ARDepthData?, _ slot: Int, _ angle: Float, _ elevation: Float,
                       _ distance: Float, full: Bool) {
        let index = saved
        if index == 0 {
            let image = frame.capturedImage
            log.write("First photo \(CVPixelBufferGetWidth(image))x\(CVPixelBufferGetHeight(image)), saved at \(Int(FrameStore.longSide)) on the long side, depth \(depth.map { "\(CVPixelBufferGetWidth($0.depthMap))x\(CVPixelBufferGetHeight($0.depthMap))" } ?? "none").")
        }
        Task {
            do {
                let record = try await Task.detached(priority: .userInitiated) {
                    try FrameStore.save(index: index, frame: frame, depthData: depth, angle: angle,
                                        elevation: elevation, distance: distance, highResolution: full)
                }.value
                directions.insert(slot)
                saved += 1
                if record.depth != nil { withDepth += 1 }
                if full { fullResolution += 1 }
                message = "\(saved) photos. You need 30 or more, from all the way around."
                if saved % 10 == 0 { log.write("Saved \(saved) photos, \(withDepth) with depth. \(DeviceInfo.health)") }
            } catch {
                log.write("Saving photo \(index) failed: \(describe(error))")
            }
            busy = false
            if saved >= maximum, stage == .capturing { done() }
        }
    }

    private func finish(_ outcome: Outcome, _ detail: String) {
        stage = .over
        message = "\(outcome.rawValue). \(detail)"
        log.end(.capture, outcome, detail)
    }
}

extension CaptureModel: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) { update(frame) }

    func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        log.write("Our capture tracking: \(camera.trackingState)")
    }

    func session(_ session: ARSession, didFailWithError error: any Error) {
        log.write("ARKit failed: \(describe(error))")
        if stage != .over { finish(.fail, "ARKit stopped with an error after \(saved) photos.") }
    }

    func sessionWasInterrupted(_ session: ARSession) { log.write("ARKit was interrupted.") }
    func sessionInterruptionEnded(_ session: ARSession) { log.write("ARKit interruption ended.") }
}

struct CaptureScreen: View {
    @StateObject private var model = CaptureModel()

    var body: some View {
        VStack(spacing: 0) {
            CameraPreview(view: model.view)
                .overlay { Image(systemName: "plus").font(.title).foregroundStyle(.white) }
            TestPanel(message: model.message) {
                switch model.stage {
                case .ready: Button("Start") { model.begin() }
                case .capturing: Button("Finish") { model.done() }
                case .waiting, .saving, .over: EmptyView()
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.close() }
    }
}
