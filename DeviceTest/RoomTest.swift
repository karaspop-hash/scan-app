import QuickLook
import RoomPlan
import SwiftUI

@objc(ScanTestRoomModel)
@MainActor final class RoomModel: NSObject, ObservableObject {
    @Published private(set) var message = "Point the phone at a wall and walk slowly around the room."
    @Published private(set) var stage = Stage.waiting
    @Published var opened: URL?

    enum Stage { case waiting, scanning, processing, judging, over }

    let view = RoomCaptureView(frame: CGRect(x: 0, y: 0, width: 402, height: 700))
    private(set) var result: URL?
    private let log = TestLog.shared
    private var lastCounts = ""

    override init() { super.init() }

    // RoomPlan's delegate must be able to be archived, though this app never does it.
    nonisolated required init?(coder: NSCoder) { nil }
    nonisolated func encode(with coder: NSCoder) {}

    func start() {
        guard stage == .waiting else { return }
        log.begin(.room)
        guard RoomCaptureSession.isSupported else {
            finish(.fail, "RoomPlan isn't supported on this phone.")
            return
        }
        Folders.make(Folders.models)
        view.captureSession.delegate = self
        view.delegate = self
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        stage = .scanning
    }

    func done() {
        log.write("Room scan stopped by hand. Processing.")
        stage = .processing
        message = "Working out the room."
        view.captureSession.stop()
    }

    func judge(_ good: Bool) {
        finish(good ? .pass : .fail, "\(good ? "Exported, and it looks like the room." : "Exported, but it doesn't look right.") \(lastCounts)")
    }

    func close() {
        if stage == .scanning { view.captureSession.stop() }
        finish(.stopped, "Closed by hand. \(lastCounts)")
    }

    private func counts(_ room: CapturedRoom) -> String {
        "\(room.walls.count) walls, \(room.doors.count) doors, \(room.windows.count) windows, \(room.objects.count) objects."
    }

    fileprivate func updated(_ room: CapturedRoom) {
        let now = counts(room)
        if now != lastCounts {
            lastCounts = now
            log.write("Room so far: \(now)")
        }
    }

    fileprivate func finished(_ room: CapturedRoom, _ error: (any Error)?) {
        if let error { log.write("Room processing error: \(describe(error))") }
        lastCounts = counts(room)
        let file = Folders.models.appending(path: "test-6-room.usdz")
        try? FileManager.default.removeItem(at: file)
        do {
            try room.export(to: file, exportOptions: .mesh)
            log.write("Room exported: \(Folders.megabytes(file)). \(lastCounts)")
            result = file
            stage = .judging
            message = "Press Open room, look around it, press Done, then say whether it looks right."
        } catch {
            log.write("Room export failed: \(describe(error))")
            finish(.fail, "The room could not be exported. \(lastCounts)")
        }
    }

    fileprivate func finish(_ outcome: Outcome, _ detail: String) {
        guard stage != .over else { return }
        stage = .over
        message = "\(outcome.rawValue). \(detail)"
        log.end(.room, outcome, detail)
    }

    fileprivate func note(_ text: String) { log.write(text) }
}

extension RoomModel: @preconcurrency RoomCaptureViewDelegate {
    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: (any Error)?) -> Bool {
        if let error { note("Room scan ended with an error: \(describe(error))") }
        // Saved before processing, because processing is where crashes have been reported.
        do {
            let file = Folders.models.appending(path: "test-6-raw.json")
            try JSONEncoder().encode(roomDataForProcessing).write(to: file, options: .atomic)
            note("Raw room data saved: \(Folders.megabytes(file)).")
        } catch {
            note("Raw room data could not be saved: \(describe(error))")
        }
        return true
    }

    func captureView(didPresent processedResult: CapturedRoom, error: (any Error)?) {
        finished(processedResult, error)
    }
}

extension RoomModel: RoomCaptureSessionDelegate {
    nonisolated func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
        Task { @MainActor in self.updated(room) }
    }

    nonisolated func captureSession(_ session: RoomCaptureSession, didProvide instruction: RoomCaptureSession.Instruction) {
        TestLog.shared.write("Room instruction: \(instruction)")
    }
}

struct RoomPreview: UIViewRepresentable {
    let view: RoomCaptureView
    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ view: RoomCaptureView, context: Context) {}
}

struct RoomScreen: View {
    @StateObject private var model = RoomModel()

    var body: some View {
        VStack(spacing: 0) {
            RoomPreview(view: model.view)
            TestPanel(message: model.message) {
                switch model.stage {
                case .scanning: Button("Finish") { model.done() }
                case .judging:
                    Button("Open room") { model.opened = model.result }
                    Button("Looks like the room") { model.judge(true) }
                    Button("Doesn't look right") { model.judge(false) }
                case .waiting, .processing, .over: EmptyView()
                }
            }
        }
        .quickLookPreview($model.opened)
        .onAppear { model.start() }
        .onDisappear { if model.opened == nil { model.close() } }
    }
}
