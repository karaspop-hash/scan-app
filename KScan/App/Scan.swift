import Foundation
import Observation

/// One scanned object. Everything about it lives in its own folder on this phone.
struct Scan: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let created: Date
    var tint: Tint = .ember
    var photoCount = 0
    /// Sides of the ring with a photo in the first round, out of `Ring.ticks`.
    var sides = 0
    /// The same for the second round, after the object was turned over.
    var bottomSides = 0
    /// Rough size from the laser sensor. Good to about a centimetre.
    var roughSize: ObjectSize?
    /// Size of the finished model. Nil until it has been built.
    var modelSize: ObjectSize?
    /// How to turn the model so its width, height and depth run along x, y and z.
    var modelTurn: SIMD4<Float>?

    var isBuilt: Bool { modelSize != nil }

    var folder: URL { ScanStore.root.appending(path: id.uuidString, directoryHint: .isDirectory) }
    var photos: URL { folder.appending(path: "Photos", directoryHint: .isDirectory) }
    var model: URL { folder.appending(path: "model.usdz") }
    var thumbnail: URL { folder.appending(path: "thumbnail.png") }
    fileprivate var record: URL { folder.appending(path: "scan.json") }
}

@MainActor @Observable final class ScanStore {
    nonisolated static let root = URL.documentsDirectory.appending(path: "Scans", directoryHint: .isDirectory)

    enum Order: String, CaseIterable, Identifiable {
        case newest = "Newest", name = "Name", largest = "Largest"
        var id: String { rawValue }
    }

    private(set) var scans: [Scan] = []

    init() { load() }

    var built: [Scan] { scans.filter(\.isBuilt) }

    func load() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.root, includingPropertiesForKeys: nil)) ?? []
        scans = folders.compactMap { folder -> Scan? in
            let record = folder.appending(path: "scan.json")
            guard FileManager.default.fileExists(atPath: record.path) else {
                // Left behind when the app closed before its first photo. Anything holding files is left alone.
                let photos = folder.appending(path: "Photos").path
                if UUID(uuidString: folder.lastPathComponent) != nil,
                   (try? FileManager.default.contentsOfDirectory(atPath: photos))?.isEmpty == true {
                    try? FileManager.default.removeItem(at: folder)
                } else {
                    AppLog.shared.write("A folder in Scans has no record: \(folder.lastPathComponent)")
                }
                return nil
            }
            guard let data = try? Data(contentsOf: record) else { return nil }
            do {
                return try JSONDecoder().decode(Scan.self, from: data)
            } catch {
                AppLog.shared.write("Could not read a saved scan: \(describe(error))")
                return nil
            }
        }.sorted { $0.created > $1.created }
        AppLog.shared.write("Library: \(scans.count) scans, \(built.count) built.")
    }

    /// A new scan's folder. It joins the library only once it is saved.
    func begin() throws -> Scan {
        let numbers = scans.compactMap { $0.name.hasPrefix("Scan ") ? Int($0.name.dropFirst(5)) : nil }
        let scan = Scan(id: UUID(), name: "Scan \((numbers.max() ?? 0) + 1)", created: .now)
        try FileManager.default.createDirectory(at: scan.photos, withIntermediateDirectories: true)
        return scan
    }

    /// Returns false when the phone couldn't write it, so the caller can tell the user.
    @discardableResult func save(_ scan: Scan) -> Bool {
        do {
            try JSONEncoder().encode(scan).write(to: scan.record, options: .atomic)
        } catch {
            AppLog.shared.write("Saving \(scan.id) failed: \(describe(error))")
            return false
        }
        if let at = scans.firstIndex(where: { $0.id == scan.id }) { scans[at] = scan } else { scans.insert(scan, at: 0) }
        return true
    }

    /// Takes a scan with no photos left out of the library, but keeps its folder for the scan in progress.
    func forget(_ scan: Scan) {
        try? FileManager.default.removeItem(at: scan.record)
        scans.removeAll { $0.id == scan.id }
    }

    func rename(_ scan: Scan, to name: String) {
        let clean = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        guard !clean.isEmpty, var changed = scans.first(where: { $0.id == scan.id }) else { return }
        changed.name = clean
        save(changed)
    }

    func delete(_ scan: Scan) {
        do {
            try FileManager.default.removeItem(at: scan.folder)
            scans.removeAll { $0.id == scan.id }
        } catch {
            AppLog.shared.write("Deleting \(scan.id) failed: \(describe(error))")
        }
    }

    func list(matching query: String, by order: Order) -> [Scan] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let found = words.isEmpty ? scans : scans.filter { $0.name.localizedStandardContains(words) }
        switch order {
        case .newest: return found
        case .name: return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .largest: return found.sorted { volume($0) > volume($1) }
        }
    }

    private func volume(_ scan: Scan) -> Float {
        guard let size = scan.modelSize ?? scan.roughSize else { return 0 }
        return size.width * size.height * size.depth
    }
}
