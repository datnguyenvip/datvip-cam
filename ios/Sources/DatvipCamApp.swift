import SwiftUI

@main
@MainActor
struct DatvipCamApp: App {
    @StateObject private var language = LanguageSelection()
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @AppStorage("reviewUseCount") private var uses = 0
    @State private var counted = false
    @State private var invite = false

    private func countUse() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CAMERA_HT_UI_TESTING"] == "1" { return }
        #endif
        guard !counted else { return }
        counted = true
        if uses < 3 {
            uses += 1
            if uses == 3 { invite = true }
        }
    }

    init() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CAMERA_HT_UI_TESTING"] == "1" {
            for key in ["logoOn", "gps", "alt", "hdg"] { UserDefaults.standard.set(false, forKey: key) }
        }
        #endif
    }
    var body: some Scene {
        WindowGroup {
            ContentView().preferredColorScheme(.dark)
                .onAppear { if phase == .active { countUse() } }
                .onChange(of: phase) { next in
                    if next == .background { counted = false }
                    if next == .active { countUse() }
                }
                .alert(AppLanguage.text("Đánh giá hoặc góp ý Camera HT"), isPresented: $invite) {
                    Button(AppLanguage.text("Đánh giá")) {
                        openURL(URL(string: "https://apps.apple.com/app/id6830102754?action=write-review")!)
                    }
                    Button(AppLanguage.text("Góp ý")) {
                        openURL(URL(string: "mailto:chobanchotoi@gmail.com?subject=Camera%20HT")!)
                    }
                    Button(AppLanguage.text("Để sau"), role: .cancel) {}
                }
                .environmentObject(language)
                .environment(\.locale, AppLanguage.locale)
        }
    }
}
