import ARKit
import AVFoundation
import RealityKit
import RoomPlan
import SwiftUI

// Deliberately plain: this app answers questions. The approved design starts in Phase 1.
struct HomeView: View {
    @ObservedObject private var log = TestLog.shared
    @State private var active: TestID?
    @State private var settling = false
    @State private var copied = false
    @State private var cameraDenied = false

    var body: some View {
        NavigationStack {
            List {
                if let test = log.interruptedTest {
                    Section("Last time") {
                        Text("The app stopped during test \(test). The log was saved.")
                        Button("Copy previous log") { UIPasteboard.general.string = log.previousText }
                    }
                }
                Section {
                    Button(copied ? "Copied" : "Copy log") {
                        UIPasteboard.general.string = log.fullText
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copied = false
                        }
                    }
                    .bold()
                    NavigationLink("Read log") { LogView() }
                } footer: {
                    Text("Copies every run so far, including any that crashed.")
                }
                Section("Tests") {
                    ForEach(TestID.allCases) { test in
                        Button { run(test) } label: { row(test) }
                            .disabled(settling)
                    }
                }
            }
            .navigationTitle("Scan Test \(DeviceInfo.buildNumber)")
        }
        .fullScreenCover(item: $active, onDismiss: settle) { test in
            screen(test)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .alert("Camera is off for this app", isPresented: $cameraDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Turn on Camera in Settings, then run the test again.")
        }
    }

    private func row(_ test: TestID) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(test.rawValue). \(test.title)")
                Text(test.hint).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(log.outcomes[test.rawValue] ?? "Not run").font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func screen(_ test: TestID) -> some View {
        switch test {
        case .guided: GuidedCaptureScreen()
        case .capture: CaptureScreen()
        case .buildWithDepth, .buildPhotosOnly, .buildGuided: BuildScreen(test: test)
        case .outline: OutlineScreen()
        case .room: RoomScreen()
        case .zip: ZipScreen()
        case .device, .support: LogView()
        }
    }

    private func run(_ test: TestID) {
        switch test {
        case .device: deviceTest()
        case .support: supportTest()
        default:
            guard test.usesCamera else { active = test; return }
            Task {
                if await AVCaptureDevice.requestAccess(for: .video) {
                    active = test
                } else {
                    log.write("Camera permission is off, so test \(test.rawValue) can't run.")
                    cameraDenied = true
                }
            }
        }
    }

    /// Gives iOS time to release the camera before another test can take it.
    private func settle() {
        settling = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            settling = false
        }
    }

    private func deviceTest() {
        log.begin(.device)
        log.write(DeviceInfo.summary)
        log.write("Total memory \(ProcessInfo.processInfo.physicalMemory / 1_000_000) MB. Low Power Mode \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off").")
        log.end(.device, .pass, "Values shown above.")
    }

    private func supportTest() {
        log.begin(.support)
        let guided = ObjectCaptureSession.isSupported
        let build = PhotogrammetrySession.isSupported
        log.write("ObjectCaptureSession.isSupported = \(guided)")
        log.write("PhotogrammetrySession.isSupported = \(build)")
        log.write("RoomCaptureSession.isSupported = \(RoomCaptureSession.isSupported)")
        log.write("ARKit scene depth = \(ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth))")
        log.write("ARKit mesh = \(ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh))")
        if build {
            let limits = PhotogrammetrySession.limits
            log.write("Build limits: \(limits.maximumNumberOfInputImages) photos, \(limits.maximumInputImageDimension) pixels on the long side.")
        }
        log.end(.support, guided && build ? .pass : .fail, "Guided capture \(guided), model building \(build).")
    }
}

struct LogView: View {
    @ObservedObject private var log = TestLog.shared

    var body: some View {
        ScrollView {
            Text(log.lines.joined(separator: "\n"))
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle("Log")
    }
}

/// Text and buttons at the bottom of every test, with Close always available.
struct TestPanel<Buttons: View>: View {
    let message: String
    @ViewBuilder let buttons: Buttons
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(message).frame(maxWidth: .infinity, alignment: .leading)
            buttons.buttonStyle(.borderedProminent)
            Button("Close test") { dismiss() }.buttonStyle(.bordered)
        }
        .padding()
        .background(.background)
    }
}
