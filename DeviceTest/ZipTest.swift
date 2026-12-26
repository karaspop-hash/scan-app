import SwiftUI
import UIKit

@MainActor final class ZipModel: ObservableObject {
    @Published private(set) var message = "Making the zip."
    @Published private(set) var file: URL?
    @Published private(set) var shared = false
    @Published var sharing = false
    private let log = TestLog.shared
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        log.begin(.zip)
        let photos = Folders.files(in: Folders.photos).count
        guard photos > 0 else {
            finish(.fail, "No photos yet. Run test 3 first.")
            return
        }
        try? Data(log.fullText.utf8).write(to: Folders.capture.appending(path: "log.txt"))
        Task {
            do {
                let zip = try await Task.detached { try Self.zip(Folders.capture) }.value
                log.write("Zip made: \(photos) photos, \(Folders.megabytes(zip)).")
                file = zip
                message = "Zip ready with \(photos) photos (\(Folders.megabytes(zip))). Press Share, send it to your PC, and open it there."
            } catch {
                log.write("Zip failed: \(describe(error))")
                finish(.fail, "The zip could not be made.")
            }
        }
    }

    func shareEnded(_ activity: String?, _ completed: Bool, _ error: (any Error)?) {
        sharing = false
        log.write("Share sheet closed: completed \(completed), to \(activity ?? "nothing")\(error.map { ", error \(describe($0))" } ?? "").")
        guard completed else { return }
        shared = true
        message = "Now open the zip on your PC, then say whether it worked."
    }

    func judge(_ good: Bool) { finish(good ? .pass : .fail, good ? "The zip opened on the PC." : "The zip did not open on the PC.") }

    func close() { log.end(.zip, .stopped, file == nil ? "Closed before the zip was made." : "Zip made, but not confirmed on the PC.") }

    private func finish(_ outcome: Outcome, _ detail: String) {
        shared = false
        file = nil
        message = "\(outcome.rawValue). \(detail)"
        log.end(.zip, outcome, detail)
    }

    /// Foundation zips a folder when asked for a copy "for uploading".
    private nonisolated static func zip(_ folder: URL) throws -> URL {
        let target = FileManager.default.temporaryDirectory.appending(path: "ScanTestPhotos.zip")
        try? FileManager.default.removeItem(at: target)
        var outer: NSError?
        var inner: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &outer) { temporary in
            do { try FileManager.default.copyItem(at: temporary, to: target) } catch { inner = error }
        }
        if let error = outer ?? inner { throw error }
        return target
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    let ended: (String?, Bool, (any Error)?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { type, completed, _, error in ended(type?.rawValue, completed, error) }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

struct ZipScreen: View {
    @StateObject private var model = ZipModel()

    var body: some View {
        VStack {
            Spacer()
            TestPanel(message: model.message) {
                if model.file != nil { Button("Share") { model.sharing = true } }
                if model.shared {
                    Button("It opened on my PC") { model.judge(true) }
                    Button("It didn't open") { model.judge(false) }
                }
            }
        }
        .sheet(isPresented: $model.sharing) {
            if let file = model.file { ShareSheet(file: file, ended: model.shareEnded) }
        }
        .onAppear { model.start() }
        .onDisappear { if !model.sharing { model.close() } }
    }
}
