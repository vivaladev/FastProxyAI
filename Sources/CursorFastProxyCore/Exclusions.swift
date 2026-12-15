import Foundation

public struct Exclusions: Sendable {
    public private(set) var domains: [String] = []
    public init() {}

    public init(yaml: String) throws {
        let invalid = WorkflowError(step: "YAML", message: "Нужен список exclude: и строки вида «  - google.com» (до 256 доменов).")
        guard yaml.utf8.count <= 32768 else { throw invalid }
        let lines = yaml.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.first == "exclude:", (2...257).contains(lines.count) else { throw invalid }
        for line in lines.dropFirst() {
            let name = line.dropFirst(4).lowercased()
            guard line.hasPrefix("  - "), name.count <= 253,
                  name.range(of: #"^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$"#,
                             options: .regularExpression) != nil else { throw invalid }
            if !domains.contains(name) { domains.append(name) }
        }
    }

    public var noProxy: String { ([ProxyCanon.noProxy] + domains.flatMap { [$0, "." + $0] }).joined(separator: ",") }
    public var bypass: String { ([ProxyCanon.bypassList] + domains.flatMap { [$0, "*." + $0] }).joined(separator: ";") }
    public var environment: [String: String] {
        Harness.environment.merging(["NO_PROXY": noProxy, "no_proxy": noProxy]) { _, new in new }
    }

    static func file(_ paths: AppPaths) -> URL { paths.egressDirectory.appendingPathComponent("exclude.yaml") }

    public static func load(_ paths: AppPaths) throws -> Self {
        guard let text = try TextFiles.read(file(paths)) else { return Self() }
        return try Self(yaml: text)
    }
}

extension ProxyWorkflow {
    public func importExclusions(_ yaml: String) throws -> Int {
        let rules = try Exclusions(yaml: yaml)
        let active = try Harness.selected(paths)
        let file = Exclusions.file(paths)
        let old = try TextFiles.read(file)
        if !active.isEmpty { _ = try settingsChanges(active, rules: rules) }
        try TextFiles.write(file, yaml, permissions: 0o600)
        do {
            if !active.isEmpty { try configure(active) }
        } catch {
            if let old { try TextFiles.write(file, old, permissions: 0o600) }
            else { try FileManager.default.removeItem(at: file) }
            throw error
        }
        return rules.domains.count
    }

    public func remove(targets: Set<Harness>, remote: RemoteWipe? = nil) throws {
        let current = try Harness.selected(paths)
        guard targets.isSubset(of: current), !targets.isEmpty || current.isEmpty else {
            throw WorkflowError(step: "удаление", message: "Проверь выбор приложений.")
        }
        let remaining = current.subtracting(targets)
        if remaining.isEmpty { try remove(remote: remote) }
        else if remote != nil { throw WorkflowError(step: "удаление", message: "VPS ещё используется.") }
        else { try configure(remaining, removing: targets) }
    }
}
