import RealityKit
import SwiftUI
import UIKit
import simd

enum Finish: String, CaseIterable { case colour = "Colour", clay = "Clay", wire = "Wire", glass = "Glass" }

/// Shows one finished model on black, lit by its two colours.
struct ModelStage: UIViewRepresentable {
    let scan: Scan
    /// How far above the middle of the screen the model sits, as a share of the height.
    var lift: Float = 0
    var controller: StageController?

    func makeCoordinator() -> StageController { controller ?? StageController() }

    func makeUIView(context: Context) -> UIView {
        let stage = context.coordinator
        stage.lift = lift
        return StageHost(stage)
    }

    func updateUIView(_ view: UIView, context: Context) {
        let stage = context.coordinator
        stage.isCalm = context.environment.accessibilityReduceMotion
        stage.light(with: scan.tint)
        stage.show(scan)
    }

    static func dismantleUIView(_ view: UIView, coordinator: StageController) { coordinator.settle() }
}

/// Tells the stage when its size changes, which SwiftUI doesn't.
private final class StageHost: UIView {
    private let stage: StageController

    init(_ stage: StageController) {
        self.stage = stage
        super.init(frame: .zero)
        addSubview(stage.view)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        stage.view.frame = bounds
        // Off this layout pass, because labels in SwiftUI react to it.
        Task { [stage] in stage.layout() }
    }
}

/// Owns the 3D view, turns the model with the finger and knows where its points are on screen.
@MainActor @Observable final class StageController: NSObject, UIGestureRecognizerDelegate {
    /// Changes whenever the view of the model moves, so labels can follow it.
    private(set) var viewpoint = Viewpoint()
    private(set) var isLoaded = false
    private(set) var failed = false
    /// The model's box in metres, with its middle at zero.
    private(set) var extents = SIMD3<Float>.zero

    struct Viewpoint: Equatable {
        var yaw: Float = 0.5
        var pitch: Float = 0.25
        var zoom: Float = 1
        var size = CGSize.zero
    }

    /// Made on first use, because SwiftUI may create and drop this object several times.
    @ObservationIgnored private(set) lazy var view = makeView()
    @ObservationIgnored var lift: Float = 0
    @ObservationIgnored var isCalm = false
    /// Called with a spot on the model's surface, in the model's own metres.
    @ObservationIgnored var onTap: ((SIMD3<Float>) -> Void)?

    @ObservationIgnored private let world = AnchorEntity(world: .zero)
    @ObservationIgnored private let turntable = Entity()
    @ObservationIgnored private let camera = PerspectiveCamera()
    @ObservationIgnored private let key = DirectionalLight()
    @ObservationIgnored private let left = PointLight()
    @ObservationIgnored private let right = PointLight()
    @ObservationIgnored private var shown: URL?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var originals: [(entity: Entity, materials: [any RealityKit.Material])] = []
    @ObservationIgnored private var frames: Entity?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var spin = SIMD2<Float>.zero
    @ObservationIgnored private var mesh = TriangleMesh()
    @ObservationIgnored private var finish = Finish.colour

    private static let fieldOfView: Float = 30

    private func makeView() -> ARView {
        #if targetEnvironment(simulator)
        let view = ARView(frame: .zero)
        #else
        let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        #endif
        view.environment.background = .color(.clear)
        view.backgroundColor = .clear
        view.isOpaque = false
        camera.camera.fieldOfViewInDegrees = Self.fieldOfView
        key.light.intensity = 2500
        for part in [turntable, camera, key, left, right] as [Entity] { world.addChild(part) }
        view.scene.addAnchor(world)
        moveLight(to: CGPoint(x: 0.74, y: 0.24))

        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        drag.delegate = self
        view.addGestureRecognizer(drag)
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        view.isAccessibilityElement = true
        view.accessibilityLabel = "3D model"
        return view
    }

    // MARK: Loading

    func show(_ scan: Scan) {
        let url = scan.model, turn = scan.modelTurn
        guard shown != url else { return }
        shown = url
        loading?.cancel()
        isLoaded = false
        failed = false
        loading = Task {
            do {
                let model = try await Entity(contentsOf: url)
                guard !Task.isCancelled else { return }
                place(model, turn: turn)
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                AppLog.shared.write("Could not open a model: \(describe(error))")
            }
        }
    }

    private func place(_ model: Entity, turn: SIMD4<Float>?) {
        for child in Array(turntable.children) { child.removeFromParent() }
        frames = nil
        turntable.addChild(model)
        (mesh, extents) = squareUp(model, turn: turn)
        originals = []
        collect(model)
        apply(finish)
        viewpoint.zoom = 1
        isLoaded = true
        layout()
    }

    private func collect(_ entity: Entity) {
        if let part = entity.components[ModelComponent.self] {
            originals.append((entity, part.materials))
        }
        for child in entity.children { collect(child) }
    }

    // MARK: Look

    func light(with tint: Tint) {
        left.light.color = tint.mainUI
        right.light.color = tint.secondUI
    }

    /// `spot` is a place on the screen, 0 to 1 from the top left.
    func moveLight(to spot: CGPoint) {
        let from = SIMD3<Float>(Float(spot.x - 0.5) * 4, Float(0.5 - spot.y) * 4, 2)
        key.look(at: .zero, from: from, relativeTo: nil)
    }

    func apply(_ finish: Finish) {
        self.finish = finish
        for (entity, materials) in originals {
            guard var part = entity.components[ModelComponent.self] else { continue }
            part.materials = finish == .colour ? materials : materials.map { _ in Self.material(finish) }
            entity.components.set(part)
        }
    }

    private static func material(_ finish: Finish) -> any RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.metallic = 0.0
        switch finish {
        case .colour, .clay:
            material.baseColor = .init(tint: UIColor(white: 0.78, alpha: 1))
            material.roughness = 0.85
        case .wire:
            material.baseColor = .init(tint: UIColor(white: 0.95, alpha: 1))
            material.roughness = 1.0
            material.triangleFillMode = .lines
        case .glass:
            material.baseColor = .init(tint: UIColor(white: 0.9, alpha: 1))
            material.roughness = 0.05
            material.clearcoat = 1.0
            material.blending = .transparent(opacity: 0.28)
        }
        return material
    }

    /// Thin lines along the width, height and depth.
    func showFrame(_ on: Bool) {
        frames?.removeFromParent()
        frames = nil
        guard on, extents.x > 0 else { return }
        let group = Entity(), half = extents / 2, thin = max(extents.x, extents.y, extents.z) * 0.006
        func line(_ size: SIMD3<Float>, at place: SIMD3<Float>, _ colour: Color) {
            let bar = ModelEntity(mesh: .generateBox(size: size), materials: [UnlitMaterial(color: UIColor(colour))])
            bar.position = place
            group.addChild(bar)
        }
        line(SIMD3(extents.x, thin, thin), at: SIMD3(0, -half.y, half.z + thin * 3), Palette.width)
        line(SIMD3(thin, extents.y, thin), at: SIMD3(-half.x - thin * 3, 0, half.z), Palette.height)
        line(SIMD3(thin, thin, extents.z), at: SIMD3(half.x + thin * 3, -half.y, 0), Palette.depth)
        turntable.addChild(group)
        frames = group
    }

    // MARK: Turning

    func turn(by radians: Float) {
        viewpoint.yaw += radians
        layout()
    }

    @objc private func dragged(_ drag: UIPanGestureRecognizer) {
        let moved = drag.translation(in: view)
        drag.setTranslation(.zero, in: view)
        switch drag.state {
        case .began:
            settle()
        case .changed:
            rotate(SIMD2(Float(moved.x), Float(moved.y)) * 0.008)
        case .ended where !isCalm:
            let speed = drag.velocity(in: view)
            spin = SIMD2(Float(speed.x), Float(speed.y)) * 0.008
            guard simd_length(spin) > 0.2 else { return }
            link = CADisplayLink(target: self, selector: #selector(coast))
            link?.add(to: .main, forMode: .common)
        default:
            break
        }
    }

    /// Keeps turning at the finger's speed, then slows to a stop.
    @objc private func coast(_ link: CADisplayLink) {
        let time = Float(link.targetTimestamp - link.timestamp)
        rotate(spin * time)
        spin *= exp(-3.2 * time)
        if simd_length(spin) < 0.03 { settle() }
    }

    func settle() {
        link?.invalidate()
        link = nil
        spin = .zero
    }

    private func rotate(_ by: SIMD2<Float>) {
        viewpoint.yaw += by.x
        viewpoint.pitch = min(1.45, max(-1.45, viewpoint.pitch + by.y))
        layout()
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        viewpoint.zoom = min(4, max(0.6, viewpoint.zoom * Float(pinch.scale)))
        pinch.scale = 1
        layout()
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let onTap, let hit = surface(at: tap.location(in: view)) else { return }
        onTap(hit)
    }

    func gestureRecognizer(_ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

    // MARK: Between the model and the screen

    private var cameraDistance: Float {
        let radius = max(simd_length(extents) / 2, 0.01), size = viewpoint.size
        // The field of view runs along the tall side, so a narrow screen needs more room.
        let narrow = size.height > 0 ? Float(min(1, size.width / size.height)) : 0.5
        return radius / (tan(Self.fieldOfView / 2 * .pi / 180) * narrow * 0.86) / viewpoint.zoom
    }

    private var turned: simd_quatf {
        simd_quatf(angle: viewpoint.pitch, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: viewpoint.yaw, axis: SIMD3(0, 1, 0))
    }

    /// Lowering the camera lifts the model on screen.
    private var cameraHeight: Float { -lift * 2 * cameraDistance * tan(Self.fieldOfView / 2 * .pi / 180) }

    func layout() {
        if view.bounds.size != .zero, viewpoint.size != view.bounds.size { viewpoint.size = view.bounds.size }
        let away = cameraDistance
        camera.position = SIMD3(0, cameraHeight, away)
        camera.camera.near = max(0.001, away * 0.02)
        camera.camera.far = away * 10
        turntable.orientation = turned
        let radius = max(simd_length(extents) / 2, 0.01)
        for (light, side) in [(left, Float(-1)), (right, Float(1))] {
            light.position = SIMD3(side * radius * 2.4, radius * 0.6, radius * 0.4)
            light.light.attenuationRadius = radius * 8
            // Light falls off with distance squared, so a small object needs far less of it.
            light.light.intensity = 90_000 * radius * radius
        }
    }

    /// Where a spot on the model is on screen.
    func screen(_ point: SIMD3<Float>) -> CGPoint {
        let size = viewpoint.size, scale = Float(size.height) / 2 / tan(Self.fieldOfView / 2 * .pi / 180)
        let world = turned.act(point) - SIMD3(0, cameraHeight, cameraDistance)
        let depth = max(0.001, -world.z)
        return CGPoint(x: size.width / 2 + CGFloat(world.x / depth * scale), y: size.height / 2 - CGFloat(world.y / depth * scale))
    }

    private func surface(at spot: CGPoint) -> SIMD3<Float>? {
        let size = view.bounds.size, scale = Float(size.height) / 2 / tan(Self.fieldOfView / 2 * .pi / 180)
        let direction = simd_normalize(SIMD3(Float(spot.x - size.width / 2) / scale, Float(size.height / 2 - spot.y) / scale, -1))
        let back = turned.inverse
        return mesh.hit(from: back.act(SIMD3(0, cameraHeight, cameraDistance)), along: back.act(direction))
    }
}
