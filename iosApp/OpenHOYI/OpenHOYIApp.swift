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
                    requestOrientationIfScreenshotMode()
                }
        }
    }

    private func requestOrientationIfScreenshotMode() {
        guard let mode = ProcessInfo.processInfo.environment["OPENHOYI_SCREENSHOT_MODE"] else { return }
        let target: UIInterfaceOrientationMask = (mode == "narrow") ? .portrait : .landscapeRight
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            for scene in UIApplication.shared.connectedScenes {
                if let ws = scene as? UIWindowScene {
                    ws.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
                }
            }
        }
    }
}
