import SwiftUI
import AppKit

@main
struct QingXingApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.menuBarSymbol)
                    .foregroundStyle(model.menuBarTint)
                if let countdown = model.menuBarCountdownText {
                    Text(countdown)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("轻醒设置", id: "settings") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 580, height: 680)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
