import CursorFastProxyCore
import Foundation

final class PipeBox: @unchecked Sendable {
    var data = Data()
}

struct ProcessShell: Shell {
    func run(executable: String, arguments: [String], environment: [String: String], standardInput: Data?) throws -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        let proxyKeys = [
            "CURSOR_FAST_PROXY_IP", "CURSOR_FAST_PROXY_USER", "CURSOR_FAST_PROXY_PASS",
            "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy",
            "SOCKS_PROXY", "SOCKS5_PROXY", "socks_proxy", "socks5_proxy",
            "GIT_HTTP_PROXY", "GIT_HTTPS_PROXY",
        ]
        for key in proxyKeys { env.removeValue(forKey: key) }
        for (key, value) in environment { env[key] = value }
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let group = DispatchGroup()
        let outBox = PipeBox()
        let errBox = PipeBox()
        group.enter()
        DispatchQueue.global().async {
            outBox.data = stdout.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global().async {
            errBox.data = stderr.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        if let standardInput {
            let input = Pipe()
            process.standardInput = input
            try process.run()
            input.fileHandleForWriting.write(standardInput)
            try input.fileHandleForWriting.close()
        } else {
            try process.run()
        }
        process.waitUntilExit()
        group.wait()
        let outData = outBox.data
        let errData = errBox.data
        return ShellResult(
            status: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }
}

enum ToolPaths {
    static func brewPrefix() -> String? {
        if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew") { return "/opt/homebrew" }
        if FileManager.default.isExecutableFile(atPath: "/usr/local/bin/brew") { return "/usr/local" }
        return nil
    }

    static func bootstrapScript() -> String? {
        bundledScript(named: "bootstrap-vps")
    }

    static func teardownScript() -> String? {
        bundledScript(named: "teardown-vps")
    }

    static func bundledScript(named name: String) -> String? {
        let candidates: [URL?] = [
            AppResources.url(forResource: name, withExtension: "sh"),
            Bundle.main.executableURL?
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/\(name).sh"),
        ]
        for case let url? in candidates where FileManager.default.fileExists(atPath: url.path) {
            return try? String(contentsOf: url, encoding: .utf8)
        }
        return nil
    }
}
