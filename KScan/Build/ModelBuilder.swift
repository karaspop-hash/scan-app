import Observation
import QuickLookThumbnailing
import RealityKit
import UIKit

/// Turns saved photos into a model on this phone. The photos are kept, so a failed build can be tried again.
@MainActor @Observable final class ModelBuilder {
    enum Phase: Equatable { case waiting, building, done, failed(String) }

    private(set) var phase = Phase.waiting
    private(set) var fraction = 0.0
    /// Apple's own estimate. Nil when it doesn't give one.
    private(set) var secondsLeft: Double?
    private(set) var scan: Scan

    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private let log = AppLog.shared

    init(scan: Scan) { self.scan = scan }

    func start(store: ScanStore) {
        guard phase != .building, phase != .done else { return }
        phase = .building
        fraction = 0
        secondsLeft = nil
        let scan = scan
        log.write("BUILD START \(scan.id), \(scan.photoCount) photos. \(Phone.health)")
        work = Task {
            let began = Date.now
            do {
                let output = scan.folder.appending(path: "building.usdz")
                try? FileManager.default.removeItem(at: output)
                try await Self.build(scan, to: output) { fraction, left in
                    await MainActor.run {
                        if let fraction { self.fraction = max(self.fraction, fraction) }
                        if let left { self.secondsLeft = left }
                    }
                }
                try Task.checkCancellation()
                let fit = try await Self.measure(output, scan: scan)
                // The old model, if any, is only replaced once the new one opens.
                if FileManager.default.fileExists(atPath: scan.model.path) {
                    _ = try FileManager.default.replaceItemAt(scan.model, withItemAt: output)
                } else {
                    try FileManager.default.moveItem(at: output, to: scan.model)
                }
                await Self.makeThumbnail(for: scan)
                var finished = store.scans.first { $0.id == scan.id } ?? scan
                finished.modelSize = fit.size
                finished.modelTurn = fit.turn.vector
                guard store.save(finished) else { throw BuildError.notSaved }
                self.scan = finished
                compare(finished)
                log.write("BUILD DONE in \(Int(Date.now.timeIntervalSince(began))) s. \(Phone.health)")
                phase = .done
                Haptics.done()
            } catch {
                if Task.isCancelled {
                    log.write("Build stopped by the user.")
                    phase = .waiting
                    return
                }
                log.write("BUILD FAILED after \(Int(Date.now.timeIntervalSince(began))) s: \(describe(error)). \(Phone.health)")
                let reason = switch error as? BuildError {
                case .notSupported: "This iPhone can’t build models. Your photos are saved."
                case .noPhotos: "There are too few photos to build from. Scan it again."
                default: "Your photos are saved. Try again, or scan with more light."
                }
                phase = .failed(reason)
            }
        }
    }

    func cancel() { work?.cancel() }

    /// The model and the laser sensor measure separately, so a big gap between them means one is wrong.
    private func compare(_ scan: Scan) {
        guard let model = scan.modelSize, let rough = scan.roughSize else { return }
        let gaps = zip(model.sorted, rough.sorted).map { String(format: "%.0f vs %.0f mm", $0 * 1000, $1 * 1000) }
        log.write("Size check, model vs laser: \(gaps.joined(separator: ", ")).")
    }

    enum BuildError: Error { case notSupported, noPhotos, notSaved, empty }

    /// From the model's own points: the box RealityKit gives is only right when the model is square to its axes.
    private static func measure(_ url: URL, scan: Scan) async throws -> ModelFit {
        let model = try await Entity(contentsOf: url)
        let points = TriangleMesh(model, relativeTo: nil).points
        // Gravity is only passed to the build after a single round, so only then is up known.
        let isUpright = scan.bottomSides == 0, rough = scan.roughSize
        let fit = await Task.detached(priority: .userInitiated) {
            isUpright ? ModelFit.upright(points) : ModelFit.anyWayUp(points, like: rough)
        }.value
        guard let fit, fit.size.sorted[2] > 0 else { throw BuildError.empty }
        let plain = model.visualBounds(relativeTo: nil).extents
        AppLog.shared.write("Model has \(points.count) points. Fitted \(fit.size.sorted) m, plain box \(plain) m.")
        return fit
    }

    private static func makeThumbnail(for scan: Scan) async {
        let request = QLThumbnailGenerator.Request(fileAt: scan.model, size: CGSize(width: 248, height: 192), scale: 3, representationTypes: .thumbnail)
        do {
            let picture = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            try picture.uiImage.pngData()?.write(to: scan.thumbnail, options: .atomic)
        } catch {
            AppLog.shared.write("No picture for the list: \(describe(error))")
        }
    }

    private nonisolated static func build(_ scan: Scan, to output: URL,
                                          progress: @escaping @Sendable (Double?, Double?) async -> Void) async throws {
        #if targetEnvironment(simulator)
        throw BuildError.notSupported
        #else
        guard PhotogrammetrySession.isSupported else { throw BuildError.notSupported }
        let log = AppLog.shared, photos = PhotoStore(folder: scan.photos), records = photos.records()
        guard records.count >= 10 else { throw BuildError.noPhotos }
        let rounds = Set(records.map(\.round)).count
        var configuration = PhotogrammetrySession.Configuration()
        configuration.isObjectMaskingEnabled = true
        configuration.sampleOrdering = rounds == 1 ? .sequential : .unordered
        log.write("Building from \(records.count) photos in \(rounds) rounds, with outlines\(rounds == 1 ? " and gravity" : "").")
        // Lazy, so photos load one at a time instead of all at once.
        let session = try PhotogrammetrySession(input: records.lazy.compactMap { photos.sample($0, useGravity: rounds == 1) },
                                                configuration: configuration)
        try await withTaskCancellationHandler {
            try session.process(requests: [.modelFile(url: output, detail: .reduced, geometry: nil)])
            var failure: (any Error)?
            var tenth = 0
            messages: for try await message in session.outputs {
                switch message {
                case .requestProgress(_, let fraction):
                    await progress(fraction, nil)
                    if Int(fraction * 10) > tenth {
                        tenth = Int(fraction * 10)
                        log.write("Build \(tenth * 10)%. \(Phone.health)")
                    }
                case .requestProgressInfo(_, let info): await progress(nil, info.estimatedRemainingTime)
                case .requestError(_, let error): failure = error
                case .invalidSample(let id, let reason): log.write("Photo \(id) rejected: \(reason)")
                case .skippedSample(let id): log.write("Photo \(id) skipped.")
                case .automaticDownsampling: log.write("iOS shrank the photos to save memory.")
                case .stitchingIncomplete: log.write("iOS could not join every photo.")
                case .processingComplete: break messages
                case .processingCancelled: throw CancellationError()
                default: break
                }
            }
            if let failure { throw failure }
        } onCancel: {
            session.cancel()
        }
        #endif
    }
}
