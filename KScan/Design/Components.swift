import SwiftUI

/// True black with the scan's two lights low in the corners.
struct Backdrop: View {
    let tint: Tint

    var body: some View {
        GeometryReader { space in
            ZStack {
                Palette.background
                glow(tint.main, at: UnitPoint(x: 0.14, y: 1.04), strength: 0.42, in: space.size)
                glow(tint.second, at: UnitPoint(x: 0.88, y: 1.04), strength: 0.34, in: space.size)
            }
        }
        .ignoresSafeArea()
        .animation(.glide, value: tint)
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, at centre: UnitPoint, strength: Double, in size: CGSize) -> some View {
        RadialGradient(colors: [color.opacity(strength), .clear], center: centre, startRadius: 0, endRadius: size.width * 0.62)
    }
}

/// The one filled button on a screen.
struct MainButton: View {
    let title: String
    let tint: Tint
    let action: () -> Void

    init(_ title: String, tint: Tint, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .type(.button)
                .foregroundStyle(Palette.background)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, minHeight: Space.button)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(tint.main).interactive(), in: Capsule())
        .modifier(DimWhenDisabled())
    }
}

/// A clear glass button for every other action.
struct GlassButton: View {
    let title: String
    let role: ButtonRole?
    let action: () -> Void

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .type(.button)
                .foregroundStyle(role == .destructive ? Palette.delete : Palette.text)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, minHeight: Space.button)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
        .modifier(DimWhenDisabled())
    }
}

private struct DimWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.45) }
}

/// The picture inside a round button. Also used as the label of a `Menu` or `ShareLink`.
struct RoundLabel: View {
    let symbol: String
    var fill: Tint?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(fill == nil ? Palette.text : Palette.background)
            .frame(width: Space.control, height: Space.control)
            .contentShape(Circle())
            .glassEffect(fill.map { Glass.regular.tint($0.main).interactive() } ?? Glass.regular.interactive(), in: Circle())
    }
}

struct RoundButton: View {
    let symbol: String
    let label: String
    var fill: Tint?
    let action: () -> Void

    var body: some View {
        Button(action: action) { RoundLabel(symbol: symbol, fill: fill) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}

/// Width, height and depth, each in its own colour. Stacks when the text is very large.
struct Readout: View {
    let size: ObjectSize
    let unit: LengthUnit
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.small)) : AnyLayout(HStackLayout(spacing: 0))
        VStack(alignment: .leading, spacing: Space.small) {
            Rectangle().fill(Palette.text.opacity(0.34)).frame(height: 1)
            layout {
                value("Width", size.width, Palette.width)
                value("Height", size.height, Palette.height)
                value("Depth", size.depth, Palette.depth)
            }
        }
    }

    private func value(_ name: String, _ metres: Float, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).type(.label).foregroundStyle(color)
            Text(unit.text(metres)).type(.heading).foregroundStyle(Palette.text).contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A few options with a highlight that slides to the one you pick.
struct Choice<Option: Hashable>: View {
    let label: String
    let options: [(value: Option, name: String)]
    let tint: Tint
    @Binding var selection: Option
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button {
                    withAnimation(calm ? .easeOut(duration: 0.2) : .glide) { selection = option.value }
                } label: {
                    Text(option.name)
                        .type(.button)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Palette.background : Palette.text)
                        .frame(maxWidth: .infinity, minHeight: Space.control)
                        .background {
                            if on { Capsule().fill(tint.main).matchedGeometryEffect(id: "pick", in: space) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A size pinned to a 3D object.
struct SizeTag: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .type(.label)
            .foregroundStyle(Palette.background)
            .padding(.horizontal, Space.small)
            .padding(.vertical, Space.hair)
            .background(color, in: Capsule())
            .fixedSize()
    }
}

/// A title, a sentence and actions at the bottom of the screen. Scrolls when the text is very large.
struct BottomPanel<Content: View>: View {
    var spacing: CGFloat = Space.small
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            stack
            ScrollView { stack }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.horizontal, Space.margin)
        .padding(.bottom, Space.small)
    }

    private var stack: some View {
        VStack(alignment: .leading, spacing: spacing) { content }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Large title and one supporting sentence.
struct Headline: View {
    let title: String
    let note: String
    var role: TypeRole = .title

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(title).type(role).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            Text(note).type(.body).foregroundStyle(Palette.secondText)
        }
        .contentTransition(.opacity)
        .padding(.bottom, Space.large)
    }
}
