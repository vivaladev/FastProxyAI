import AppKit
import SwiftUI
import CursorFastProxyCore

@main
struct FastProxyEntry {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--ssh-socks" {
            do {
                let config = AppPaths.currentHome.clientConfig
                guard Transport.configured(config) == .ssh, let credentials = try KeychainStore().read() else { exit(1) }
                try SSHAgent.run(credentials, config: config, prefix: ToolPaths.brewPrefix() ?? "/opt/homebrew")
            } catch { exit(1) }
            return
        }
        CursorFastProxyApp.main()
    }
}

struct CursorFastProxyApp: App {
    init() {
        FontBook.register()
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = image
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "local.cursorfastproxy"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.activationPolicy == .regular }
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
