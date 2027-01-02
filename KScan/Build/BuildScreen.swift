import SwiftUI

struct BuildScreen: View {
    let onDone: (Scan?) -> Void

    @Environment(ScanStore.self) private var store
    @State private var builder: ModelBuilder
    @State private var askingToStop = false

    init(scan: Scan, onDone: @escaping (Scan?) -> Void) {
        self.onDone = onDone
        _builder = State(initialValue: ModelBuilder(scan: scan))
    }

    private var tint: Tint { builder.scan.tint }

    var body: some View {
        ZStack {
            Backdrop(tint: tint)
            if builder.phase == .done {
                ModelStage(scan: builder.scan, lift: 0.14).ignoresSafeArea().transition(.opacity)
            }
            BottomPanel {
                switch builder.phase {
                case .waiting:
                    Headline(title: "Build stopped", note: "Your scan is saved. You can build it whenever you like.")
                    MainButton("Build model", tint: tint) { builder.start(store: store) }
                    GlassButton("Back to library") { onDone(nil) }
                case .building:
                    Headline(title: "Building model", note: timeLeft)
                    ProgressView(value: builder.fraction)
                        .tint(tint.main)
                        .padding(.bottom, Space.margin)
                        .accessibilityLabel("Building your model")
                    GlassButton("Cancel") { askingToStop = true }
                case .done:
                    Headline(title: "Model ready", note: "Saved to your library")
                    if let size = builder.scan.modelSize { Readout(size: size, unit: unit).padding(.bottom, Space.margin) }
                    MainButton("View model", tint: tint) { onDone(builder.scan) }
                case .failed(let reason):
                    Headline(title: "Couldn’t build model", note: reason)
                    MainButton("Try again", tint: tint) { builder.start(store: store) }
                    GlassButton("Back to library") { onDone(nil) }
                }
            }
        }
        .animation(.easeOut(duration: 0.4), value: builder.phase)
        .onAppear { if builder.phase == .waiting { builder.start(store: store) } }
        .onDisappear { builder.cancel() }
        .confirmationDialog("Stop building?", isPresented: $askingToStop, titleVisibility: .visible) {
            Button("Stop", role: .destructive) { builder.cancel() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your scan is kept, but the model will start again from the beginning.")
        }
    }

    @AppStorage("unit") private var unit = LengthUnit.regional

    private var timeLeft: String {
        guard let left = builder.secondsLeft, left.isFinite, left > 0 else { return "This takes a few minutes. Keep K Scan open." }
        if left < 60 { return "Less than a minute left. Keep K Scan open." }
        let minutes = Int((left / 60).rounded(.up))
        return "About \(minutes) minutes left. Keep K Scan open."
    }
}
