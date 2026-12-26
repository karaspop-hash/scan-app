import Foundation
import UIKit
import os

enum Folders {
    static let documents = URL.documentsDirectory
    static let guidedImages = documents.appending(path: "GuidedCapture/Images", directoryHint: .isDirectory)
    static let guidedCheckpoints = documents.appending(path: "GuidedCapture/Checkpoints", directoryHint: .isDirectory)
    static let capture = documents.appending(path: "OurCapture", directoryHint: .isDirectory)
    static let photos = capture.appending(path: "Photos", directoryHint: .isDirectory)
    static let data = capture.appending(path: "Data", directoryHint: .isDirectory)
    static let models = documents.appending(path: "Models", directoryHint: .isDirectory)

    static func make(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Object capture refuses a folder that already holds files.
    static func makeEmpty(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        make(url)
    }

    static func files(in url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func megabytes(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }
}

enum DeviceInfo {
    static var identifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    static var osVersion: String { ProcessInfo.processInfo.operatingSystemVersionString }

    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
    }

    static var freeStorage: String {
        let values = try? Folders.documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return "unknown" }
        return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
    }

    static var heat: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }

    static var health: String {
        let free = Double(os_proc_available_memory()) / 1_000_000
        return "Heat \(heat), app memory left \(Int(free)) MB."
    }

    static var summary: String {
        "Test app build \(buildNumber), device \(identifier), iOS \(osVersion), free storage \(freeStorage). \(health)"
    }
}
