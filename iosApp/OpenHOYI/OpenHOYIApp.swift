import SwiftUI
import UIKit

@main
struct OpenHOYIApp: App {
    @StateObject private var store = OpenHoyiStore()
    private let screenshotMode = ProcessInfo.processInfo.environment["OPENHOYI_SCREENSHOT_MODE"]

    var body: some Scene {
        WindowGroup {
            Group {
                if screenshotMode == "narrow" {
                    // Simulates a Slide Over / narrow multitasking window for layout review.
                    MainSplitView().frame(width: 520).frame(maxWidth: .infinity)
                } else {
                    MainSplitView()
                }
            }
            .environmentObject(store)
            .environment(\.locale, Locale(identifier: store.appearance.language == .en ? "en" : "zh-Hans"))
            .preferredColorScheme(store.appearance.preferredColorScheme)
            .tint(store.appearance.palette.accentColor)
            .onAppear { requestOrientationIfScreenshotMode() }
        }
    }

    private func requestOrientationIfScreenshotMode() {
        guard screenshotMode != nil else { return }
        let portrait = (screenshotMode == "portrait")
        let mask: UIInterfaceOrientationMask = portrait ? .portrait : .landscapeRight
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            for scene in UIApplication.shared.connectedScenes {
                if let ws = scene as? UIWindowScene {
                    ws.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
                }
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}