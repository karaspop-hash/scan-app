import simd
import SwiftUI

/// One finished model: relight it, change its look, measure it, see it in the room, share it.
struct StudioScreen: View {
    let scan: Scan

    enum Tool: String, CaseIterable {
        case light = "Light", look = "Material", measure = "Measure"
        var symbol: String {
            switch self {
            case .light: "sun.max"
            case .look: "circle.righthalf.filled"
            case .measure: "ruler"
            }
        }
    }

    @Environment(ScanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("unit") private var unit = LengthUnit.regional
    @State private var stage = StageController()
    @State private var tool = Tool.light
    @State private var finish = Finish.colour
    @State private var twoPoints = false
    @State private var points: [SIMD3<Float>] = []
    @State private var lamp = CGPoint(x: 0.74, y: 0.24)
    @State private var showingRoom = false

    private var current: Scan { store.scans.first { $0.id == scan.id } ?? scan }

    var body: some View {
        ZStack {
            Backdrop(tint: scan.tint)
            ZStack {
                ModelStage(scan: scan, lift: 0.05, controller: stage)
                if tool == .light, stage.isLoaded { lampHandle }
                if tool == .measure, stage.isLoaded { tags }
            }
            .ignoresSafeArea()
            if stage.failed {
                Text("This model couldn’t be opened.").type(.body).foregroundStyle(Palette.secondText)
            } else if !stage.isLoaded {
                ProgressView()
            }
            VStack(spacing: Space.medium) {
                Spacer()
                options
                toolPicker
            }
            .padding(.horizontal, Space.margin)
            .padding(.bottom, Space.small)
        }
        .safeAreaInset(edge: .top) { header }
        .toolbarVisibility(.hidden, for: .navigationBar, .tabBar)
        .onChange(of: finish) { _, new in stage.apply(new) }
        .onChange(of: tool) { updateMeasuring() }
        .onChange(of: twoPoints) { updateMeasuring() }
        .onChange(of: stage.isLoaded) { updateMeasuring() }
        .fullScreenCover(isPresented: $showingRoom) { RoomScreen(scan: current) }
    }

    private var header: some View {
        HStack(spacing: Space.medium) {
            RoundButton(symbol: "chevron.left", label: "Back") { dismiss() }
            Text(current.name).type(.button).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if RoomScreen.isSupported {
                RoundButton(symbol: "arkit", label: "View in your room") { showingRoom = true }
            }
            ShareLink(item: scan.model, preview: SharePreview(current.name)) { RoundLabel(symbol: "square.and.arrow.up") }
                .buttonStyle(.plain)
                .accessibilityLabel("Share model")
        }
        .foregroundStyle(Palette.text)
        .padding(.horizontal, Space.margin)
    }

    @ViewBuilder private var options: some View {
        switch tool {
        case .light:
            note("Drag the light to relight your model.")
        case .look:
            Choice(label: "Material", options: Finish.allCases.map { ($0, $0.rawValue) }, tint: scan.tint, selection: $finish)
        case .measure:
            note(measureNote)
            Choice(label: "What to measure", options: [(false, "Whole object"), (true, "Two points")], tint: scan.tint, selection: $twoPoints)
        }
    }

    private var measureNote: String {
        guard twoPoints else { return "Measured from the finished model." }
        return switch points.count {
        case 0: "Tap two points on the model."
        case 1: "Now tap the second point."
        default: "Tap the model to measure again."
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).type(.note).foregroundStyle(Palette.secondText).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toolPicker: some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases, id: \.self) { item in
                Button { tool = item } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(tool == item ? Palette.background : Palette.overCamera)
                            .frame(width: 32, height: 32)
                            .background(tool == item ? scan.tint.main : .clear, in: RoundedRectangle(cornerRadius: 16))
                        Text(item.rawValue).type(.label).foregroundStyle(tool == item ? Palette.text : Palette.overCamera)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tool == item ? .isSelected : [])
            }
        }
        .padding(Space.hair)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 33))
        .animation(.easeOut(duration: 0.2), value: tool)
    }

    private var lampHandle: some View {
        GeometryReader { space in
            Image(systemName: "sun.max.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(scan.tint.main)
                .frame(width: 56, height: 56)
                .glassEffect(.regular.interactive(), in: Circle())
                .position(x: lamp.x * space.size.width, y: lamp.y * space.size.height)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("stage")).onChanged { drag in
                    moveLamp(CGPoint(x: drag.location.x / space.size.width, y: drag.location.y / space.size.height))
                })
                .accessibilityLabel("Studio light")
                .accessibilityHint("Swipe up or down to move it across.")
                .accessibilityAdjustableAction { way in
                    moveLamp(CGPoint(x: lamp.x + (way == .increment ? 0.1 : -0.1), y: lamp.y))
                }
        }
        .coordinateSpace(.named("stage"))
    }

    private func moveLamp(_ spot: CGPoint) {
        lamp = CGPoint(x: min(0.9, max(0.1, spot.x)), y: min(0.74, max(0.17, spot.y)))
        stage.moveLight(to: lamp)
    }

    /// Reads `viewpoint` so the labels move with the model.
    private var tags: some View {
        let _ = stage.viewpoint
        let half = stage.extents / 2
        return ZStack {
            if twoPoints {
                if points.count == 2 {
                    Path { path in
                        path.move(to: stage.screen(points[0]))
                        path.addLine(to: stage.screen(points[1]))
                    }
                    .stroke(Palette.text, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    let a = stage.screen(points[0]), b = stage.screen(points[1])
                    SizeTag(text: unit.text(simd_distance(points[0], points[1])), color: Palette.text)
                        .position(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 24)
                }
                ForEach(points.indices, id: \.self) { index in
                    Circle().fill(scan.tint.main).stroke(Palette.background, lineWidth: 2).frame(width: 14, height: 14)
                        .position(stage.screen(points[index]))
                }
            } else {
                SizeTag(text: unit.text(stage.extents.x), color: Palette.width).position(stage.screen(SIMD3(0, -half.y * 1.12, half.z)))
                SizeTag(text: unit.text(stage.extents.y), color: Palette.height).position(stage.screen(SIMD3(-half.x * 1.12, 0, half.z)))
                SizeTag(text: unit.text(stage.extents.z), color: Palette.depth).position(stage.screen(SIMD3(half.x * 1.12, -half.y * 1.12, 0)))
            }
        }
        .allowsHitTesting(false)
    }

    private func updateMeasuring() {
        let measuring = tool == .measure && stage.isLoaded
        stage.showFrame(measuring && !twoPoints)
        points = []
        stage.onTap = nil
        guard measuring, twoPoints else { return }
        stage.onTap = { spot in points = points.count == 1 ? points + [spot] : [spot] }
    }
}
