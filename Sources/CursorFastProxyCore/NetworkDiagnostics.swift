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
            item("proxy", "Локальный sing-box", .pending, "ещё не проверялось", proxyEnabledDetail),
            item("reach", "Локальный порт", .pending, "ещё не проверялось", proxyReachableDetail),
            item("direct", "TCP до VPS по текущему маршруту", .pending, "ещё не проверялось", vpsDirectDetail),
            item("tunnel", "HTTPS через прокси", .pending, "ещё не проверялось", vpsTunnelDetail),
        ]
    }

    public static func collect(shell: Shell, uid: Int, vpsHost: String,
                               targets: Set<Harness> = [.cursor], clientHost: String? = nil, transport: Transport = .reality,
                               log: (String) -> Void = { _ in }) throws -> [Item] {
        let start = Date()
        func emit(_ message: String) {
            log(String(format: "[+%.1f с] ", Date().timeIntervalSince(start)) + message)
        }
        func run(_ executable: String, _ arguments: [String]) -> ShellResult {
            do {
                return try shell.run(executable: executable, arguments: arguments, environment: [:], standardInput: nil)
            } catch {
                emit("Не удалось запустить " + URL(fileURLWithPath: executable).lastPathComponent)
                return ShellResult(status: -1, stdout: "", stderr: "")
            }
        }
        emit("Режим • " + transport.rawValue)
        let launch = run("/bin/launchctl", ["print", "gui/\(uid)/\(ProxyCanon.label)"])
        let enabled = proxyEnabled(launchctlStatus: launch.status, output: launch.stdout + launch.stderr)
        emit("launchctl • " + enabled.status)
        let local = run("/usr/bin/nc", ["-z", "-G", "3", ProxyCanon.listenHost, String(ProxyCanon.listenPort)])
        let reachable = proxyReachable(status: local.status)
        emit("TCP 127.0.0.1:18081 • " + reachable.status)
        let host = vpsHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let direct: Item
        if host.isEmpty || host.hasPrefix("-") || host.contains(where: \.isWhitespace) {
            direct = item("direct", "TCP до VPS по текущему маршруту", .failed, "в настройках нет ip", vpsDirectDetail)
        } else {
            if transport == .reality, let clientHost, clientHost != host {
                emit("Внимание! В настройках VPS и конфиге sing-box разные адреса. Повтори «Вжух и прокси».")
            }
            let route = run("/sbin/route", ["-n", "get", host])
            if let line = route.stdout.components(separatedBy: "\n").first(where: { $0.contains("interface:") }),
               let device = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces),
               device.range(of: #"^(utun|en|ppp|ipsec|bridge)[0-9]+$"#, options: .regularExpression) != nil {
                emit("Маршрут к VPS • " + device + (device.hasPrefix("utun") ? " (туннель VPN)" : ""))
            }
            let remote = run("/usr/bin/nc", ["-z", "-G", "5", host, String(transport.port)])
            direct = vpsDirect(status: remote.status, transport: transport)
        }
        emit("VPS • " + direct.status)
        if targets.isEmpty { emit("Нет выбранных приложений. Cursor используется для контрольного запроса.") }
        var failed: [String] = []
        var details = [String]()
        for target in Harness.allCases where targets.isEmpty ? target == .cursor : targets.contains(target) {
            emit("Через sing-box → " + target.probe)
            var args = curlArguments(target)
            if let index = args.firstIndex(of: "%{http_code}") { args[index] = "%{http_connect}/%{http_code}" }
            let response = run("/usr/bin/curl", args)
            let fields = response.stdout.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "/")
            let code = fields.last ?? ""
            let reached = TunnelProbe.reached(status: response.status, httpCode: code)
            let connect = fields.count == 2 ? Int(fields[0]) : nil
            let prefix = connect.map { "CONNECT \($0) • " } ?? ""
            let message = reached ? "HTTP \(Int(code) ?? 0)" : "curl \(response.status) • " + failure(response.status)
            emit(target.rawValue + " • " + prefix + message)
            details.append(target.probe + " • " + message)
            if !reached { failed.append(target.rawValue) }
        }
        let tunnel = item("tunnel", targets.isEmpty ? "Контрольный HTTPS-запрос" : "HTTPS через прокси", failed.isEmpty ? .ok : .failed,
                          failed.isEmpty ? "Получен HTTP-ответ" : "Нет ответа от " + failed.joined(separator: ", "),
                          details.joined(separator: "\n"))
        if failed.isEmpty {
            emit("Получен HTTP-ответ. Код 4xx/5xx подтверждает доступность сервера, но не успех запроса к API.")
        } else if direct.state == .ok {
            emit("TCP \(transport.port) открыт, но HTTPS не прошёл. Проверь журнал sing-box и маршрут к VPS.")
        }
        emit("Проверка завершена.")
        return [enabled, reachable, direct, tunnel]
    }

    private static func failure(_ status: Int32) -> String {
        switch status {
        case 5, 6: return "не удалось определить адрес"
        case 7: return "нет подключения к локальному прокси"
        case 28: return "истекло время ожидания"
        case 35: return "ошибка TLS или обрыв туннеля"
        case 52: return "пустой ответ"
        case 56: return "соединение прервано"
        case 60: return "ошибка сертификата TLS"
        case 0: return "нет HTTP-кода"
        default: return "запрос не выполнен"
        }
    }

    public static func curlArguments(_ target: Harness = .cursor) -> [String] {
        [
            "-q", "--noproxy", "", "-sS", "-o", "/dev/null", "-w", "%{http_code}",
            "--max-time", "20",
            "-x", ProxyCanon.proxyURL,
            target.probe,
        ]
    }

    public static func proxyEnabled(launchctlStatus: Int32, output: String) -> Item {
        let running = launchctlStatus == 0 && output.contains("state = running")
        if running {
            return item("proxy", "Локальный sing-box", .ok, "агент запущен", proxyEnabledDetail)
        }
        return item("proxy", "Локальный sing-box", .failed, "агент не запущен", proxyEnabledDetail)
    }

    public static func proxyReachable(status: Int32) -> Item {
        if status == 0 {
            return item("reach", "Локальный порт", .ok, "порт отвечает", proxyReachableDetail)
        }
        return item("reach", "Локальный порт", .failed, "до порта не достучаться", proxyReachableDetail)
    }

    public static func vpsDirect(status: Int32, transport: Transport = .reality) -> Item {
        if status == 0 {
            return item("direct", "TCP до VPS по текущему маршруту", .ok, "TCP \(transport.port) открыт", vpsDirectDetail)
        }
        return item("direct", "TCP до VPS по текущему маршруту", .failed, "TCP \(transport.port) не открывается", vpsDirectDetail)
    }

    public static func vpsTunnel(status: Int32, httpCode: String) -> Item {
        if TunnelProbe.reached(status: status, httpCode: httpCode) {
            return item("tunnel", "HTTPS через прокси", .ok, "облако ответило через прокси", vpsTunnelDetail)
        }
        return item("tunnel", "HTTPS через прокси", .failed, "туннель ответ не принёс", vpsTunnelDetail)
    }

    private static func item(_ id: String, _ title: String, _ state: State, _ status: String, _ detail: String) -> Item {
        Item(id: id, title: title, state: state, status: status, detail: detail)
    }

    static let proxyEnabledDetail = "LaunchAgent ru.local.cursor-singbox должен быть загружен, а процесс sing-box запущен. Без этого локального прокси нет, и приложениям некуда отдавать свой трафик. Поднимается кнопкой «Вжух и прокси»."
    static let proxyReachableDetail = "Открывается TCP к 127.0.0.1:18081. Сюда приложения отправляют запросы. Агент может числиться запущенным, пока порт ещё не слушает или слушает не loopback."
    static let vpsDirectDetail = "Проверяется TCP по текущему маршруту macOS. Маршрут может идти через рабочий VPN или Amnezia. Открытый порт не подтверждает работу туннеля."
    static let vpsTunnelDetail = "HTTPS-запрос через локальный прокси к API выбранного приложения."
}
