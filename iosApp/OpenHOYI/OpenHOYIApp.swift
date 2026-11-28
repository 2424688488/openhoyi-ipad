import SwiftUI
import UIKit

@main
struct OpenHOYIApp: App {
    @StateObject private var store = OpenHoyiStore()
    @Environment(\.scenePhase) private var scenePhase
    private let screenshotMode = ProcessInfo.processInfo.environment["OPENHOYI_SCREENSHOT_MODE"]

    var body: some Scene {
        WindowGroup {
            Group {
                if screenshotMode?.hasPrefix("narrow") == true {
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
            .onAppear {
                requestOrientationIfScreenshotMode()
                activateRememberedConnections()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active { activateRememberedConnections() }
            }
            .onChange(of: store.appearance.autoReconnectEnabled) { enabled in
                if enabled { activateRememberedConnections() }
            }
        }
    }

    private func activateRememberedConnections() {
        guard screenshotMode == nil, !store.demoModeEnabled,
              store.appearance.autoReconnectEnabled,
              store.rememberedCoffeeId != nil || store.rememberedScaleId != nil else { return }
        // Start the central only after a window exists. The session ticker retains
        // the saved-device, credential and connection-state gates for reconnecting.
        store.activateBluetoothIfNeeded()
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
