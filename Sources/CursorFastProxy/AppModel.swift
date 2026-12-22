import CursorFastProxyCore
import AppKit
import Foundation

final class NyanBridge: @unchecked Sendable {
    weak var model: AppModel?

    func update(_ floor: Double, _ ceil: Double) {
        let model = model
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                model?.nyanFloor = floor
                model?.nyanCeil = ceil
            }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    model?.nyanFloor = floor
                    model?.nyanCeil = ceil
                }
            }
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var ip = ""
    @Published var user = ""
    @Published var password = ""
    @Published var status = "Готово к работе."
    @Published var failed = false
    @Published var busy = false
    @Published var showsSettings = false
    @Published var showsDiagnostics = false
    @Published var diagnosticLog = ""
    @Published var diagnostics = NetworkDiagnostics.pending()
    @Published var showsRemoveConfirm = false
    @Published var showsNyan = false
    @Published var nyanFloor = 0.0
    @Published var nyanCeil = 0.0

    private let paths = AppPaths.currentHome

    @Published var active = Set<Harness>()
    @Published var update: Updater.Release?

    func checkUpdate() {
        runValue("Проверяю GitHub Releases…", { try Updater.latest() }) { release in
            self.update = release
            self.status = release == nil ? "Установлена последняя версия." : "Доступно обновление. После установки перезапусти приложение."
        }
    }

    func install(_ release: Updater.Release) {
        runValue("Скачиваю и проверяю обновление…", { try Updater.install(release) }) { _ in
            self.update = nil
            self.status = "Установлена версия " + release.version + ". Закрой FastProxyAI через ⌘Q и открой снова."
        }
    }

    func loadSaved() {
        active = (try? Harness.selected(paths)) ?? []
        let paths = paths
        runValue("Проверяю Связку ключей…", {
            try KeychainStore().loadMigrating(paths)
        }) { result in
            if let saved = result.0 {
                self.ip = saved.ip
                self.user = saved.user
                self.password = saved.password
            }
            self.status = result.1
                ? "Данные VPS перенесены в Связку ключей. Закрой старые сеансы терминала."
                : "Готово к работе."
        }
    }

    func saveAndClose() {
        let credentials = ZshrcSettings.Credentials(ip: ip, user: user, password: password)
        let paths = paths
        run("Сохраняю настройки...") {
            let store = KeychainStore()
            _ = try store.loadMigrating(paths)
            try store.save(credentials)
            return "Данные VPS сохранены в Связке ключей macOS."
        } success: {
            self.showsSettings = false
        }
    }

    var currentTransport: Transport { Transport.configured(paths.clientConfig) }

    func applyProxy(_ targets: Set<Harness>, transport: Transport, rotate: Bool = false) {
        let paths = paths
        let bridge = NyanBridge()
        bridge.model = self
        showsNyan = true
        nyanFloor = 0
        nyanCeil = 0.06
        run("Поднимаю прокси...", track: true) {
            guard let credentials = try KeychainStore().read() else {
                throw WorkflowError(step: "настройки", message: "сначала сохрани настройки")
            }
            guard let script = ToolPaths.bootstrapScript() else {
                throw WorkflowError(step: "ssh", message: "в приложении нет bootstrap-vps.sh")
            }
            let prefix = ToolPaths.brewPrefix()
            let brew = prefix.map { $0 + "/bin/brew" }
            let root = prefix ?? "/opt/homebrew"
            var workflow = Self.workflow(paths: paths)
            workflow.onProgress = { floor, ceil in
                bridge.update(floor, ceil)
            }
            try workflow.apply(
                credentials: credentials,
                singBox: root + "/bin/sing-box",
                brew: brew,
                sshpass: root + "/bin/sshpass",
                script: script,
                targets: targets, transport: transport, rotate: rotate
            )
            var tips = ["Прокси настроен (\(transport.rawValue))."]
            if targets.contains(.cursor) { tips.append("Закрой Cursor через ⌘Q и открой снова.") }
            if targets.contains(.codex) { tips.append("Открой Codex Desktop или перезапусти команду codex.") }
            if targets.contains(.claude) { tips.append("Открой Claude Desktop или перезапусти команду claude.") }
            return tips.joined(separator: " ")
        } success: {
            self.active = targets
        }
    }

    func importRules(file: URL? = nil, link: String = "") {
        let paths = paths
        run("Загружаю исключения…") {
            let yaml: String
            if let file {
                guard file.pathExtension == "yaml", (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 32768 else {
                    throw WorkflowError(step: "YAML", message: "Выбери файл .yaml до 32 КБ.")
                }
                yaml = try String(contentsOf: file, encoding: .utf8)
            } else {
                yaml = try Updater.yaml(link)
            }
            let count = try Self.workflow(paths: paths).importExclusions(yaml)
            return "Исключения сохранены (\(count)). Перезапусти приложения и открой новую вкладку терминала."
        }
    }

    @Published var inventory = ProxyInventory()

    func showRemoval() {
        let paths = paths
        runValue("Проверяю настройки приложений…", {
            try ProxyInventory.scan(paths)
        }) { snapshot in
            self.inventory = snapshot
            self.active = snapshot.managed
            self.status = "Показаны настройки прокси на этом Mac."
            self.showsRemoveConfirm = true
        }
    }

    func resetServer() {
        showsRemoveConfirm = false
        let paths = paths
        let expected = ip
        run("Удаляю сервис FastProxyAI на VPS…") {
            guard let credentials = try KeychainStore().read(), credentials.ip == expected else {
                throw WorkflowError(step: "VPS", message: "Проверь и сохрани адрес VPS в настройках.")
            }
            guard let script = ToolPaths.teardownScript() else {
                throw WorkflowError(step: "VPS", message: "В приложении нет teardown-vps.sh")
            }
            let sshpass = (ToolPaths.brewPrefix() ?? "/opt/homebrew") + "/bin/sshpass"
            try Self.workflow(paths: paths).resetServer(.init(credentials: credentials, sshpass: sshpass, script: script))
            return "Сервис и ключи удалены с VPS. Нажми «Вжух и прокси», чтобы создать новый туннель."
        }
    }

    func removeProxy(_ targets: Set<Harness>, alsoVPS: Bool) {
        let remaining = active.subtracting(targets)
        showsRemoveConfirm = false
        let paths = paths
        run(alsoVPS ? "Удаляю прокси на Mac и на VPS..." : "Удаляю прокси...") {
            let workflow = Self.workflow(paths: paths)
            if alsoVPS {
                guard let credentials = try KeychainStore().read() else {
                    throw WorkflowError(step: "vps", message: "сначала сохрани настройки")
                }
                guard let script = ToolPaths.teardownScript() else {
                    throw WorkflowError(step: "vps", message: "в приложении нет teardown-vps.sh")
                }
                let prefix = ToolPaths.brewPrefix()
                let root = prefix ?? "/opt/homebrew"
                try workflow.remove(targets: targets, remote: ProxyWorkflow.RemoteWipe(
                    credentials: credentials,
                    sshpass: root + "/bin/sshpass",
                    script: script
                ))
                return "Прокси снят на Mac и на VPS. AmneziaWG не менялся. Перезапусти приложения и терминал."
            }
            try workflow.remove(targets: targets)
            let actual = try ProxyInventory.scan(paths)
            if !actual.external.isEmpty {
                return "Настройки FastProxyAI удалены для выбранных приложений. Туннель сохранён для внешних настроек."
            }
            if !remaining.isEmpty { return "Выбранные приложения отключены. Туннель продолжает работать для остальных. Перезапусти приложения и терминал." }
            return "Прокси снят. Перезапусти приложения и терминал."
        } success: {
            self.active = remaining
        }
    }

    @Published var showsLogs = false
    @Published var logText = ""

    func runDiagnostics() {
        diagnostics = NetworkDiagnostics.pending()
        diagnosticLog = ""
        let config = paths.clientConfig
        let logLine: @Sendable (String) -> Void = { [weak self] line in
            DispatchQueue.main.async { [weak self] in self?.diagnosticLog += line + "\n" }
        }
        let host = ip
        let targets = active
        let uid = Int(getuid())
        runValue("Проверяю сеть...") {
            let data = try? Data(contentsOf: config)
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let clientHost = (json?["outbounds"] as? [[String: Any]])?.first?["server"] as? String
            if clientHost == nil { logLine("Конфигурация клиента sing-box не найдена или не читается.") }
            return try NetworkDiagnostics.collect(shell: ProcessShell(), uid: uid, vpsHost: host,
                                                  targets: targets, clientHost: clientHost, transport: Transport.configured(config), log: logLine)
        } success: { report in
            self.diagnostics = report
            self.status = "Диагностика готова."
            self.showsDiagnostics = true
        }
    }

    func openLogs() {
        let url = paths.commandLog
        showsLogs = true
        runValue("Читаю журнал…", {
            try CommandLog.tail(url)
        }) { text in
            self.logText = text
            self.status = "Последние 300 строк • новые записи внизу"
        }
    }

    private nonisolated static func workflow(paths: AppPaths) -> ProxyWorkflow {
        var workflow = ProxyWorkflow(
            paths: paths,
            shell: ProcessShell(),
            binaryExists: { FileManager.default.isExecutableFile(atPath: $0) },
            uid: Int(getuid())
        )
        workflow.desktopRunning = { target in
            let id = target == .codex ? "com.openai.codex" : "com.anthropic.claudefordesktop"
            return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        }
        return workflow
    }

    private func run(
        _ start: String,
        track: Bool = false,
        _ body: @escaping @Sendable () throws -> String,
        success: (@MainActor () -> Void)? = nil
    ) {
        runValue(start, track: track, body) { message in
            self.status = message
            success?()
        }
    }

    private func runValue<T: Sendable>(
        _ start: String,
        track: Bool = false,
        _ body: @escaping @Sendable () throws -> T,
        success: (@MainActor (T) -> Void)? = nil
    ) {
        guard !busy else { return }
        busy = true
        failed = false
        status = start
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> StepOutcome<T> in
                do {
                    return .success(try body())
                } catch let error as WorkflowError {
                    return .failure("Ошибка на шаге «\(error.step)»: \(error.message)")
                } catch {
                    return .failure("Ошибка: \(ErrorText.describe(error))")
                }
            }.value
            switch outcome {
            case .success(let value):
                failed = false
                if track {
                    nyanFloor = 1
                    nyanCeil = 1
                    try? await Task.sleep(for: .milliseconds(500))
                    showsNyan = false
                }
                success?(value)
            case .failure(let message):
                status = message
                failed = true
                if track { showsNyan = false }
            }
            busy = false
        }
    }
}

private enum StepOutcome<T: Sendable>: Sendable {
    case success(T)
    case failure(String)
}
