import QuickLook
import RealityKit
import SwiftUI

/// Lets the screen cancel a session that is running on another thread.
private final class SessionBox: @unchecked Sendable {
    private let lock = NSLock()
    private var session: PhotogrammetrySession?

    func hold(_ new: PhotogrammetrySession?) { lock.withLock { session = new } }
    func cancel() { lock.withLock { session }?.cancel() }
}

@MainActor final class BuildModel: ObservableObject {
    @Published private(set) var message = "Preparing the photos."
    @Published private(set) var stage = Stage.waiting
    @Published var opened: URL?

    enum Stage { case waiting, building, judging, over }

    let test: TestID
    private(set) var result: URL?
    private let log = TestLog.shared
    private let box = SessionBox()
    private var heartbeat: Task<Void, Never>?

    init(test: TestID) { self.test = test }

    func start() {
        guard stage == .waiting else { return }
        log.begin(test)
        stage = .building
        Folders.make(Folders.models)
        let output = Folders.models.appending(path: "test-\(test.rawValue).usdz")
        try? FileManager.default.removeItem(at: output)

        let began = Date.now
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { return }
                self.log.write("Still building at \(Int(Date.now.timeIntervalSince(began))) s. \(self.message) \(DeviceInfo.health)")
            }
        }
        let test = test, box = box
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await Self.build(test, to: output, box: box) { text in
                        Task { @MainActor [weak self] in
                            if self?.stage == .building { self?.message = text }
                        }
                    }
                }.value
                heartbeat?.cancel()
                guard stage == .building else { return }
                await check(output)
            } catch {
                heartbeat?.cancel()
                log.write("Build failed: \(describe(error))")
                finish(.fail, "\(error)")
            }
        }
    }

    func judge(_ good: Bool) {
        finish(good ? .pass : .fail, good ? "Opened, and it looks like the object." : "Opened, but it doesn't look like the object.")
    }

    func close() {
        heartbeat?.cancel()
        box.cancel()
        if stage == .judging {
            finish(.stopped, "A model file was made, but nobody said whether it looks right.")
        } else {
            finish(.stopped, "Closed by hand. \(message)")
        }
    }

    private func check(_ url: URL) async {
        guard FileManager.default.fileExists(atPath: url.path) else {
            finish(.fail, "The build ended without making a file.")
            return
        }
        log.write("Model file made: \(Folders.megabytes(url)).")
        do {
            let size = try await Entity(contentsOf: url).visualBounds(relativeTo: nil).extents * 100
            log.write(String(format: "Model size: %.1f x %.1f x %.1f cm (width, height, depth).", size.x, size.y, size.z))
        } catch {
            log.write("Could not measure the model: \(describe(error))")
        }
        result = url
        stage = .judging
        message = "A model was made. Press Open model, turn it around, press Done, then say whether it looks like your object."
    }

    private func finish(_ outcome: Outcome, _ detail: String) {
        guard stage != .over else { return }
        stage = .over
        message = "\(outcome.rawValue). \(detail)"
        log.end(test, outcome, detail)
    }

    private enum BuildError: Error { case notSupported, noPhotos, cancelled }

    private nonisolated static func build(_ test: TestID, to output: URL, box: SessionBox,
                                          report: @escaping @Sendable (String) -> Void) async throws {
        let log = TestLog.shared
        guard PhotogrammetrySession.isSupported else { throw BuildError.notSupported }
        var configuration = PhotogrammetrySession.Configuration()
        let session: PhotogrammetrySession
        switch test {
        case .buildWithDepth:
            let records = FrameStore.records()
            guard !records.isEmpty else { throw BuildError.noPhotos }
            log.write("Building from \(records.count) of our photos, \(records.filter { $0.depth != nil }.count) with depth and gravity.")
            configuration.sampleOrdering = .sequential
            // Lazy, so photos load one at a time instead of all at once.
            session = try PhotogrammetrySession(input: records.lazy.compactMap { FrameStore.sample($0) }, configuration: configuration)
        case .buildPhotosOnly:
            let count = Folders.files(in: Folders.photos).count
            guard count > 0 else { throw BuildError.noPhotos }
            log.write("Building from a folder of \(count) plain photos.")
            configuration.sampleOrdering = .sequential
            session = try PhotogrammetrySession(input: Folders.photos, configuration: configuration)
        default:
            let count = Folders.files(in: Folders.guidedImages).count
            guard count > 0 else { throw BuildError.noPhotos }
            let checkpoints = Folders.files(in: Folders.guidedCheckpoints).count
            log.write("Building from \(count) of Apple's photos, with \(checkpoints) checkpoint files.")
            if checkpoints > 0 { configuration.checkpointDirectory = Folders.guidedCheckpoints }
            session = try PhotogrammetrySession(input: Folders.guidedImages, configuration: configuration)
        }
        box.hold(session)
        defer { box.hold(nil) }
        try session.process(requests: [.modelFile(url: output, detail: .reduced, geometry: nil)])
        report("Reading the photos.")

        var failure: (any Error)?
        var lastTenth = -1
        var lastStage = ""
        messages: for try await message in session.outputs {
            switch message {
            case .inputComplete: log.write("Build: photos read. \(DeviceInfo.health)")
            case .requestProgress(_, let fraction):
                report("Building: \(Int(fraction * 100))%.")
                if Int(fraction * 10) > lastTenth {
                    lastTenth = Int(fraction * 10)
                    log.write("Build: \(Int(fraction * 100))%. \(DeviceInfo.health)")
                }
            case .requestProgressInfo(_, let info):
                let stage = info.processingStage.map { "\($0)" } ?? "unknown"
                if stage != lastStage {
                    lastStage = stage
                    log.write("Build stage: \(stage), about \(info.estimatedRemainingTime.map { "\(Int($0)) s" } ?? "unknown time") left.")
                }
            case .requestComplete: log.write("Build: request complete.")
            case .requestError(_, let error):
                failure = error
                log.write("Build request error: \(describe(error))")
            case .invalidSample(let id, let reason): log.write("Build: photo \(id) rejected: \(reason)")
            case .skippedSample(let id): log.write("Build: photo \(id) skipped.")
            case .automaticDownsampling: log.write("Build: iOS shrank the photos to save memory.")
            case .stitchingIncomplete: log.write("Build: iOS could not join every photo.")
            case .processingComplete:
                log.write("Build: processing complete.")
                break messages
            case .processingCancelled: throw BuildError.cancelled
            @unknown default: log.write("Build: other message \(message)")
            }
        }
        if let failure { throw failure }
    }
}

struct BuildScreen: View {
    @StateObject private var model: BuildModel

    init(test: TestID) { _model = StateObject(wrappedValue: BuildModel(test: test)) }

    var body: some View {
        VStack {
            Spacer()
            if model.stage == .building { ProgressView().controlSize(.large) }
            Spacer()
            TestPanel(message: "\(model.test.rawValue). \(model.test.title)\n\n\(model.message)") {
                if model.stage == .building { Text("Keep the app open.").font(.footnote) }
                if model.stage == .judging {
                    Button("Open model") { model.opened = model.result }
                    Button("Looks like my object") { model.judge(true) }
                    Button("Doesn't look right") { model.judge(false) }
                }
            }
        }
        .quickLookPreview($model.opened)
        .onAppear { model.start() }
        // Quick Look can cover this screen without closing it, so cleanup waits for the model to go away.
        .onDisappear { if model.opened == nil { model.close() } }
    }
}
