import RealityKit
import SwiftUI

@MainActor final class GuidedModel: ObservableObject {
    @Published private(set) var session: ObjectCaptureSession?
    @Published private(set) var message = "Starting Apple's camera."
    @Published private(set) var shots = 0
    @Published private(set) var stage = Stage.waiting

    enum Stage { case waiting, ready, detecting, capturing, over }

    private var tasks: [Task<Void, Never>] = []
    private var captureStart: Date?
    private var completedPass = false
    private let log = TestLog.shared

    func start() {
        guard session == nil, stage == .waiting else { return }
        log.begin(.guided)
        guard ObjectCaptureSession.isSupported else {
            finish(.fail, "Not supported on this phone.")
            return
        }
        Folders.makeEmpty(Folders.guidedImages)
        Folders.makeEmpty(Folders.guidedCheckpoints)
        var configuration = ObjectCaptureSession.Configuration()
        configuration.checkpointDirectory = Folders.guidedCheckpoints
        let session = ObjectCaptureSession()
        self.session = session

        tasks = [
            Task { [weak self] in for await state in session.stateUpdates { self?.changed(to: state) } },
            Task { [weak self] in
                for await feedback in session.feedbackUpdates where !feedback.isEmpty {
                    self?.log.write("Guided feedback: \(feedback.map { String(describing: $0) }.sorted().joined(separator: ", "))")
                }
            },
            Task { [weak self] in
                for await tracking in session.cameraTrackingUpdates { self?.log.write("Guided tracking: \(tracking)") }
            },
            Task { [weak self] in
                for await count in session.numberOfShotsTakenUpdates {
                    self?.shots = count
                    if count > 0, count % 10 == 0 { self?.log.write("Guided shots: \(count)") }
                }
            },
            Task { [weak self] in
                for await done in session.userCompletedScanPassUpdates where done {
                    self?.completedPass = true
                    self?.log.write("Guided: full circle completed.")
                }
            }
        ]
        session.start(imagesDirectory: Folders.guidedImages, configuration: configuration)
    }

    func detect() {
        guard let session else { return }
        log.write("Guided startDetecting returned \(session.startDetecting())")
    }

    func capture() { session?.startCapturing() }

    func done() {
        log.write("Guided finish pressed after \(seconds) s with \(shots) shots.")
        message = "Saving."
        session?.finish()
    }

    func close() {
        if stage != .over {
            session?.cancel()
            finish(.stopped, "Closed by hand with \(shots) shots.")
        }
        tasks.forEach { $0.cancel() }
        session = nil
    }

    private var seconds: Int { captureStart.map { Int(Date.now.timeIntervalSince($0)) } ?? 0 }

    private func changed(to state: ObjectCaptureSession.CaptureState) {
        log.write("Guided state: \(state)")
        switch state {
        case .initializing: break
        case .ready:
            stage = .ready
            message = "Put the object in the middle of the screen, then press Find object."
        case .detecting:
            stage = .detecting
            message = "Check the box fits the object. Drag its edges if it doesn't, then press Start capture."
        case .capturing:
            stage = .capturing
            captureStart = captureStart ?? .now
            message = "Walk slowly around the object for at least 60 seconds, then press Finish."
        case .finishing: message = "Saving."
        case .completed:
            let files = Folders.files(in: Folders.guidedImages).count
            finish(shots >= 20 ? .pass : .fail, "\(shots) shots, \(files) files, \(seconds) s, full circle \(completedPass).")
            session = nil
        case .failed(let error):
            log.write("Guided capture failed: \(describe(error))")
            finish(.fail, "Failed with \(error) after \(shots) shots.")
            session = nil
        @unknown default: break
        }
    }

    private func finish(_ outcome: Outcome, _ detail: String) {
        stage = .over
        message = "\(outcome.rawValue). \(detail)"
        log.end(.guided, outcome, detail)
    }
}

struct GuidedCaptureScreen: View {
    @StateObject private var model = GuidedModel()

    var body: some View {
        VStack(spacing: 0) {
            if let session = model.session {
                ObjectCaptureView(session: session)
            } else {
                Spacer()
            }
            TestPanel(message: model.stage == .capturing ? "\(model.shots) shots. \(model.message)" : model.message) {
                switch model.stage {
                case .ready: Button("Find object") { model.detect() }
                case .detecting: Button("Start capture") { model.capture() }
                case .capturing: Button("Finish") { model.done() }
                case .waiting, .over: EmptyView()
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.close() }
    }
}
