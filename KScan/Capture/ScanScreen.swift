import Accessibility
import SwiftUI

/// The camera screen, from picking the object to the last side of the ring.
struct ScanScreen: View {
    let session: ScanSession
    let onDone: () -> Void
    /// Stops here and keeps the photos so far.
    let onKeep: () -> Void
    let onLeave: () -> Void

    @AppStorage("unit") private var unit = LengthUnit.regional
    @State private var askingToLeave = false
    @State private var askingToRestart = false

    private var tint: Tint { .scanning }
    private var hasFailed: Bool { if case .failed = session.phase { true } else { false } }

    var body: some View {
        ZStack {
            GeometryReader { space in
                CameraView(view: session.view)
                    .overlay { ScanOverlay(session: session, unit: unit) }
                    .contentShape(Rectangle())
                    .onTapGesture { session.tap($0, in: space.size) }
                    .accessibilityElement()
                    .accessibilityLabel("Camera")
                    .accessibilityHint("Double tap to pick the object in the middle of the picture.")
                    .accessibilityAction { session.tap(CGPoint(x: space.size.width / 2, y: space.size.height / 2), in: space.size) }
            }
            .ignoresSafeArea()
            LinearGradient(stops: [.init(color: .black.opacity(0.72), location: 0), .init(color: .clear, location: 0.2),
                                   .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.9), location: 0.77)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            panel
        }
        .safeAreaInset(edge: .top) { header }
        .onChange(of: session.phase) { _, phase in
            guard phase == .roundDone else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(900))
                if session.phase == .roundDone { onDone() }
            }
        }
        .onChange(of: cue.title) { _, title in
            AccessibilityNotification.Announcement("\(title). \(cue.note)").post()
        }
        .confirmationDialog("Discard scan?", isPresented: $askingToLeave, titleVisibility: .visible) {
            if session.round == 2 {
                Button("Skip the bottom") {
                    session.dropSecondRound()
                    onKeep()
                }
            }
            Button("Discard", role: .destructive, action: onLeave)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(session.round == 1 ? "You’ll lose what you’ve captured so far." : "You can keep round 1 by skipping the bottom.")
        }
        .confirmationDialog(session.round == 1 ? "Start over?" : "Start round 2 over?", isPresented: $askingToRestart, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { session.startOver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The photos from this round will be deleted.")
        }
    }

    private var header: some View {
        HStack {
            RoundButton(symbol: "xmark", label: "Close") {
                session.pause()
                if session.scan.photoCount > 0 { askingToLeave = true } else { onLeave() }
            }
            Spacer()
            if !session.ring.taken.isEmpty, session.phase != .roundDone, !hasFailed {
                RoundButton(symbol: "arrow.counterclockwise", label: "Start over") {
                    session.pause()
                    askingToRestart = true
                }
            }
        }
        .padding(.horizontal, Space.margin)
    }

    private var panel: some View {
        BottomPanel(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: Space.hair) {
                HStack(spacing: Space.small) {
                    if cue.isWarning { Image(systemName: "exclamationmark.triangle").accessibilityHidden(true) }
                    Text(cue.title)
                }
                .type(.cue)
                .foregroundStyle(cue.isWarning ? Palette.warning : Palette.text)
                Text(cue.note).type(.note).foregroundStyle(Palette.overCamera)
            }
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.25), value: cue)
            HStack {
                if !session.ring.taken.isEmpty {
                    Text("Round \(session.round): \(Int(session.ring.fraction * 100))% of the way round")
                }
                Spacer()
                if session.outline != nil, session.distance > 0 { Text("\(unit.rough(session.distance)) away") }
            }
            .type(.note)
            .foregroundStyle(Palette.text)
            .frame(minHeight: Space.margin)
            buttons
        }
    }

    @ViewBuilder private var buttons: some View {
        switch session.phase {
        case .starting, .downloading, .choosing, .tracing, .lost, .roundDone:
            EmptyView()
        case .locked:
            MainButton(session.round == 1 ? "Start scan" : "Start round 2", tint: tint) { session.resume() }
            GlassButton("Fix outline") { session.beginFixing() }
        case .fixing:
            MainButton("Done", tint: tint) { session.endFixing() }
            GlassButton("Undo last tap") { session.undoFix() }.disabled(!session.hasFixes)
        case .scanning:
            GlassButton("Pause") { session.pause() }
        case .paused:
            MainButton("Continue", tint: tint) { session.resume() }
            if session.canFinishEarly { GlassButton("Finish round") { session.finishRound() } }
        case .failed:
            if session.canKeep {
                MainButton("Keep my photos", tint: tint, action: onKeep)
                GlassButton("Discard scan", role: .destructive) { askingToLeave = true }
            } else {
                MainButton("Close", tint: tint, action: onLeave)
            }
        }
    }

    private struct Cue: Equatable {
        var title: String
        var note: String
        var isWarning = false
    }

    private var cue: Cue {
        switch session.phase {
        case .starting: Cue(title: "Getting ready", note: "Starting the camera.")
        case .downloading: Cue(title: "Getting ready", note: "Downloading the tool that finds objects.")
        case .choosing: Cue(title: "Tap an object", note: session.hint ?? "An outline will show what gets scanned.")
        case .tracing: Cue(title: "Tracing the outline", note: "Hold your phone steady.")
        case .locked: Cue(title: "Locked on", note: session.round == 1 ? "To switch, tap a different object." : "Same object, other side up.")
        case .fixing: Cue(title: "Fix the outline", note: session.hint ?? "Tap a missing part to add it, or an outlined part to leave it out.")
        case .paused: Cue(title: "Paused", note: "Continue from the bright mark on the ring.")
        case .lost: Cue(title: "Object lost", note: session.hint ?? "Point at it again, then tap it.", isWarning: true)
        case .roundDone: Cue(title: "Round \(session.round) done", note: session.round == 1 ? "One more to get the bottom." : "Your photos are saved.")
        case .failed(let reason): Cue(title: "Can’t scan", note: reason, isWarning: true)
        case .scanning:
            switch session.warning {
            case .tooFast: Cue(title: "Slow down", note: "Fast movement blurs the photos.", isWarning: true)
            case .tooDark: Cue(title: "Add more light", note: "The camera can’t see enough detail.", isWarning: true)
            case .lostPlace: Cue(title: "Hold still", note: "Point at the object so the phone can find its place.", isWarning: true)
            case nil: Cue(title: session.turn == .left ? "Keep moving left" : "Keep moving right", note: "Yellow needs more. Green is scanned well.")
            }
        }
    }
}
