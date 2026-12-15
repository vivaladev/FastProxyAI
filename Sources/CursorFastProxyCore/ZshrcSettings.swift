import Foundation

public enum ZshrcError: Error, Equatable, LocalizedError {
    case missingExportPath
    case brokenMarker
    case emptyField(String)

    public var errorDescription: String? {
        switch self {
        case .missingExportPath:
            return "в ~/.zshrc нет строки export PATH"
        case .brokenMarker:
            return "блок cursor-fast-proxy в ~/.zshrc оборван"
        case .emptyField(let name):
            return "пустое поле \(name)"
        }
    }
}

public enum ZshrcSettings {
    public static let begin = "# >>> cursor-fast-proxy >>>"
    public static let end = "# <<< cursor-fast-proxy <<<"

    public struct Credentials: Equatable, Sendable {
        public var ip: String
        public var user: String
        public var password: String

        public init(ip: String, user: String, password: String) {
            self.ip = ip
            self.user = user
            self.password = password
        }

        public var secrets: [String: String] {
            [
                "CURSOR_FAST_PROXY_IP": ip,
                "CURSOR_FAST_PROXY_USER": user,
                "CURSOR_FAST_PROXY_PASS": password,
            ]
        }
    }

    public static func validate(_ credentials: Credentials) throws {
        try require(credentials.ip, name: "ip", allowSpaces: false)
        try require(credentials.user, name: "user", allowSpaces: false)
        try require(credentials.password, name: "password", allowSpaces: true)
    }

    public static func upsert(_ contents: String, credentials: Credentials) throws -> String {
        try validate(credentials)
        var lines = splitLines(contents)
        lines = try removingBlock(lines)
        guard let index = lines.firstIndex(where: isExportPathLine) else {
            throw ZshrcError.missingExportPath
        }
        lines.insert(contentsOf: blockLines(credentials), at: index)
        return joinLines(lines, trailingNewline: true)
    }

    public static func read(_ contents: String) throws -> Credentials? {
        let lines = splitLines(contents)
        guard let start = lines.firstIndex(of: begin) else {
            if lines.contains(end) { throw ZshrcError.brokenMarker }
            return nil
        }
        guard let stop = lines.firstIndex(of: end), stop > start else {
            throw ZshrcError.brokenMarker
        }
        let body = lines[(start + 1)..<stop]
        func value(_ name: String) -> String? {
            let prefix = "export \(name)="
            guard let line = body.first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(prefix) }) else {
                return nil
            }
            let raw = line.trimmingCharacters(in: .whitespaces).dropFirst(prefix.count)
            return unescape(String(raw))
        }
        guard let ip = value("CURSOR_FAST_PROXY_IP"),
              let user = value("CURSOR_FAST_PROXY_USER"),
              let password = value("CURSOR_FAST_PROXY_PASS")
        else { return nil }
        return Credentials(ip: ip, user: user, password: password)
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func blockLines(_ credentials: Credentials) -> [String] {
        [
            begin,
            "export CURSOR_FAST_PROXY_IP=\(shellQuote(credentials.ip))",
            "export CURSOR_FAST_PROXY_USER=\(shellQuote(credentials.user))",
            "export CURSOR_FAST_PROXY_PASS=\(shellQuote(credentials.password))",
            end,
        ]
    }

    static func isExportPathLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("export PATH") else { return false }
        let rest = trimmed.dropFirst("export PATH".count)
        return rest.isEmpty || rest.hasPrefix("=") || rest.first?.isWhitespace == true
    }

    static func removingBlock(_ lines: [String]) throws -> [String] {
        let starts = lines.indices.filter { lines[$0] == begin }
        let stops = lines.indices.filter { lines[$0] == end }
        if starts.isEmpty && stops.isEmpty { return lines }
        guard starts.count == 1, stops.count == 1, let start = starts.first, let stop = stops.first, stop > start else {
            throw ZshrcError.brokenMarker
        }
        var copy = lines
        copy.removeSubrange(start...stop)
        return copy
    }

    static func splitLines(_ contents: String) -> [String] {
        var text = contents
        if text.hasSuffix("\n") { text.removeLast() }
        if text.isEmpty { return [] }
        return text.components(separatedBy: "\n")
    }

    static func joinLines(_ lines: [String], trailingNewline: Bool) -> String {
        var text = lines.joined(separator: "\n")
        if trailingNewline { text.append("\n") }
        return text
    }

    static func unescape(_ raw: String) -> String? {
        guard raw.count >= 2, raw.first == "'", raw.last == "'" else { return nil }
        let inner = raw.dropFirst().dropLast()
        return inner.replacingOccurrences(of: "'\\''", with: "'")
    }

    static func require(_ value: String, name: String, allowSpaces: Bool) throws {
        if value.isEmpty || value.contains("\n") || value.contains("\r") {
            throw ZshrcError.emptyField(name)
        }
        if !allowSpaces, value.contains(where: { $0.isWhitespace }) {
            throw ZshrcError.emptyField(name)
        }
    }
}
