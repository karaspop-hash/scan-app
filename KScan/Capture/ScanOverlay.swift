import SwiftUI
import simd

/// Everything drawn on top of the camera: the outline, the dots, the ring and the sizes.
/// Redrawn with every camera frame, so it stays apart from the words and buttons.
struct ScanOverlay: View {
    let session: ScanSession
    let unit: LengthUnit
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    private var isLocked: Bool { session.phase != .tracing && session.phase != .choosing && session.outline != nil }

    var body: some View {
        GeometryReader { space in
            if let pose = session.pose {
                let fit = PictureFit(picture: pose.uprightSize, view: space.size)
                ZStack {
                    if session.phase == .scanning || session.phase == .paused || session.phase == .roundDone {
                        Canvas { context, _ in
                            drawRing(in: &context, pose: pose, fit: fit)
                            drawDots(in: &context, pose: pose, fit: fit)
                        }
                    }
                    if let shape = outlineShape(pose: pose, fit: fit) {
                        if session.phase == .scanning {
                            // Everything except the object dims.
                            Palette.background.opacity(0.5)
                                .mask { ZStack { Rectangle(); shape.fill(.black).blendMode(.destinationOut) }.compositingGroup() }
                        }
                        let line = shape.trim(from: 0, to: drawn)
                        line.stroke(outlineColour.opacity(0.55), style: stroke(8)).blur(radius: 6)
                        line.stroke(outlineColour, style: stroke(2.5))
                    }
                    sizes(pose: pose, fit: fit)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: isLocked, initial: true) { _, locked in
            // The outline draws itself round the object when it locks on.
            guard locked, !calm else { drawn = locked ? 1 : 0; return }
            withAnimation(.easeInOut(duration: 0.9)) { drawn = 1 }
        }
    }

    private var outlineColour: Color { session.warning == .tooFast ? Palette.warning : Tint.scanning.main }

    private func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: session.warning == .tooFast ? [10, 8] : [])
    }

    /// Slides and scales the last outline to where the object is now.
    private func outlineShape(pose: CameraPose, fit: PictureFit) -> Path? {
        guard let outline = session.outline, let now = pose.upright(outline.centre) else { return nil }
        let grow = CGFloat(min(1.3, max(0.77, outline.distance / max(0.01, simd_distance(pose.position, outline.centre)))))
        var path = Path()
        for line in outline.lines {
            path.addLines(line.map { point in
                fit.toView(CGPoint(x: now.x + (point.x - outline.anchor.x) * grow, y: now.y + (point.y - outline.anchor.y) * grow))
            })
            path.closeSubpath()
        }
        return path
    }

    private func drawDots(in context: inout GraphicsContext, pose: CameraPose, fit: PictureFit) {
        var good = Path(), weak = Path()
        let step = max(1, session.dots.count / 5000)
        for index in stride(from: 0, to: session.dots.count, by: step) {
            let dot = session.dots[index]
            // Dots on the far side stay hidden behind the object.
            guard simd_dot(dot.facing, simd_normalize(pose.position - dot.position)) > 0.35, let spot = pose.upright(dot.position) else { continue }
            let at = fit.toView(spot)
            let square = CGRect(x: at.x - 1.1, y: at.y - 1.1, width: 2.2, height: 2.2)
            if dot.isGood { good.addEllipse(in: square) } else { weak.addEllipse(in: square) }
        }
        context.fill(weak, with: .color(Palette.warning))
        context.fill(good, with: .color(Palette.height))
    }

    /// Ticks lie flat on the table. Lit ones have a saved photo from that side.
    private func drawRing(in context: inout GraphicsContext, pose: CameraPose, fit: PictureFit) {
        guard let box = session.box else { return }
        let inner = box.size.longest * 0.75 + 0.02, floor = SIMD3(box.centre.x, box.base, box.centre.z)
        for tick in 0..<Ring.ticks {
            let way = Ring.direction(of: tick), here = tick == session.tick, done = session.ring.taken.contains(tick)
            let long: Float = here ? 0.35 : 0.2
            guard let a = pose.upright(floor + way * inner), let b = pose.upright(floor + way * inner * (1 + long)) else { continue }
            var line = Path()
            line.move(to: fit.toView(a))
            line.addLine(to: fit.toView(b))
            let colour = here ? Palette.text : done ? Tint.scanning.main : Palette.text.opacity(0.35)
            context.stroke(line, with: .color(colour), style: StrokeStyle(lineWidth: here ? 4 : 3, lineCap: .round))
        }
    }

    /// Always "About": the laser sensor is only good to about a centimetre.
    @ViewBuilder private func sizes(pose: CameraPose, fit: PictureFit) -> some View {
        if session.round == 1, session.ring.canMeasure, let box = session.box {
            let half = SIMD3(box.size.width, box.size.height, box.size.depth) / 2
            let towards = pose.position - box.centre
            let wide = box.widthAxis * (simd_dot(box.widthAxis, towards) < 0 ? -1 : 1)
            let deep = box.depthAxis * (simd_dot(box.depthAxis, towards) < 0 ? -1 : 1)
            let down = SIMD3<Float>(0, -half.y, 0)
            tag(box.size.width, Palette.width, at: box.centre + deep * half.z + down, pose, fit, shift: 16)
            tag(box.size.depth, Palette.depth, at: box.centre + wide * half.x + down, pose, fit, shift: 44)
            tag(box.size.height, Palette.height, at: box.centre - down, pose, fit, shift: -22)
        }
    }

    @ViewBuilder private func tag(_ metres: Float, _ colour: Color, at point: SIMD3<Float>, _ pose: CameraPose, _ fit: PictureFit, shift: CGFloat) -> some View {
        if let spot = pose.upright(point) {
            let at = fit.toView(spot)
            SizeTag(text: unit.rough(metres), color: colour)
                .position(x: min(fit.view.width - 60, max(60, at.x)), y: at.y + shift)
        }
    }
}
