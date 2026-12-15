import Foundation

extension ProxyWorkflow {
    // Prepare all changes before touching any of the user's files.
    func settingsChanges(_ targets: Set<Harness>, rules: Exclusions, removing: Set<Harness>? = nil) throws -> [(URL, String?)] {
        var changes = try desktopChanges(targets, rules: rules, removing: removing)
        let codex = paths.home.appendingPathComponent(".codex/.env")
        let claude = paths.home.appendingPathComponent(".claude/settings.json")
        let marker = paths.egressDirectory.appendingPathComponent("fastproxy-claude.json")
        let vars = rules.environment
        let keys = vars.keys.sorted()
        let start = "\n# >>> FastProxyAI >>>\n"
        let end = "# <<< FastProxyAI <<<\n"
        let block = start + keys.map { "\($0)=\(vars[$0]!)\n" }.joined() + end

        if removing?.contains(.codex) ?? (targets.contains(.codex) || FileManager.default.fileExists(atPath: codex.path)) {
            let old = try TextFiles.read(codex) ?? ""
            var text = old
            if let a = old.range(of: start), let b = old.range(of: end), a.upperBound <= b.lowerBound {
                let rows = old[a.upperBound..<b.lowerBound].split(separator: "\n")
                if rows.count == keys.count && zip(rows, keys).allSatisfy({ row, key in
                    row == "\(key)=\(vars[key]!)" || (key.lowercased() == "no_proxy" && row.hasPrefix(key + "=localhost,127.0.0.1,"))
                }) { text.removeSubrange(a.lowerBound..<b.upperBound) }
            }
            guard !text.contains(">>> FastProxyAI") && !text.contains("<<< FastProxyAI") else {
                throw WorkflowError(step: "Codex", message: "Блок FastProxyAI в ~/.codex/.env изменён вручную.")
            }
            if targets.contains(.codex) {
                for line in text.split(separator: "\n") {
                    let key = line.prefix { $0 != "=" }.split(whereSeparator: \.isWhitespace).last
                    if let key, vars[String(key)] != nil, !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                        throw WorkflowError(step: "Codex", message: "В ~/.codex/.env уже задан прокси. Убери конфликтующие переменные и повтори.")
                    }
                }
                text += block
            }
            if old != text { changes.append((codex, text.isEmpty ? nil : text)) }
        }

        let saved = try TextFiles.read(marker)
        if (removing?.contains(.claude) ?? true) && (targets.contains(.claude) || saved != nil) {
            let old = try TextFiles.read(claude)
            var root = old ?? "{}"
            var parser = Parser(root)
            let tree = try parser.parseObject()
            let range = tree.properties.first { $0.key == "env" }?.valueRange
            var env = range.map { String(root[$0]) } ?? "{}"
            var nested = Parser(env)
            let props = try nested.parseObject().properties
            let owned = try saved.map { try JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
            var added = Set(owned)
            for key in keys {
                if let prop = props.first(where: { $0.key == key }) {
                    let current = String(env[prop.valueRange])
                    let managedList = owned.contains(key) && key.lowercased() == "no_proxy" && current.hasPrefix("\"localhost,127.0.0.1,")
                    if current != JsonLiteral.string(vars[key]!).encoded && !managedList {
                        if targets.contains(.claude) {
                            throw WorkflowError(step: "Claude", message: "В ~/.claude/settings.json уже задан другой прокси (env.\(key)).")
                        }
                    }
                } else if targets.contains(.claude) {
                    added.insert(key)
                }
            }
            for key in keys {
                if targets.contains(.claude) {
                    env = try JsonText.set(env, key: key, value: .string(vars[key]!))
                } else if added.contains(key) {
                    var current = Parser(env)
                    if let prop = try current.parseObject().properties.first(where: { $0.key == key }),
                       String(env[prop.valueRange]) == JsonLiteral.string(vars[key]!).encoded ||
                        (key.lowercased() == "no_proxy" && env[prop.valueRange].hasPrefix("\"localhost,127.0.0.1,")) {
                        env = try JsonText.remove(env, key: key)
                    }
                }
            }
            if let range {
                root.replaceSubrange(range, with: env)
            } else if targets.contains(.claude) {
                let insertion = try JsonText.insertionText(source: root, closing: tree.closing, key: "env", encoded: env)
                root.insert(contentsOf: insertion, at: tree.closing)
            }
            if targets.contains(.claude) {
                let record = String(decoding: try JSONEncoder().encode(added.sorted()), as: UTF8.self)
                if saved != record { changes.append((marker, record)) }
            }
            if old != root && (old != nil || targets.contains(.claude)) { changes.append((claude, root)) }
            if !targets.contains(.claude) { changes.append((marker, nil)) }
        }
        return changes
    }
}
