import AppKit
import SwiftUI

@main
struct CursorFastProxyApp: App {
    init() {
        FontBook.register()
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = image
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "local.cursorfastproxy"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if let existing = others.first {
            existing.activate(options: [.activateAllWindows])
            NSApp.terminate(nil)
        }
    }

    var body: some Scene {
        Window("FastProxyAI", id: "main") {
            MainWindow()
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 620, height: 680)
    }
}
