import SwiftUI
import UIKit

struct AllScansScreen: View {
    let onOpen: (Scan) -> Void
    let onBuild: (Scan) -> Void

    @Environment(ScanStore.self) private var store
    @AppStorage("unit") private var unit = LengthUnit.regional
    @AppStorage("order") private var order = ScanStore.Order.newest
    @State private var query = ""
    @State private var renaming: Scan?
    @State private var draft = ""
    @State private var deleting: Scan?

    private var found: [Scan] { store.list(matching: query, by: order) }

    var body: some View {
        List {
            ForEach(found) { scan in
                row(scan)
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(Palette.line)
                    .swipeActions {
                        // Not a destructive role: that would remove the row before the user confirms.
                        Button("Delete") { deleting = scan }.tint(Palette.delete)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { Backdrop(tint: found.first?.tint ?? .ember) }
        .animation(.glide, value: found.map(\.id))
        .overlay {
            if found.isEmpty, !query.isEmpty {
                Text("No scans match “\(query)”.").type(.body).foregroundStyle(Palette.secondText).padding(Space.margin)
            }
        }
        .navigationTitle("All scans")
        .searchable(text: $query, prompt: "Search")
        .toolbar {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort by", selection: $order) { ForEach(ScanStore.Order.allCases) { Text($0.rawValue).tag($0) } }
            }
        }
        .alert("Rename scan", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { scan in
            TextField("Name", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Save") { store.rename(scan, to: draft) }
        }
        .confirmationDialog("Delete scan?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                            titleVisibility: .visible, presenting: deleting) { scan in
            Button("Delete", role: .destructive) { store.delete(scan) }
            Button("Cancel", role: .cancel) {}
        } message: { scan in
            Text("“\(scan.name)” will be removed from this iPhone. You can’t undo this.")
        }
    }

    private func row(_ scan: Scan) -> some View {
        HStack(spacing: Space.medium) {
            Button { if scan.isBuilt { onOpen(scan) } else { onBuild(scan) } } label: {
                HStack(spacing: Space.medium) {
                    ScanPicture(scan: scan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scan.name).type(.row).foregroundStyle(Palette.text).lineLimit(2)
                        Text(scan.modelSize.map { unit.text($0) } ?? "Not built yet. Tap to build.")
                            .type(.caption).foregroundStyle(Palette.secondText)
                        Text(scan.created, format: .dateTime.day().month().year()).type(.caption).foregroundStyle(Palette.secondText)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("Rename", systemImage: "pencil") {
                    draft = scan.name
                    renaming = scan
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = scan }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Palette.text)
                    .frame(width: Space.control, height: Space.control)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(scan.name)")
        }
        .padding(.vertical, Space.tight)
    }
}

/// The model's picture on its own two lights.
private struct ScanPicture: View {
    let scan: Scan
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            Palette.background
            RadialGradient(colors: [scan.tint.main.opacity(0.46), .clear], center: .bottomLeading, startRadius: 0, endRadius: 80)
            RadialGradient(colors: [scan.tint.second.opacity(0.34), .clear], center: .topTrailing, startRadius: 0, endRadius: 80)
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit()
            } else {
                Image(systemName: "cube").font(.system(size: 28, weight: .light)).foregroundStyle(Palette.secondText)
            }
        }
        .frame(width: 124, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: Space.large))
        .accessibilityHidden(true)
        .task(id: scan.modelSize) {
            let file = scan.thumbnail
            picture = await Task.detached { UIImage(contentsOfFile: file.path) }.value
        }
    }
}
