import SwiftUI

/// The step before the camera. Room and Large item join it once they work.
struct NewScanScreen: View {
    let onFinish: (Scan?) -> Void

    @State private var isScanning = false
    @State private var showingTips = false

    var body: some View {
        if isScanning {
            ScanFlow(onFinish: onFinish).transition(.opacity)
        } else {
            ZStack {
                Backdrop(tint: .ember)
                BottomPanel {
                    if ScanSession.isSupported {
                        Headline(title: "Scan an object", note: "Anything that fits on a table. You’ll need good light and space to walk all the way around it.")
                        MainButton("Continue", tint: .ember) { withAnimation(.easeOut(duration: 0.35)) { isScanning = true } }
                    } else {
                        Headline(title: "This phone can’t scan", note: "K Scan needs an iPhone Pro with a laser scanner on the back.")
                        MainButton("Close", tint: .ember) { onFinish(nil) }
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                HStack {
                    RoundButton(symbol: "xmark", label: "Close") { onFinish(nil) }
                    Spacer()
                    Text("New scan").type(.button).foregroundStyle(Palette.text)
                    Spacer()
                    RoundButton(symbol: "questionmark", label: "Scanning tips") { showingTips = true }
                }
                .padding(.horizontal, Space.margin)
            }
            .sheet(isPresented: $showingTips) { TipsScreen { showingTips = false } }
        }
    }
}
