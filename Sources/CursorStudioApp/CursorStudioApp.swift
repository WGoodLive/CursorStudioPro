import AppKit
import SwiftUI

final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Stay resident in the macOS Menu Bar like Mac Cursor Pro
        false
    }
}

@main
struct CursorStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @StateObject private var controller = AppController()

    var body: some Scene {
        Window("CursorStudio Pro — 原生鼠标主题与动效工坊", id: "studio") {
            MainStudioView(controller: controller)
        }
        .defaultSize(width: 1020, height: 700)

        MenuBarExtra("CursorStudio Pro", systemImage: "computermouse.fill") {
            MenuBarControlView(controller: controller, themeManager: controller.themeManager)
        }
    }
}
