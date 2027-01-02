import SwiftUI

@main
struct KScanApp: App {
    @State private var store = ScanStore()

    init() {
        Watcher.shared.start()
        AppLog.shared.write("App launched. \(Phone.summary)")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @AppStorage("welcomed") private var welcomed = false
    @State private var scanning = false
    /// Set when a new model is ready, so the library opens it.
    @State private var opened: Scan?

    var body: some View {
        ZStack {
            if welcomed {
                TabView {
                    Tab("Library", systemImage: "cube.fill") { LibraryScreen(opened: $opened) { scanning = true } }
                    Tab("Settings", systemImage: "slider.horizontal.3") { SettingsScreen() }
                }
                .tint(Tint.ember.main)
                .transition(.opacity)
            } else {
                WelcomeScreen {
                    withAnimation(.easeOut(duration: 0.4)) { welcomed = true }
                    scanning = true
                }
                .transition(.opacity)
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            NewScanScreen { finished in
                scanning = false
                opened = finished
            }
        }
        #if DEBUG
        .overlay { PreviewDoor() }
        #endif
    }
}

#if DEBUG
/// Lets the cloud build open one screen for a picture: launch with `-screen settings`. Not in the installed app.
private struct PreviewDoor: View {
    private let name = UserDefaults.standard.string(forKey: "screen")

    var body: some View {
        switch name {
        case "welcome": WelcomeScreen {}
        case "library": LibraryScreen(opened: .constant(nil)) {}.background(Palette.background)
        case "newscan": NewScanScreen { _ in }
        case "tips": TipsScreen {}
        case "settings": SettingsScreen()
        default: EmptyView()
        }
    }
}
#endif
