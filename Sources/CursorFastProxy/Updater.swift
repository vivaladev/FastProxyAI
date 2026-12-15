import CryptoKit
import CursorFastProxyCore
import Foundation

struct Updater {
    static let repo = "vivaladev/FastProxyAI"
    #if arch(arm64)
    static let archive = "FastProxyAI-arm64.zip"
    #else
    static let archive = "FastProxyAI-x86_64.zip"
    #endif

    struct Release: Decodable, Sendable {
        let tag_name: String
        let assets: [Asset]
        struct Asset: Decodable, Sendable {
            let name: String
            let digest: String?
        }
        var version: String { String(tag_name.dropFirst()) }
    }

    static func error(_ message: String) -> WorkflowError {
        WorkflowError(step: "GitHub", message: message)
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.environment = ["HOME": NSHomeDirectory(), "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                               "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_NO_EXTENSION_UPDATE_NOTIFIER": "1"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw error(path.hasSuffix("/gh") ? "Проверь сеть и доступ к репозиторию через gh auth login." : "Ошибка загрузки или проверки файла.")
        }
        return data
    }

    static func github(_ args: [String]) throws -> Data {
        guard let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile) else {
            throw error("Установи GitHub CLI и выполни gh auth login.")
        }
        return try run(gh, args)
    }

    static func download(_ url: String) throws -> Data {
        try run("/usr/bin/curl", ["-q", "-fsSL", "--proto", "=https", "--max-time", "45",
                                  "--max-filesize", "33554432", url])
    }

    static func yaml(_ link: String) throws -> String {
        let invalid = error("Вставь ссылку на файл .yaml на GitHub.")
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil else { throw invalid }
        var parts = url.path.split(separator: "/").map(String.init)
        if url.host == "github.com", parts.count >= 5, parts[2] == "blob" || parts[2] == "raw" {
            parts.remove(at: 2)
        } else if url.host != "raw.githubusercontent.com" { throw invalid }
        if parts.count >= 6 && parts[2] == "refs" && parts[3] == "heads" { parts.removeSubrange(2...3) }
        guard parts.count >= 4, parts.last?.hasSuffix(".yaml") == true,
              parts.allSatisfy({ $0 != "." && $0 != ".." && $0.range(of: #"^[a-zA-Z0-9_.-]+$"#, options: .regularExpression) != nil }) else { throw invalid }
        let endpoint = "repos/\(parts[0])/\(parts[1])/contents/\(parts.dropFirst(3).joined(separator: "/"))?ref=\(parts[2])"
        let data: Data
        if let raw = try? download("https://raw.githubusercontent.com/" + parts.joined(separator: "/")) {
            data = raw
        } else {
            data = try github(["api", "--hostname", "github.com", "-H", "Accept: application/vnd.github.raw+json", endpoint])
        }
        guard let yaml = String(data: data, encoding: .utf8) else { throw invalid }
        return yaml
    }

    static func latest() throws -> Release? {
        let data = try download("https://api.github.com/repos/\(repo)/releases/latest")
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard release.tag_name.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil else {
            throw error("Неизвестный формат версии.")
        }
        return release.version.compare(AppVersion.current, options: .numeric) == .orderedDescending ? release : nil
    }

    static func install(_ release: Release) throws -> Bool {
        let fm = FileManager.default
        let app = Bundle.main.bundleURL
        guard let digest = release.assets.first(where: { $0.name == archive })?.digest else {
            throw error("Нет сборки с контрольной суммой для этого Mac.")
        }
        guard app.pathExtension == "app", fm.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw error("Перемести FastProxyAI.app в доступную для записи папку.")
        }
        let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? fm.removeItem(at: dir) }
        let zip = dir.appendingPathComponent(archive)
        try download("https://github.com/\(repo)/releases/download/\(release.tag_name)/\(archive)").write(to: zip)
        let hash = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard digest == "sha256:" + hash else { throw error("Контрольная сумма не совпадает.") }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
        let next = dir.appendingPathComponent("FastProxyAI.app")
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", next.path])
        guard let bundle = Bundle(url: next), bundle.bundleIdentifier == "local.cursorfastproxy",
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == release.version,
              bundle.executableURL?.lastPathComponent == "FastProxyAI" else {
            throw error("Версия или идентификатор приложения не совпадает.")
        }
        _ = try fm.replaceItemAt(app, withItemAt: next, options: .usingNewMetadataOnly)
        return true
    }
}
