import AVFoundation
import SwiftUI
import UIKit

/// One scan from start to finish: scan, flip, scan again, review, build.
struct ScanFlow: View {
    let onFinish: (Scan?) -> Void

    @Environment(ScanStore.self) private var store
    @State private var step = Step.checking
    @State private var session: ScanSession?
    @State private var asking = false

    private enum Step: Equatable { case checking, cameraOff, noSpace, scan, flip, review, build }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            switch step {
            case .checking: ProgressView()
            case .cameraOff: cameraOff
            case .noSpace: noSpace
            case .scan:
                if let session { ScanScreen(session: session, onDone: roundDone, onKeep: showReview, onLeave: discard) }
            case .flip: flip
            case .review: review
            case .build:
                if let session { BuildScreen(scan: session.scan, onDone: onFinish) }
            }
        }
        .animation(.easeOut(duration: 0.35), value: step)
        .statusBarHidden(step == .scan)
        .task { await begin() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            session?.stop()
        }
        .confirmationDialog("Discard scan?", isPresented: $asking, titleVisibility: .visible) {
            Button("Discard", role: .destructive, action: discard)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You’ll need to walk around the object again.")
        }
    }

    private func begin() async {
        guard step == .checking || step == .cameraOff else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            AppLog.shared.write("Camera permission is off.")
            step = .cameraOff
            return
        }
        guard session == nil else { return }
        do {
            let new = ScanSession(scan: try store.begin(), store: store)
            session = new
            step = .scan
            new.start()
        } catch {
            AppLog.shared.write("Could not make a folder for the scan: \(describe(error))")
            step = .noSpace
        }
    }

    private func roundDone() {
        guard let session else { return }
        if session.round == 1 {
            step = .flip
        } else {
            showReview()
        }
    }

    private func showReview() {
        session?.stop()
        step = .review
    }

    private func discard() {
        if let session {
            session.stop()
            store.delete(session.scan)
        }
        onFinish(nil)
    }

    private var close: some View {
        HStack {
            RoundButton(symbol: "xmark", label: "Close") { asking = true }
            Spacer()
        }
        .padding(.horizontal, Space.margin)
    }

    private var flip: some View {
        ZStack {
            Backdrop(tint: .scanning)
            BottomPanel {
                Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.system(size: 72, weight: .light))
                    .foregroundStyle(Tint.scanning.main)
                    .padding(.bottom, Space.margin)
                    .accessibilityHidden(true)
                Headline(title: "Now flip it over", note: "The bottom was hidden underneath. Turn the object over, then walk around it again.")
                MainButton("I’ve flipped it", tint: .scanning) {
                    session?.beginSecondRound()
                    step = .scan
                }
                GlassButton("Skip the bottom", action: showReview)
            }
        }
        .safeAreaInset(edge: .top) { close }
    }

    @ViewBuilder private var review: some View {
        if let session {
            let words = summary(of: session.scan)
            ZStack {
                Backdrop(tint: session.scan.tint)
                BottomPanel {
                    Headline(title: words.title, note: words.note)
                    MainButton("Build model", tint: session.scan.tint) { step = .build }
                }
            }
            .safeAreaInset(edge: .top) { close }
        }
    }

    /// Says exactly what has photos and what doesn't.
    private func summary(of scan: Scan) -> (title: String, note: String) {
        let all = Ring.ticks, top = all - scan.sides, under = all - scan.bottomSides
        let bottom = scan.bottomSides == 0 ? " The bottom wasn’t scanned, so it will be missing." : ""
        if scan.sides < all * 7 / 10 {
            return ("Only part was captured", "\(scan.sides) of \(all) sides have a photo. The rest may be missing or blurry.\(bottom)")
        }
        if scan.bottomSides == 0 {
            return top == 0 ? ("Bottom not scanned", "The underside will be missing from your model.")
                : ("Almost complete", "\(top) of \(all) sides have no photo and may look blurry.\(bottom)")
        }
        if top + under == 0 { return ("Every side captured", "Your scan is ready to become a model.") }
        return ("Almost complete", "Sides without a photo: \(top) in round 1 and \(under) in round 2. They may look blurry.")
    }

    private var cameraOff: some View {
        ZStack {
            Backdrop(tint: .scanning)
            BottomPanel {
                Headline(title: "Camera is off", note: "Turn it on in Settings to start scanning. Tap Open Settings, turn on Camera, then come back here.")
                MainButton("Open Settings", tint: .scanning) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                GlassButton("Not now") { onFinish(nil) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await begin() }
        }
    }

    private var noSpace: some View {
        ZStack {
            Backdrop(tint: .scanning)
            BottomPanel {
                Headline(title: "Can’t start a scan", note: "Your iPhone couldn’t make room for it. Free up some space, then try again.")
                MainButton("Close", tint: .scanning) { onFinish(nil) }
            }
        }
    }
}
