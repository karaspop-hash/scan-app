import ARKit
import CoreImage
import RealityKit
import SwiftUI
import Vision

struct MaskResult {
    var overlay: CGImage?
    var prepareMs: Double
    var visionMs: Double
    var drawMs: Double
    var coverage: Double
    var note: String
}

enum Segmenter {
    typealias Quality = GenerateIterativeSegmentationRequest.QualityLevel

    static func milliseconds(since start: ContinuousClock.Instant) -> Double {
        let d = ContinuousClock.now - start
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    /// `seed` is upright with a top-left origin. Vision wants a lower-left origin, so y flips here and nowhere else.
    nonisolated static func run(_ image: CVPixelBuffer, seed: CGPoint, quality: Quality) async throws -> MaskResult {
        var mark = ContinuousClock.now
        // Vision gets an already upright picture, so there's no doubt about which way its coordinates run.
        var picture = CIImage(cvPixelBuffer: image).oriented(.right)
        let scale = 1024 / max(picture.extent.width, picture.extent.height)
        picture = picture.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        picture = picture.transformed(by: CGAffineTransform(translationX: -picture.extent.minX, y: -picture.extent.minY))
        guard let buffer = FrameMath.makeBuffer(width: Int(picture.extent.width), height: Int(picture.extent.height),
                                                format: kCVPixelFormatType_32BGRA) else { throw FrameStore.StoreError.noBuffer }
        FrameMath.context.render(picture, to: buffer)
        let prepare = milliseconds(since: mark)

        mark = .now
        let request = GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: seed.x, y: 1 - seed.y))
        request.qualityLevel = quality
        let handler = ImageRequestHandler(buffer, orientation: .up)
        let observation = try await handler.perform(request)
        let vision = milliseconds(since: mark)
        guard let observation else {
            return MaskResult(overlay: nil, prepareMs: prepare, visionMs: vision, drawMs: 0, coverage: 0, note: "no mask")
        }

        mark = .now
        let mask = CIImage(cgImage: try observation.cgImage)
        let area = mask.extent
        let edge = mask.applyingFilter("CIMorphologyGradient", parameters: [kCIInputRadiusKey: max(1, area.width / 250)])
        let fill = mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.3, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.3, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.3, w: 0)
        ])
        let shape = edge.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: fill])
        let overlay = CIImage(color: CIColor(red: 0.5, green: 0.93, blue: 1)).cropped(to: area)
            .applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: area),
                kCIInputMaskImageKey: shape
            ])
        let drawn = FrameMath.context.createCGImage(overlay, from: area)
        let draw = milliseconds(since: mark)

        var pixel = [UInt8](repeating: 0, count: 4)
        let average = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: area)])
        FrameMath.context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                 format: .RGBA8, colorSpace: nil)
        return MaskResult(overlay: drawn, prepareMs: prepare, visionMs: vision, drawMs: draw,
                          coverage: Double(pixel[0]) / 255, note: "\(Int(area.width))x\(Int(area.height))")
    }
}

@MainActor final class OutlineModel: NSObject, ObservableObject {
    @Published private(set) var message = "Starting the camera."
    @Published private(set) var overlay: CGImage?
    @Published private(set) var stage = Stage.waiting

    enum Stage { case waiting, ready, timing, judging, over }

    let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    private let log = TestLog.shared
    private var work: Task<Void, Never>?
    private var summary = ""

    func start() {
        guard stage == .waiting, work == nil else { return }
        log.begin(.outline)
        view.session.delegate = self
        view.session.run(CameraSetup.configuration(), options: [.resetTracking, .removeExistingAnchors])
        work = Task { await prepare() }
    }

    var imageAspect: CGSize {
        view.session.currentFrame.map(FrameMath.uprightSize) ?? CGSize(width: 3, height: 4)
    }

    func tapped(_ point: CGPoint, in size: CGSize) {
        guard stage == .ready || stage == .timing || stage == .judging, let frame = view.session.currentFrame else { return }
        // The camera picture fills the view and is cropped evenly, so undo that to find the tapped spot.
        let image = FrameMath.uprightSize(frame)
        let scale = max(size.width / image.width, size.height / image.height)
        let spot = CGPoint(x: ((point.x - size.width / 2) / scale + image.width / 2) / image.width,
                           y: ((point.y - size.height / 2) / scale + image.height / 2) / image.height)
        let world = FrameMath.worldPoint(frame, at: spot)
        log.write(String(format: "Tapped at %.2f, %.2f. Depth %@.", spot.x, spot.y,
                         FrameMath.depth(frame, at: spot).map { String(format: "%.2f m", $0) } ?? "none"))
        work?.cancel()
        overlay = nil
        stage = .timing
        work = Task { await measure(spot: spot, world: world) }
    }

    func judge(_ good: Bool) {
        finish(good ? .pass : .fail, "\(good ? "Outlined the right object." : "Did not outline the right object.") \(summary)")
    }

    func close() {
        work?.cancel()
        view.session.pause()
        if stage != .over { finish(.stopped, "Closed by hand. \(summary)") }
    }

    private func prepare() async {
        do {
            let request = GenerateIterativeSegmentationRequest(seedPoint: NormalizedPoint(x: 0.5, y: 0.5))
            var waited = 0
            waiting: while !Task.isCancelled {
                switch await request.assetStatus {
                case .ready: break waiting
                case .notReady:
                    log.write("Outline tool not on the phone yet. Downloading.")
                    message = "Downloading Apple's tool that finds objects. Stay on Wi-Fi."
                    let start = ContinuousClock.now
                    try await request.downloadAssets()
                    log.write("Download call finished in \(Int(Segmenter.milliseconds(since: start) / 1000)) s.")
                case .downloading:
                    message = "Downloading Apple's tool that finds objects."
                case .error(let error):
                    throw error
                @unknown default:
                    log.write("Unknown download status.")
                }
                waited += 1
                if waited > 300 {
                    finish(.fail, "The outline tool still wasn't ready after 5 minutes.")
                    return
                }
                try await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            log.write("Outline tool ready.")
            stage = .ready
            message = "Point at an object with other things nearby, then tap it."
        } catch {
            guard !Task.isCancelled else { return }
            log.write("Outline tool failed: \(describe(error))")
            finish(.fail, "The outline tool could not be downloaded. \(error)")
        }
    }

    private func measure(spot: CGPoint, world: SIMD3<Float>?) async {
        let rounds: [(name: String, quality: Segmenter.Quality, count: Int)] =
            [("first", .balanced, 1), ("fast", .fast, 30), ("balanced", .balanced, 30), ("accurate", .accurate, 5)]
        var parts: [String] = []
        for round in rounds {
            var times: [Double] = [], totals: [Double] = [], cover: [Double] = []
            var empty = 0, offScreen = 0, errors = 0
            for step in 1...round.count {
                guard !Task.isCancelled, let frame = view.session.currentFrame else { return }
                message = "Hold the phone on the object. Timing \(round.name): \(step) of \(round.count)."
                let seed = world.flatMap { FrameMath.upright($0, in: frame) } ?? spot
                guard (0...1).contains(seed.x), (0...1).contains(seed.y) else {
                    offScreen += 1
                    try? await Task.sleep(for: .milliseconds(100))
                    continue
                }
                do {
                    let result = try await Segmenter.run(frame.capturedImage, seed: seed, quality: round.quality)
                    guard !Task.isCancelled else { return }
                    overlay = result.overlay
                    if result.overlay == nil { empty += 1 }
                    times.append(result.visionMs)
                    totals.append(result.prepareMs + result.visionMs + result.drawMs)
                    cover.append(result.coverage)
                    if step == 1 {
                        log.write(String(format: "Outline %@: mask %@, prepare %.0f ms, Vision %.0f ms, draw %.0f ms.",
                                         round.name, result.note, result.prepareMs, result.visionMs, result.drawMs))
                    }
                } catch {
                    errors += 1
                    if errors == 1 { log.write("Outline \(round.name) error: \(describe(error))") }
                }
            }
            guard !times.isEmpty else {
                log.write("Outline \(round.name): no results, \(errors) errors, \(offScreen) off screen.")
                continue
            }
            let line = String(format: "%@: Vision median %.0f ms, slowest %.0f ms, whole step %.0f ms", round.name,
                              median(times), times.max() ?? 0, median(totals))
            parts.append(line)
            log.write(line + String(format: ", %d masks, %d empty, %d errors, %d off screen, covers %.0f%% to %.0f%% of the picture. ",
                                    times.count, empty, errors, offScreen, (cover.min() ?? 0) * 100, (cover.max() ?? 0) * 100) + DeviceInfo.health)
        }
        summary = parts.joined(separator: "; ") + "."
        if parts.isEmpty {
            finish(.fail, "No outline was ever produced.")
        } else {
            stage = .judging
            message = "Is the coloured shape on the object you tapped? You can also tap another object to try again."
        }
    }

    private func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    private func finish(_ outcome: Outcome, _ detail: String) {
        guard stage != .over else { return }
        stage = .over
        message = "\(outcome.rawValue). \(detail)"
        log.end(.outline, outcome, detail)
    }
}

extension OutlineModel: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didFailWithError error: any Error) {
        log.write("ARKit failed: \(describe(error))")
        work?.cancel()
        finish(.fail, "ARKit stopped with an error.")
    }

    func sessionWasInterrupted(_ session: ARSession) { log.write("ARKit was interrupted.") }
}

struct OutlineScreen: View {
    @StateObject private var model = OutlineModel()

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { space in
                let image = model.imageAspect
                let scale = max(space.size.width / image.width, space.size.height / image.height)
                ZStack {
                    CameraPreview(view: model.view)
                    if let overlay = model.overlay {
                        Image(decorative: overlay, scale: 1)
                            .resizable()
                            .frame(width: image.width * scale, height: image.height * scale)
                            .allowsHitTesting(false)
                    }
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { model.tapped($0, in: space.size) }
                }
                .frame(width: space.size.width, height: space.size.height)
                .clipped()
            }
            TestPanel(message: model.message) {
                if model.stage == .judging {
                    Button("Yes, right object") { model.judge(true) }
                    Button("No, wrong shape") { model.judge(false) }
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.close() }
    }
}
