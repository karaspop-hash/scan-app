import ARKit
import RealityKit
import SwiftUI

/// Puts the model on a real table or floor at its true size. It can be moved and turned, never resized.
struct RoomScreen: View {
    let scan: Scan

    static var isSupported: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        ARWorldTrackingConfiguration.isSupported
        #endif
    }

    @Environment(\.dismiss) private var dismiss
    @State private var room = RoomModel()

    var body: some View {
        ZStack {
            CameraView(view: room.view).ignoresSafeArea()
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            BottomPanel(spacing: Space.medium) {
                Text(room.message).type(.body).foregroundStyle(Palette.text)
                HStack(spacing: Space.small) {
                    GlassButton("Rotate left") { room.turn(-1) }
                    GlassButton("Rotate right") { room.turn(1) }
                }
                .disabled(!room.isPlaced)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack {
                RoundButton(symbol: "chevron.left", label: "Back to model") { dismiss() }
                Spacer()
                RoundButton(symbol: "arrow.counterclockwise", label: "Reset position") { room.reset() }
            }
            .padding(.horizontal, Space.margin)
        }
        .task { await room.start(scan) }
        .onDisappear { room.stop() }
    }
}

@MainActor @Observable final class RoomModel {
    private(set) var message = "Point at a table or the floor."
    private(set) var isPlaced = false

    /// Made on first use, because SwiftUI may create and drop this object several times.
    @ObservationIgnored private(set) lazy var view: ARView = {
        #if targetEnvironment(simulator)
        ARView(frame: .zero)
        #else
        ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        #endif
    }()
    @ObservationIgnored private var model: ModelEntity?
    @ObservationIgnored private var anchor: AnchorEntity?
    @ObservationIgnored private var search: Task<Void, Never>?

    func start(_ scan: Scan) async {
        #if !targetEnvironment(simulator)
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.environmentTexturing = .automatic
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            configuration.frameSemantics.insert(.personSegmentationWithDepth)
        }
        view.session.run(configuration)
        do {
            // A plain parent, standing on its base, so the gestures move the whole model.
            let inner = try await Entity(contentsOf: scan.model)
            guard !Task.isCancelled else { return }
            let holder = ModelEntity()
            holder.addChild(inner)
            let extents = squareUp(inner, turn: scan.modelTurn).extents
            inner.position.y += extents.y / 2
            holder.collision = CollisionComponent(shapes: [.generateBox(size: extents).offsetBy(translation: SIMD3(0, extents.y / 2, 0))])
            view.installGestures([.translation, .rotation], for: holder)
            model = holder
            reset()
        } catch {
            AppLog.shared.write("Room view could not open the model: \(describe(error))")
            message = "This model couldn’t be opened."
        }
        #endif
    }

    func reset() {
        #if !targetEnvironment(simulator)
        guard let model else { return }
        anchor?.removeFromParent()
        isPlaced = false
        message = "Point at a table or the floor."
        search?.cancel()
        search = Task {
            while !Task.isCancelled {
                let middle = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                if let hit = view.raycast(from: middle, allowing: .estimatedPlane, alignment: .horizontal).first {
                    let place = hit.worldTransform.columns.3, new = AnchorEntity(world: SIMD3(place.x, place.y, place.z))
                    model.transform = .identity
                    new.addChild(model)
                    view.scene.addAnchor(new)
                    anchor = new
                    isPlaced = true
                    message = "Drag to move. Use two fingers to rotate."
                    Haptics.lock()
                    return
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        #endif
    }

    func turn(_ way: Float) {
        guard let model else { return }
        var turned = model.transform
        turned.rotation = simd_quatf(angle: way * .pi / 8, axis: SIMD3(0, 1, 0)) * turned.rotation
        model.move(to: turned, relativeTo: model.parent, duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.4, timingFunction: .easeOut)
    }

    func stop() {
        search?.cancel()
        #if !targetEnvironment(simulator)
        view.session.pause()
        #endif
    }
}
