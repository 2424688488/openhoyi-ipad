import SwiftUI

@main
struct OpenHOYIApp: App {
    @StateObject private var store = OpenHoyiStore()

    var body: some Scene {
        WindowGroup {
            MainSplitView()
                .environmentObject(store)
                .preferredColorScheme(store.appearance.preferredColorScheme)
                .tint(store.appearance.palette.accentColor)
        }
    }
}
