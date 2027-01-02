import SwiftUI

struct WelcomeScreen: View {
    let onStart: () -> Void

    var body: some View {
        ZStack {
            Backdrop(tint: .ember)
            BottomPanel {
                Text("Hold\nanything,\nforever.").type(.hero).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Text("Walk around it. Keep it in 3D, at its true size.")
                    .type(.body)
                    .foregroundStyle(Palette.secondText)
                    .padding(.bottom, Space.margin)
                MainButton("Start scanning", tint: .ember, action: onStart)
            }
        }
        .safeAreaInset(edge: .top) {
            HStack(spacing: Space.medium) {
                Image("Mark").resizable().frame(width: Space.control, height: Space.control)
                    .clipShape(RoundedRectangle(cornerRadius: Space.small))
                    .accessibilityHidden(true)
                Text("K Scan").type(.heading).foregroundStyle(Palette.text)
                Spacer()
            }
            .padding(.horizontal, Space.margin)
        }
    }
}
