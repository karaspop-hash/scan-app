import SwiftUI
import UIKit

/// The newest models, one at a time, with the full list behind a button.
struct LibraryScreen: View {
    @Binding var opened: Scan?
    let onNewScan: () -> Void

    @Environment(ScanStore.self) private var store
    @AppStorage("unit") private var unit = LengthUnit.regional
    @State private var path: [Place] = []
    @State private var picked: UUID?
    @State private var building: Scan?

    enum Place: Hashable { case list, studio(UUID) }

    private var current: Scan? { store.built.first { $0.id == picked } ?? store.built.first }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Backdrop(tint: current?.tint ?? .ember)
                if let current { hero(current) } else { empty }
            }
            .navigationTitle("Library")
            .toolbar {
                if !store.scans.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("All scans", systemImage: "list.bullet") { path.append(.list) }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("New scan", systemImage: "plus", action: onNewScan)
                            .buttonStyle(.glassProminent)
                            .tint(current?.tint.main ?? Tint.ember.main)
                    }
                }
            }
            .navigationDestination(for: Place.self) { place in
                switch place {
                case .list: AllScansScreen(onOpen: { path.append(.studio($0.id)) }, onBuild: { building = $0 })
                case .studio(let id):
                    if let scan = store.scans.first(where: { $0.id == id }) { StudioScreen(scan: scan) }
                }
            }
        }
        .fullScreenCover(item: $building) { scan in
            BuildScreen(scan: scan) { finished in
                building = nil
                opened = finished
            }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
        .onChange(of: opened, initial: true) { _, scan in
            guard let scan else { return }
            picked = scan.id
            path = [.studio(scan.id)]
            opened = nil
        }
    }

    private var empty: some View {
        BottomPanel {
            if let waiting = store.scans.first {
                Headline(title: "Ready to build", note: "“\(waiting.name)” has \(waiting.photoCount) photos but no model yet.", role: .name)
                MainButton("Build model", tint: waiting.tint) { building = waiting }
            } else {
                Headline(title: "No scans yet", note: "Scan something on a table to get started.", role: .name)
                MainButton("New scan", tint: .ember, action: onNewScan)
            }
        }
    }

    private func hero(_ scan: Scan) -> some View {
        ZStack {
            ModelStage(scan: scan, lift: 0.1)
                .id(scan.id)
                .ignoresSafeArea()
                .transition(.opacity)
            BottomPanel(spacing: Space.medium) {
                Text(scan.name).type(.name).foregroundStyle(Palette.text).lineLimit(2).contentTransition(.opacity)
                if let size = scan.modelSize { Readout(size: size, unit: unit) }
                if store.built.count > 1 { chooser(scan) }
                GlassButton("Open model") { path.append(.studio(scan.id)) }
            }
        }
        .animation(.easeOut(duration: 0.35), value: scan.id)
    }

    /// Up to seven lines, one per model. The rest are in All scans.
    private func chooser(_ scan: Scan) -> some View {
        HStack(spacing: Space.tight) {
            ForEach(store.built.prefix(7)) { item in
                Button { picked = item.id } label: {
                    Capsule()
                        .fill(scan.tint.main.opacity(item.id == scan.id ? 1 : 0.3))
                        .frame(height: 3)
                        .frame(maxWidth: .infinity, minHeight: Space.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show \(item.name)")
                .accessibilityAddTraits(item.id == scan.id ? .isSelected : [])
            }
        }
    }
}
