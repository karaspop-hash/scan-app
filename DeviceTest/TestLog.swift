import Foundation
import MetricKit
import SwiftUI
import UIKit

enum TestID: String, CaseIterable, Identifiable {
    case device = "0"
    case support = "1"
    case guided = "2"
    case capture = "3"
    case buildWithDepth = "4a"
    case buildPhotosOnly = "4b"
    case buildGuided = "4c"
    case outline = "5"
    case room = "6"
    case zip = "7"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .device: "Phone details"
        case .support: "Is scanning supported?"
        case .guided: "Apple's guided capture"
        case .capture: "Our own capture"
        case .buildWithDepth: "Build model: our photos + depth"
        case .buildPhotosOnly: "Build model: our photos only"
        case .buildGuided: "Build model: Apple's photos"
        case .outline: "Tap to outline"
        case .room: "Room scan"
        case .zip: "Send photos to the PC"
        }
    }

    var hint: String {
        switch self {
        case .device, .support: "Instant."
        case .guided: "About 2 minutes. Walk around one object."
        case .capture: "About 2 minutes. Walk around the same object."
        case .buildWithDepth, .buildPhotosOnly: "Several minutes. Needs test 3 first."
        case .buildGuided: "Several minutes. Needs test 2 first."
        case .outline: "About 1 minute. Needs internet the first time."
        case .room: "About 2 minutes. Walk around one room."
        case .zip: "Needs test 3 first."
        }
    }

    var usesCamera: Bool {
        switch self {
        case .guided, .capture, .outline, .room: true
        default: false
        }
    }
}

enum Outcome: String {
    case pass = "PASS"
    case fail = "FAIL"
    case stopped = "STOPPED EARLY"
}

/// Writes every line to disk before returning, so a crash can't lose it.
final class TestLog: ObservableObject, @unchecked Sendable {
    static let shared = TestLog()

    // Only touched on the main thread.
    @Published private(set) var lines: [String] = []
    @Published private(set) var outcomes: [String: String]

    /// Set when the last launch ended while a test was still running.
    let interruptedTest: String?
    let previousLog: URL?

    private let lock = NSLock()
    private let folder: URL
    private let file: URL
    private let marker: URL
    private let handle: FileHandle?
    private var starts: [TestID: Date] = [:]
    private let clock: DateFormatter

    private init() {
        folder = Folders.documents.appending(path: "Logs", directoryHint: .isDirectory)
        Folders.make(folder)
        marker = folder.appending(path: "running-test.txt")
        previousLog = Self.logFiles(in: folder).last
        interruptedTest = try? String(contentsOf: marker, encoding: .utf8)
        try? FileManager.default.removeItem(at: marker)

        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd-HHmmss"
        file = folder.appending(path: "log-\(name.string(from: .now)).txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        handle = try? FileHandle(forWritingTo: file)

        clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss.SSS"
        outcomes = UserDefaults.standard.dictionary(forKey: "outcomes") as? [String: String] ?? [:]

        if let interruptedTest {
            write("PREVIOUS LAUNCH ENDED DURING TEST \(interruptedTest). It crashed, ran out of memory, or was closed by hand.")
        }
    }

    func write(_ text: String) {
        lock.lock()
        let line = "\(clock.string(from: .now)) \(text)"
        try? handle?.write(contentsOf: Data((line + "\n").utf8))
        try? handle?.synchronize()
        lock.unlock()
        DispatchQueue.main.async { self.lines.append(line) }
    }

    func begin(_ test: TestID) {
        lock.lock()
        starts[test] = .now
        lock.unlock()
        try? Data("\(test.rawValue) (\(test.title))".utf8).write(to: marker, options: .atomic)
        write("TEST \(test.rawValue) START: \(test.title). \(DeviceInfo.health)")
    }

    func end(_ test: TestID, _ outcome: Outcome, _ detail: String) {
        lock.lock()
        let start = starts.removeValue(forKey: test)
        lock.unlock()
        // A test reports once. Closing its screen afterwards must not overwrite the result.
        guard let start else { return }
        try? FileManager.default.removeItem(at: marker)
        let seconds = String(format: "%.1f", Date.now.timeIntervalSince(start))
        write("TEST \(test.rawValue) RESULT: \(outcome.rawValue) after \(seconds) s. \(detail)")
        DispatchQueue.main.async {
            self.outcomes[test.rawValue] = outcome.rawValue
            UserDefaults.standard.set(self.outcomes, forKey: "outcomes")
        }
    }

    /// Every recent launch, oldest first, so one paste holds the whole story.
    var fullText: String {
        Self.logFiles(in: folder).suffix(12).compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return "=== \(url.lastPathComponent) ===\n\(text)"
        }.joined(separator: "\n")
    }

    var previousText: String {
        previousLog.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private static func logFiles(in folder: URL) -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix("log-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Domain, code, type and every underlying error on one line.
func describe(_ error: any Error) -> String {
    var parts: [String] = []
    var next: NSError? = error as NSError
    var depth = 0
    while let current = next, depth < 5 {
        parts.append("domain=\(current.domain) code=\(current.code) \"\(current.localizedDescription)\"")
        next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        depth += 1
    }
    return "type=\(type(of: error)) value=\(String(describing: error)) | " + parts.joined(separator: " <- caused by ")
}

/// iOS hands over the reason for an earlier crash at the next launch.
final class CrashReporter: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReporter()

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] {
                let stack = String(decoding: crash.callStackTree.jsonRepresentation(), as: UTF8.self)
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "  ", with: "")
                TestLog.shared.write("""
                IOS CRASH REPORT (earlier crash) type=\(crash.exceptionType?.stringValue ?? "?") \
                code=\(crash.exceptionCode?.stringValue ?? "?") signal=\(crash.signal?.stringValue ?? "?") \
                reason=\(crash.terminationReason ?? "?") detail=\(crash.exceptionReason?.composedMessage ?? "?") \
                stack=\(stack.prefix(1500))
                """)
            }
        }
    }
}

/// Notes memory pressure, heat and backgrounding, which often explain a failed test.
final class SystemWatcher {
    static let shared = SystemWatcher()
    private var tokens: [NSObjectProtocol] = []

    func start() {
        let watch: [(Notification.Name, String)] = [
            (UIApplication.didReceiveMemoryWarningNotification, "iOS MEMORY WARNING"),
            (ProcessInfo.thermalStateDidChangeNotification, "Heat level changed"),
            (UIApplication.didEnterBackgroundNotification, "App went to the background"),
            (UIApplication.willEnterForegroundNotification, "App returned to the foreground")
        ]
        for (name, text) in watch {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                TestLog.shared.write("\(text). \(DeviceInfo.health)")
            })
        }
    }
}
