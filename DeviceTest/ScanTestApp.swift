import SwiftUI

@main
struct ScanTestApp: App {
    init() {
        // Creating the log first means every later line, including a crash report, has somewhere to go.
        let log = TestLog.shared
        NSSetUncaughtExceptionHandler { exception in
            TestLog.shared.write("CRASH exception \(exception.name.rawValue): \(exception.reason ?? "no reason")")
        }
        CrashReporter.shared.start()
        SystemWatcher.shared.start()
        log.write("App launched. \(DeviceInfo.summary)")
    }

    var body: some Scene {
        WindowGroup { HomeView() }
    }
}
