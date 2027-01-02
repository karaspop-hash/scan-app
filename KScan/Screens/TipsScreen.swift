import SwiftUI

struct TipsScreen: View {
    let onDone: () -> Void

    private let tips = [
        ("Use bright, even light", "Daylight or a well-lit room. Avoid hard shadows."),
        ("Leave space to walk", "You need to get all the way around it."),
        ("Choose something with detail", "Plain or shiny things are hard to scan."),
        ("Move slowly", "Keep the whole object in view as you go.")
    ]

    var body: some View {
        ZStack {
            Backdrop(tint: .ember)
            BottomPanel(spacing: 0) {
                Text("For a good scan").type(.title).padding(.bottom, Space.medium).accessibilityAddTraits(.isHeader)
                ForEach(tips, id: \.0) { tip in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tip.0).type(.row)
                        Text(tip.1).type(.caption).foregroundStyle(Palette.secondText)
                    }
                    .padding(.vertical, Space.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
                    .accessibilityElement(children: .combine)
                }
                MainButton("Done", tint: .ember, action: onDone).padding(.top, Space.margin)
            }
        }
        .foregroundStyle(Palette.text)
    }
}
