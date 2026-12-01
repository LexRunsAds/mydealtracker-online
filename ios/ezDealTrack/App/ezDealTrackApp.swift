import SwiftUI

@main
struct EZDealTrackApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            AppShell()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(EZTheme.accent)
        }
    }
}
