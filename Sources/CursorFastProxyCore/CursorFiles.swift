import Foundation

public enum CursorFiles {
    public static func applySettings(_ source: String?, rules: Exclusions = Exclusions()) throws -> String {
        var text = source ?? "{\n}\n"
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = "{\n}\n" }
        text = try JsonText.set(text, key: "http.proxy", value: .string(ProxyCanon.proxyURL))
        text = try JsonText.set(text, key: "http.proxySupport", value: .string("override"))
        text = try JsonText.set(text, key: "cursor.general.disableHttp2", value: .bool(true))
        text = try JsonText.set(text, key: "http.noProxy", value: .string(rules.noProxy))
        return text
    }

    public static func removeSettings(_ source: String) throws -> String {
        var text = source
        for key in ProxyCanon.settingsKeys {
            text = try JsonText.remove(text, key: key)
        }
        return text
    }

    public static func applyArgv(_ source: String?, rules: Exclusions = Exclusions()) throws -> String {
        var text = source ?? "{\n}\n"
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text = "{\n}\n" }
        text = try JsonText.set(text, key: "proxy-server", value: .string(ProxyCanon.proxyURL))
        text = try JsonText.set(text, key: "proxy-bypass-list", value: .string(rules.bypass))
        return text
    }

    public static func removeArgv(_ source: String) throws -> String {
        var text = source
        for key in ProxyCanon.argvKeys {
            text = try JsonText.remove(text, key: key)
        }
        return text
    }
}
