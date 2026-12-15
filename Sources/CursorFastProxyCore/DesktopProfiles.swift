import Foundation

/// Desktop profiles are independent of executable names and application locations.
public enum DesktopProfiles {
    public static func files(for target: Harness, paths: AppPaths) throws -> [URL] {
        guard target != .cursor else { return [] }
        let fm = FileManager.default
        let base = paths.home.appendingPathComponent("Library/Application Support")
        let root = base.appendingPathComponent(target.rawValue)
        var directories = [root, root.appendingPathComponent("Default")]
        if fm.fileExists(atPath: root.path) {
            for dir in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
                let name = dir.lastPathComponent
                if name.hasPrefix("Profile ") || (target == .codex && name == "codex-browser-app") {
                    directories.append(dir)
                }
            }
        }
        for dir in directories {
            let partitions = dir.appendingPathComponent("Partitions")
            if fm.fileExists(atPath: partitions.path) {
                directories += try fm.contentsOfDirectory(at: partitions, includingPropertiesForKeys: nil)
            }
        }
        let existing = directories.map { $0.appendingPathComponent("Preferences") }
            .filter { fm.fileExists(atPath: $0.path) }
        var files = Set(existing)
        if !existing.contains(where: { $0 == root.appendingPathComponent("Preferences") ||
            $0 == root.appendingPathComponent("Default/Preferences") }) {
            files.insert(root.appendingPathComponent("Preferences"))
            if target == .codex { files.insert(root.appendingPathComponent("Default/Preferences")) }
        }
        for file in files {
            guard file.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else {
                throw WorkflowError(step: target.rawValue, message: "Профиль ссылается на другую папку.")
            }
        }
        return files.sorted { $0.path < $1.path }
    }

    static func patch(_ text: String, proxy: [String: String]?) throws -> String {
        if let proxy {
            let encoded = String(decoding: try JSONSerialization.data(withJSONObject: proxy, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
            var parser = Parser(text)
            let tree = try parser.parseObject()
            if let prop = tree.properties.first(where: { $0.key == "proxy" }) {
                return text.replacingCharacters(in: prop.valueRange, with: encoded)
            }
            let insertion = try JsonText.insertionText(source: text, closing: tree.closing, key: "proxy", encoded: encoded)
            return text.replacingCharacters(in: tree.closing..<tree.closing, with: insertion)
        }
        return try JsonText.remove(text, key: "proxy")
    }
}

extension ProxyWorkflow {
    func desktopChanges(_ targets: Set<Harness>, rules: Exclusions, removing: Set<Harness>? = nil) throws -> [(URL, String?)] {
        let marker = paths.egressDirectory.appendingPathComponent("managed-desktop.json")
        let record = try TextFiles.read(marker)
        typealias Entries = [String: [String: String]]
        var owned = try record.map { try JSONDecoder().decode(Entries.self, from: Data($0.utf8)) } ?? [:]
        let original = owned
        let proxy = ["mode": "fixed_servers", "server": ProxyCanon.proxyURL, "bypass_list": rules.bypass]
        var edits: [(URL, String?)] = []
        for target in [Harness.codex, .claude] {
            if let removing, !removing.contains(target) { continue }
            let enabled = targets.contains(target)
            if !enabled && !owned.keys.contains(where: { $0.hasPrefix(target.rawValue + "/") }) { continue }
            let files = try DesktopProfiles.files(for: target, paths: paths)
            let prefix = paths.home.appendingPathComponent("Library/Application Support").path + "/"
            for file in files {
                let key = String(file.path.dropFirst(prefix.count))
                if !enabled && owned[key] == nil { continue }
                let text = try TextFiles.read(file) ?? "{}"
                guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                    throw WorkflowError(step: target.rawValue, message: "Неверный формат Preferences. Файл не изменён.")
                }
                let current = object["proxy"] as? [String: String]
                if object["proxy"] != nil && (current == nil || current != owned[key]) {
                    if enabled {
                        throw WorkflowError(step: target.rawValue, message: "В Preferences уже настроен другой прокси. Проверь настройки приложения.")
                    }
                    owned.removeValue(forKey: key)
                    continue
                }
                let desired = enabled ? proxy : nil
                owned[key] = desired
                guard current != desired else { continue }
                if desktopRunning(target) {
                    throw WorkflowError(step: target.rawValue, message: "Закрой \(target.rawValue) Desktop через ⌘Q и повтори. Открытое приложение может перезаписать Preferences.")
                }
                let updated = try DesktopProfiles.patch(text, proxy: desired)
                _ = try JSONSerialization.jsonObject(with: Data(updated.utf8))
                edits.append((file, updated))
            }
            if !enabled { owned = owned.filter { !$0.key.hasPrefix(target.rawValue + "/") } }
        }
        if original != owned {
            let data = try JSONEncoder().encode(owned)
            edits.append((marker, owned.isEmpty ? nil : String(decoding: data, as: UTF8.self)))
        }
        return edits
    }
}
