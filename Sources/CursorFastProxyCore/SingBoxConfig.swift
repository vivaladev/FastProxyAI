import Foundation

public struct RealityPublic: Equatable {
    public var uuid: String
    public var publicKey: String
    public var shortId: String

    public init(uuid: String, publicKey: String, shortId: String) {
        self.uuid = uuid
        self.publicKey = publicKey
        self.shortId = shortId
    }
}

public enum Transport: String, Sendable {
    case reality = "VLESS + REALITY"
    case ssh = "SSH SOCKS5"

    public var port: Int { self == .ssh ? 22 : ProxyCanon.serverPort }
    public static let socksPort = 18083

    public static func configured(_ url: URL) -> Transport {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let outbound = (json["outbounds"] as? [[String: Any]])?.first,
              outbound["tag"] as? String == "ssh-socks" else { return .reality }
        return .ssh
    }
}

public enum SingBoxConfig {
    public static func client(server: String, material: RealityPublic) throws -> String {
        try mixed(outbound: [
            "type": "vless",
            "tag": "vps",
            "server": server,
            "server_port": ProxyCanon.serverPort,
            "uuid": material.uuid,
            "flow": "xtls-rprx-vision",
            "tls": [
                "enabled": true,
                "server_name": ProxyCanon.sni,
                "utls": ["enabled": true, "fingerprint": "chrome"],
                "reality": [
                    "enabled": true,
                    "public_key": material.publicKey,
                    "short_id": material.shortId,
                ],
            ],
        ])
    }

    public static func sshClient() throws -> String {
        try mixed(outbound: ["type": "socks", "tag": "ssh-socks", "version": "5",
                             "server": ProxyCanon.listenHost, "server_port": Transport.socksPort])
    }

    private static func mixed(outbound: [String: Any]) throws -> String {
        let object: [String: Any] = [
            "log": ["level": "warn", "timestamp": true],
            "inbounds": [[
                "type": "mixed",
                "tag": "mixed-in",
                "listen": ProxyCanon.listenHost,
                "listen_port": ProxyCanon.listenPort,
            ]],
            "outbounds": [outbound],
        ]
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        guard var text = String(data: data, encoding: .utf8) else {
            throw WorkflowError(step: "клиент", message: "не собрался JSON клиента")
        }
        if !text.hasSuffix("\n") { text.append("\n") }
        if text.contains("\"tun\"") || text.contains("\"type\" : \"tun\"") || text.contains("\"type\": \"tun\"") {
            throw WorkflowError(step: "клиент", message: "клиентский конфиг содержит tun")
        }
        return text
    }

    public static func parseBootstrap(_ stdout: String) throws -> RealityPublic {
        func grab(_ name: String) throws -> String {
            var found: String?
            for line in stdout.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                let prefix = name + "="
                guard trimmed.hasPrefix(prefix) else { continue }
                let value = Self.cleanBootstrapValue(String(trimmed.dropFirst(prefix.count)))
                if value.isEmpty { continue }
                found = value
            }
            if let found { return found }
            throw WorkflowError(step: "ssh", message: "в ответе VPS нет \(name)")
        }
        let material = RealityPublic(
            uuid: try grab("UUID"),
            publicKey: try grab("PUBLIC_KEY"),
            shortId: try grab("SHORT_ID")
        )
        if material.uuid.count < 32 || material.publicKey.isEmpty || material.shortId.count < 8 {
            throw WorkflowError(step: "ssh", message: "ответ VPS не похож на ключи Reality")
        }
        return material
    }

    static func cleanBootstrapValue(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 2 {
            let quotePairs: [Character: Character] = ["'": "'", "\"": "\""]
            if let closing = quotePairs[value[value.startIndex]], value[value.index(before: value.endIndex)] == closing {
                value = String(value.dropFirst().dropLast())
            }
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
