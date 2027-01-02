import SwiftUI
import UIKit

struct SettingsScreen: View {
    @AppStorage("unit") private var unit = LengthUnit.regional
    @AppStorage(Haptics.key) private var vibration = true
    @State private var showingTips = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Picker("Units", selection: $unit) { ForEach(LengthUnit.allCases) { Text($0.label).tag($0) } }
                    Toggle("Vibration", isOn: $vibration).tint(Tint.ember.main)
                    Button("Scanning tips") { showingTips = true }
                    Button(copied ? "Copied" : "Copy problem log") {
                        UIPasteboard.general.string = AppLog.shared.fullText
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copied = false
                        }
                    }
                    Text("K Scan never uploads your scans. If you back up your iPhone, they are part of that backup.")
                        .type(.caption)
                        .foregroundStyle(Palette.secondText)
                        .listRowSeparator(.hidden, edges: .bottom)
                }
                .type(.row)
                .foregroundStyle(Palette.text)
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Palette.line)
                .frame(minHeight: Space.button)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background { Backdrop(tint: .ember) }
            .navigationTitle("Settings")
        }
        .sheet(isPresented: $showingTips) { TipsScreen { showingTips = false } }
    }
}
