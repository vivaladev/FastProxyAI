import Foundation

public struct AppPaths: Equatable, Sendable {
    public var home: URL

    public init(home: URL) {
        self.home = home
    }

    public static var currentHome: AppPaths {
        AppPaths(home: FileManager.default.homeDirectoryForCurrentUser)
    }

    public var zshrc: URL { home.appendingPathComponent(".zshrc") }
    public var egressDirectory: URL { home.appendingPathComponent("cursor-egress") }
    public var clientConfig: URL { egressDirectory.appendingPathComponent("sing-box-client.json") }
    public var launchAgentsDirectory: URL { home.appendingPathComponent("Library/LaunchAgents") }
    public var launchAgent: URL { launchAgentsDirectory.appendingPathComponent("\(ProxyCanon.label).plist") }
    public var cursorUserDirectory: URL {
        home.appendingPathComponent("Library/Application Support/Cursor/User")
    }
    public var cursorSettings: URL { cursorUserDirectory.appendingPathComponent("settings.json") }
    public var cursorArgv: URL { home.appendingPathComponent("Library/Application Support/Cursor/argv.json") }
    public var logDirectory: URL { home.appendingPathComponent("Library/Logs/CursorFastProxy") }
    public var commandLog: URL { logDirectory.appendingPathComponent("commands.log") }

    public func display(_ url: URL) -> String {
        let prefix = home.path
        let path = url.path
        if path == prefix { return "~" }
        if path.hasPrefix(prefix + "/") {
            return "~" + path.dropFirst(prefix.count)
        }
        return path
    }
}
