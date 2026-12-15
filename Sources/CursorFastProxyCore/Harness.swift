import Foundation

public enum Harness: String, CaseIterable, Sendable {
    case claude = "Claude", codex = "Codex", cursor = "Cursor"

    var probe: String {
        switch self {
        case .claude: return "https://api.anthropic.com/"
        case .codex: return "https://api.openai.com/"
        case .cursor: return "https://api2.cursor.sh/"
        }
    }

    public static let environment = [
        "HTTP_PROXY": ProxyCanon.proxyURL, "HTTPS_PROXY": ProxyCanon.proxyURL,
        "http_proxy": ProxyCanon.proxyURL, "https_proxy": ProxyCanon.proxyURL,
        "NO_PROXY": ProxyCanon.noProxy, "no_proxy": ProxyCanon.noProxy
    ]

    private static let start = "\n# >>> FastProxyAI >>>\n"
    private static let end = "# <<< FastProxyAI <<<\n"

    static func split(_ text: String) throws -> (String, Set<Harness>) {
        guard let a = text.range(of: start), let b = text.range(of: end), a.upperBound <= b.lowerBound,
              !text[b.upperBound...].contains(start) else {
            if text.contains(">>> FastProxyAI") || text.contains("<<< FastProxyAI") {
                throw WorkflowError(step: "zsh", message: "Проверь границы блока FastProxyAI в ~/.zshrc")
            }
            return (text, [])
        }
        let names = text[a.upperBound..<b.lowerBound].prefix { $0 != "\n" }.split(separator: " ")
        return (text.replacingCharacters(in: a.lowerBound..<b.upperBound, with: ""),
                Set(names.compactMap { Harness(rawValue: String($0)) }))
    }

    public static func selected(_ paths: AppPaths) throws -> Set<Harness> {
        let saved = try split(TextFiles.read(paths.zshrc) ?? "").1
        if !saved.isEmpty { return saved }
        // Detect an existing local proxy.
        return try TextFiles.read(paths.cursorSettings)?.contains(ProxyCanon.proxyURL) == true ? [.cursor] : []
    }

    static func profile(_ base: String, _ targets: Set<Harness>, rules: Exclusions) -> String {
        guard !targets.isEmpty else { return base }
        let ordered = allCases.filter(targets.contains)
        var block = start + "# " + ordered.map(\.rawValue).joined(separator: " ") + "\n"
        let environment = rules.environment
        let vars = environment.keys.sorted().map { "\($0)='\(environment[$0]!)'" }.joined(separator: " ")
        for target in ordered where target != .cursor {
            let cmd = target.rawValue.lowercased()
            block += "function \(cmd) { /usr/bin/env \(vars) \(cmd) \"$@\"; }\n"
        }
        return base + block + end
    }
}

extension ProxyWorkflow {
    func configure(_ targets: Set<Harness>) throws {
        let original = try TextFiles.read(paths.zshrc) ?? ""
        let base = try Harness.split(original).0
        let rules = try Exclusions.load(paths)
        let updated = Harness.profile(base, targets, rules: rules)
        let removeCursor = try Harness.selected(paths).contains(.cursor)
        let changes = try settingsChanges(targets, rules: rules)
        let snapshots = try changes.map { ($0.0, try TextFiles.read($0.0)) }
        var written = 0
        do {
            for (url, contents) in changes {
                guard try TextFiles.read(url) == snapshots[written].1 else {
                    throw WorkflowError(step: "настройки", message: "Файл изменился. Повтори настройку.")
                }
                try log("update " + paths.display(url), secrets: [:])
                if let contents {
                    try TextFiles.write(url, contents, permissions: 0o600)
                } else {
                    try FileManager.default.removeItem(at: url)
                }
                written += 1
            }
            if targets.contains(.cursor) {
                try installCursorProxy(rules)
            } else if removeCursor {
                try removeCursorProxy()
            }
            if original != updated {
                try log("write ~/.zshrc FastProxyAI", secrets: [:])
                try TextFiles.write(paths.zshrc, updated, permissions: nil)
            }
        } catch {
            for index in (0..<written).reversed() {
                let (url, old) = snapshots[index]
                guard try TextFiles.read(url) == changes[index].1 else { continue }
                if let old { try TextFiles.write(url, old, permissions: 0o600) }
                else { try FileManager.default.removeItem(at: url) }
            }
            throw error
        }
    }
}
