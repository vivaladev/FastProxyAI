import Foundation

/// Configuration references, not a claim that the tunnel is reachable.
public struct ProxyInventory: Sendable {
    public private(set) var managed: Set<Harness> = []
    public private(set) var external: Set<Harness> = []
    private var hints: [Harness: [String]] = [:]
    private var sources: [Harness: [String]] = [:]

    public init() {}

    public func description(_ target: Harness) -> String {
        sources[target]?.joined(separator: " · ") ?? "Не настроено FastProxyAI"
    }

    public func externalDescription(_ target: Harness) -> String? {
        hints[target]?.joined(separator: ", ")
    }

    private mutating func add(_ target: Harness, _ label: String, owned: Bool) {
        guard owned else {
            external.insert(target)
            if hints[target]?.contains(label) != true { hints[target, default: []].append(label) }
            return
        }
        managed.insert(target)
        if sources[target]?.contains(label) != true { sources[target, default: []].append(label) }
    }

    static func local(_ value: String) -> Bool {
        value.range(of: #"^(?:(?:https?|socks5h?)://)?(?:localhost|127\.0\.0\.1|\[::1\]):18081/?$"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func cursorUsesProxy(_ text: String, key: String) throws -> Bool {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        var parser = Parser(text)
        guard let match = try parser.parseObject().properties.first(where: { $0.key == key }),
              let value = try? JSONDecoder().decode(String.self, from: Data(text[match.valueRange].utf8)) else { return false }
        return local(value)
    }

    private static func referencesProxy(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { line in
            let code = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            return code.range(of: #"(?:localhost|127\.0\.0\.1|\[::1\]):18081(?![0-9])"#,
                              options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    public static func scan(_ paths: AppPaths) throws -> Self {
        var result = Self()
        let profile = try TextFiles.read(paths.zshrc) ?? ""
        let (outside, saved) = try Harness.split(profile)
        for (file, key) in [(paths.cursorSettings, "http.proxy"), (paths.cursorArgv, "proxy-server")] {
            if let text = try TextFiles.read(file), try cursorUsesProxy(text, key: key) {
                result.add(.cursor, "Desktop", owned: true)
            }
        }

        let records = try TextFiles.read(paths.egressDirectory.appendingPathComponent("managed-desktop.json"))
        let owned = try records.map { try JSONDecoder().decode([String: [String: String]].self, from: Data($0.utf8)) } ?? [:]
        for target in [Harness.claude, .codex] {
            let name = target.rawValue.lowercased()
            for file in try DesktopProfiles.files(for: target, paths: paths) {
                guard let text = try TextFiles.read(file) else { continue }
                let obj = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
                guard let proxy = obj?["proxy"] as? [String: Any], let server = proxy["server"] as? String,
                      referencesProxy(server) else { continue }
                let prefix = paths.home.appendingPathComponent("Library/Application Support").path + "/"
                let key = String(file.path.dropFirst(prefix.count))
                let managed = owned[key] != nil && owned[key] == (proxy as? [String: String])
                result.add(target, managed ? "Desktop" : "Desktop вручную", owned: managed)
            }
            for dir in [".local/bin", "bin"] {
                let file = paths.home.appendingPathComponent(dir + "/" + name)
                if FileManager.default.fileExists(atPath: file.path) {
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    let bytes = try handle.read(upToCount: 131072) ?? Data()
                    if !bytes.contains(0), let script = String(data: bytes, encoding: .utf8), referencesProxy(script) {
                        result.add(target, "скрипт ~/" + dir + "/" + name, owned: false)
                    }
                }
            }
            if outside.split(separator: "\n").contains(where: { $0.contains(name) && referencesProxy(String($0)) }) {
                result.add(target, "CLI вручную в zsh", owned: false)
            }
        }

        if let env = try TextFiles.read(paths.home.appendingPathComponent(".codex/.env")) {
            var inside = false
            for row in env.components(separatedBy: "\n") {
                if row == "# >>> FastProxyAI >>>" { inside = true; continue }
                if row == "# <<< FastProxyAI <<<" { inside = false; continue }
                if referencesProxy(row) { result.add(.codex, inside ? "CLI" : "CLI вручную", owned: inside) }
            }
        }
        if let text = try TextFiles.read(paths.home.appendingPathComponent(".claude/settings.json")), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let record = try TextFiles.read(paths.egressDirectory.appendingPathComponent("fastproxy-claude.json"))
            let keys = try record.map { try JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
            var root = Parser(text)
            if let prop = try root.parseObject().properties.first(where: { $0.key == "env" }) {
                let env = String(text[prop.valueRange])
                var parser = Parser(env)
                for field in try parser.parseObject().properties where field.key.lowercased().hasSuffix("_proxy") {
                    if referencesProxy(String(env[field.valueRange])) {
                        let managed = keys.contains(field.key)
                        result.add(.claude, managed ? "CLI" : "CLI вручную", owned: managed)
                    }
                }
            }
        }
        for target in saved where target != .cursor {
            let prefix = "function " + target.rawValue.lowercased() + " { /usr/bin/env "
            if profile.split(separator: "\n").contains(where: { $0.hasPrefix(prefix) && referencesProxy(String($0)) }) {
                result.add(target, "CLI", owned: true)
            }
        }
        return result
    }
}
