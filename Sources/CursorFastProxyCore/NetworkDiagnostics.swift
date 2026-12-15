import Foundation

public enum NetworkDiagnostics {
    public struct Item: Equatable, Identifiable, Sendable {
        public var id: String
        public var title: String
        public var state: State
        public var status: String
        public var detail: String

        public var hover: String {
            detail + "\n\nСейчас: " + status
        }
    }

    public enum State: Equatable, Sendable {
        case pending
        case ok
        case failed
    }

    public static func pending() -> [Item] {
        [
            item("proxy", "Прокси включён", .pending, "ещё не проверялось", proxyEnabledDetail),
            item("reach", "Коннект до прокси", .pending, "ещё не проверялось", proxyReachableDetail),
            item("direct", "Коннект до VPS из этой сети", .pending, "ещё не проверялось", vpsDirectDetail),
            item("tunnel", "Коннект до VPS через туннель", .pending, "ещё не проверялось", vpsTunnelDetail),
        ]
    }

    public static func collect(shell: Shell, uid: Int, vpsHost: String, targets: Set<Harness> = [.cursor]) throws -> [Item] {
        let launch = try shell.run(
            executable: "/bin/launchctl",
            arguments: ["print", "gui/\(uid)/\(ProxyCanon.label)"],
            environment: [:],
            standardInput: nil
        )
        let enabled = proxyEnabled(launchctlStatus: launch.status, output: launch.stdout + launch.stderr)

        let local = try shell.run(
            executable: "/usr/bin/nc",
            arguments: ["-z", "-G", "3", ProxyCanon.listenHost, String(ProxyCanon.listenPort)],
            environment: [:],
            standardInput: nil
        )
        let reachable = proxyReachable(status: local.status)

        let host = vpsHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let direct: Item
        if host.isEmpty || host.contains(where: \.isWhitespace) {
            direct = item("direct", "Коннект до VPS из этой сети", .failed, "в настройках нет ip", vpsDirectDetail)
        } else {
            let remote = try shell.run(
                executable: "/usr/bin/nc",
                arguments: ["-z", "-G", "5", host, String(ProxyCanon.serverPort)],
                environment: [:],
                standardInput: nil
            )
            direct = vpsDirect(status: remote.status)
        }

        var tunnel = vpsTunnel(status: 1, httpCode: "")
        for target in Harness.allCases where targets.isEmpty ? target == .cursor : targets.contains(target) {
            let result = try shell.run(
                executable: "/usr/bin/curl", arguments: curlArguments(target),
                environment: [:], standardInput: nil
            )
            tunnel = vpsTunnel(status: result.status, httpCode: result.stdout)
            tunnel.detail = "Проверка через прокси: " + target.probe + ". Любой HTTP-код подтверждает соединение."
            if tunnel.state == .failed {
                tunnel.status = target.rawValue + " — " + tunnel.status
                break
            }
        }
        return [enabled, reachable, direct, tunnel]
    }

    public static func curlArguments(_ target: Harness = .cursor) -> [String] {
        [
            "-sS", "-o", "/dev/null", "-w", "%{http_code}",
            "--max-time", "20",
            "-x", ProxyCanon.proxyURL,
            target.probe,
        ]
    }

    public static func proxyEnabled(launchctlStatus: Int32, output: String) -> Item {
        let running = launchctlStatus == 0 && output.contains("state = running")
        if running {
            return item("proxy", "Прокси включён", .ok, "агент запущен", proxyEnabledDetail)
        }
        return item("proxy", "Прокси включён", .failed, "агент не запущен", proxyEnabledDetail)
    }

    public static func proxyReachable(status: Int32) -> Item {
        if status == 0 {
            return item("reach", "Коннект до прокси", .ok, "порт отвечает", proxyReachableDetail)
        }
        return item("reach", "Коннект до прокси", .failed, "до порта не достучаться", proxyReachableDetail)
    }

    public static func vpsDirect(status: Int32) -> Item {
        if status == 0 {
            return item("direct", "Коннект до VPS из этой сети", .ok, "TCP 8443 открыт", vpsDirectDetail)
        }
        return item("direct", "Коннект до VPS из этой сети", .failed, "TCP 8443 не открывается", vpsDirectDetail)
    }

    public static func vpsTunnel(status: Int32, httpCode: String) -> Item {
        if TunnelProbe.reached(status: status, httpCode: httpCode) {
            return item("tunnel", "Коннект до VPS через туннель", .ok, "облако ответило через прокси", vpsTunnelDetail)
        }
        return item("tunnel", "Коннект до VPS через туннель", .failed, "туннель ответ не принёс", vpsTunnelDetail)
    }

    private static func item(_ id: String, _ title: String, _ state: State, _ status: String, _ detail: String) -> Item {
        Item(id: id, title: title, state: state, status: status, detail: detail)
    }

    static let proxyEnabledDetail = "LaunchAgent ru.local.cursor-singbox должен быть загружен, а процесс sing-box запущен. Без этого локального прокси нет, и приложениям некуда отдавать свой трафик. Поднимается кнопкой «Вжух и прокси»."
    static let proxyReachableDetail = "Открывается TCP к 127.0.0.1:18081. Сюда приложения отправляют запросы. Агент может числиться запущенным, пока порт ещё не слушает или слушает не loopback."
    static let vpsDirectDetail = "Прямое TCP с этого Mac на сохранённый адрес VPS, порт 8443, мимо локального прокси. Так видно, пускает ли текущая сеть пакет до сервера. Если включена Amnezia, её фильтр режет выход в обход туннеля, и проверка красная, хотя сам VPS жив."
    static let vpsTunnelDetail = "HTTPS-запрос к api2.cursor.sh идёт через http://127.0.0.1:18081. sing-box открывает VLESS+Reality до VPS:8443 и приносит ответ обратно. Успех — любой HTTP-код. Таймаут значит, что рукопожатие Reality не прошло: Cursor смотрит в локальный порт, но облако через туннель не открывается."
}
