import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 讓 `swift run` 直接執行時也能有正常的視窗與 Dock 圖示
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MacCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = CleanerEngine()

    var body: some Scene {
        WindowGroup("Mac 系統資料清理") {
            ContentView()
                .environmentObject(engine)
        }
        .windowResizability(.contentMinSize)
    }
}
