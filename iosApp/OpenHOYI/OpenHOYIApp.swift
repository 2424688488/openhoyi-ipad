import SwiftUI
import UIKit

@main
struct OpenHOYIApp: App {
    @StateObject private var store = OpenHoyiStore()

    var body: some Scene {
        WindowGroup {
            MainSplitView()
                .environmentObject(store)
                .preferredColorScheme(store.appearance.preferredColorScheme)
                .tint(store.appearance.palette.accentColor)
                .onAppear {
                    requestLandscapeIfScreenshotMode()
                }
        }
    }

    private func requestLandscapeIfScreenshotMode() {
        guard ProcessInfo.processInfo.environment["OPENHOYI_SCREENSHOT_MODE"] != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            for scene in UIApplication.shared.connectedScenes {
                if let ws = scene as? UIWindowScene {
                    ws.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in }
                }
            }
        }
    }
}
