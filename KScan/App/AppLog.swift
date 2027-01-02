import Foundation
import MetricKit
import UIKit
import os

/// A plain text log the user can copy. Every line reaches the disk before `write` returns, so a crash can't lose it.
/// It never leaves the phone unless the user copies it.
final class AppLog: @unchecked Sendable {
    static let shared = AppLog()

    private let lock = NSLock()
    private let folder = URL.documentsDirectory.appending(path: "Logs", directoryHint: .isDirectory)
    private let handle: FileHandle?
    private let clock: DateFormatter

    private init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for old in Self.files(in: folder).dropLast(9) { try? FileManager.default.removeItem(at: old) }
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd-HHmmss"
        let file = folder.appending(path: "log-\(name.string(from: .now)).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        handle = try? FileHandle(forWritingTo: file)
        clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss.SSS"
    }

    func write(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        try? handle?.write(contentsOf: Data("\(clock.string(from: .now)) \(text)\n".utf8))
        try? handle?.synchronize()
    }

    /// Recent launches, oldest first.
    var fullText: String {
        Self.files(in: folder).compactMap { url in
            (try? String(contentsOf: url, encoding: .utf8)).map { "=== \(url.lastPathComponent) ===\n\($0)" }
        }.joined(separator: "\n")
    }

    private static func files(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("log-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Domain, code, type and every underlying error on one line.
func describe(_ error: any Error) -> String {
    var parts: [String] = []
    var next: NSError? = error as NSError
    while let current = next, parts.count < 5 {
        parts.append("domain=\(current.domain) code=\(current.code) \"\(current.localizedDescription)\"")
        next = current.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return "type=\(type(of: error)) value=\(String(describing: error)) | " + parts.joined(separator: " <- caused by ")
}

enum Phone {
    static var identifier: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

    static var freeBytes: Int64 {
        (try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
    }

    static var health: String {
        let heat = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        return "Heat \(heat), memory left \(os_proc_available_memory() / 1_000_000) MB."
    }

    static var summary: String {
        "K Scan build \(build), \(identifier), iOS \(ProcessInfo.processInfo.operatingSystemVersionString), free storage \(freeBytes / 1_000_000_000) GB. \(health)"
    }
}

/// Notes earlier crashes, memory pressure, heat and backgrounding, which often explain a failure.
final class Watcher: NSObject, MXMetricManagerSubscriber {
    static let shared = Watcher()
    private var tokens: [any NSObjectProtocol] = []

    func start() {
        NSSetUncaughtExceptionHandler { exception in
            AppLog.shared.write("CRASH exception \(exception.name.rawValue): \(exception.reason ?? "no reason")")
        }
        MXMetricManager.shared.add(self)
        let watch: [(Notification.Name, String)] = [
            (UIApplication.didReceiveMemoryWarningNotification, "iOS MEMORY WARNING"),
            (ProcessInfo.thermalStateDidChangeNotification, "Heat level changed"),
            (UIApplication.didEnterBackgroundNotification, "App went to the background"),
            (UIApplication.willEnterForegroundNotification, "App returned to the foreground")
        ]
        for (name, text) in watch {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                AppLog.shared.write("\(text). \(Phone.health)")
            })
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for crash in payloads.flatMap({ $0.crashDiagnostics ?? [] }) {
            let stack = String(decoding: crash.callStackTree.jsonRepresentation(), as: UTF8.self)
                .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "  ", with: "")
            AppLog.shared.write("EARLIER CRASH type=\(crash.exceptionType?.stringValue ?? "?") signal=\(crash.signal?.stringValue ?? "?") reason=\(crash.terminationReason ?? "?") stack=\(stack.prefix(1500))")
        }
    }
}
