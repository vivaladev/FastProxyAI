import Foundation

final class MaterialBox {
    var material: RealityPublic?
}

public struct ProxyWorkflow {
    public var paths: AppPaths
    public var shell: Shell
    public var binaryExists: (String) -> Bool
    public var uid: Int
    public var now: () -> Date
    public var timeZone: TimeZone

    public init(
        paths: AppPaths,
        shell: Shell,
        binaryExists: @escaping (String) -> Bool,
        uid: Int,
        now: @escaping () -> Date = Date.init,
        timeZone: TimeZone = .current
    ) {
        self.paths = paths
        self.shell = shell
        self.binaryExists = binaryExists
        self.uid = uid
        self.now = now
        self.timeZone = timeZone
    }

    public func saveCredentials(_ credentials: ZshrcSettings.Credentials) throws {
        let secrets = credentials.secrets
        do {
            try ZshrcSettings.validate(credentials)
            let existing = try TextFiles.read(paths.zshrc) ?? ""
            let updated = try ZshrcSettings.upsert(existing, credentials: credentials)
            try TextFiles.write(paths.zshrc, updated, permissions: nil)
            try log("zsh -c 'source ~/.zshrc'", secrets: secrets)
            let result = try shell.run(
                executable: "/bin/zsh",
                arguments: [
                    "-c",
                    "source \"$1\"; printf '%s\\n' \"$CURSOR_FAST_PROXY_IP\" \"$CURSOR_FAST_PROXY_USER\" \"$CURSOR_FAST_PROXY_PASS\"",
                    "cursor-fast-proxy",
                    paths.zshrc.path,
                ],
                environment: [:],
                standardInput: nil
            )
            if result.status != 0 {
                throw WorkflowError(step: "настройки", message: trimmed(result.stderr))
            }
            var lines = result.stdout.components(separatedBy: "\n")
            if lines.last?.isEmpty == true { lines.removeLast() }
            guard lines.count >= 3 else {
                throw WorkflowError(step: "настройки", message: "source не подхватил CURSOR_FAST_PROXY_IP, CURSOR_FAST_PROXY_USER, CURSOR_FAST_PROXY_PASS")
            }
            let tail = Array(lines.suffix(3))
            guard tail[0] == credentials.ip, tail[1] == credentials.user, tail[2] == credentials.password else {
                throw WorkflowError(step: "настройки", message: "source не подхватил CURSOR_FAST_PROXY_IP, CURSOR_FAST_PROXY_USER, CURSOR_FAST_PROXY_PASS")
            }
        } catch {
            throw record(error, fallbackStep: "настройки", secrets: secrets)
        }
    }

    public func apply(credentials: ZshrcSettings.Credentials, singBox: String, brew: String?, sshpass: String, script: String, targets: Set<Harness> = [.cursor]) throws {
        let secrets = credentials.secrets
        do {
            guard !targets.isEmpty else { throw WorkflowError(step: "выбор", message: "Выбери приложение") }
            _ = try settingsChanges(targets, rules: Exclusions.load(paths))
            let box = MaterialBox()
            try StepRunner.runWeighted([
                ("настройки", 6, { try ZshrcSettings.validate(credentials) }),
                ("sing-box", 8, { try self.ensureTool(name: "sing-box", path: singBox, brew: brew, formula: "sing-box", secrets: secrets) }),
                ("sshpass", 8, { try self.ensureTool(name: "sshpass", path: sshpass, brew: brew, formula: "hudochenkov/sshpass/sshpass", secrets: secrets) }),
                ("ssh", 36, { box.material = try self.bootstrap(credentials: credentials, sshpass: sshpass, script: script) }),
                ("клиент", 8, { try self.writeClient(credentials: credentials, material: box.material) }),
                ("демон", 14, { try self.installAgent(singBox: singBox) }),
                ("проверка", 6, { try self.verifyListen(secrets: secrets) }),
                ("туннель", 8, { for target in Harness.allCases where targets.contains(target) { try self.verifyTunnel(target, secrets: secrets) } }),
                ("приложения", 6, { try self.configure(targets) }),
            ], progress: onProgress)
        } catch {
            throw record(error, fallbackStep: "прокси", secrets: secrets)
        }
    }

    public func remove() throws {
        try remove(remote: nil)
    }

    public func remove(remote: RemoteWipe?) throws {
        let secrets = remote?.credentials.secrets ?? [:]
        do {
            var steps: [(String, () throws -> Void)] = [
                ("приложения", { try self.configure([]) }),
                ("демон", { try self.removeAgent() }),
                ("клиент", { try self.removeClient() }),
            ]
            if let remote {
                steps.append(("vps", {
                    _ = try self.remoteBash(
                        step: "vps",
                        credentials: remote.credentials,
                        sshpass: remote.sshpass,
                        script: remote.script
                    )
                }))
            }
            try StepRunner.run(steps)
        } catch {
            throw record(error, fallbackStep: "удаление", secrets: secrets)
        }
    }

    func ensureTool(name: String, path: String, brew: String?, formula: String, secrets: [String: String]) throws {
        if binaryExists(path) { return }
        guard let brew else {
            throw WorkflowError(step: name, message: "Homebrew не найден. Установи его с https://brew.sh и повтори.")
        }
        let display = "\(brew) install \(formula)"
        _ = try run(step: name, executable: brew, arguments: ["install", formula], display: display, secrets: secrets)
        if !binaryExists(path) {
            throw WorkflowError(step: name, message: "\(name) не появился после brew install")
        }
    }

    func bootstrap(credentials: ZshrcSettings.Credentials, sshpass: String, script: String) throws -> RealityPublic {
        let result = try remoteBash(step: "ssh", credentials: credentials, sshpass: sshpass, script: script)
        return try SingBoxConfig.parseBootstrap(result.stdout)
    }

    func remoteBash(step: String, credentials: ZshrcSettings.Credentials, sshpass: String, script: String) throws -> ShellResult {
        let display = "sshpass -e ssh -o StrictHostKeyChecking=accept-new CURSOR_FAST_PROXY_USER@CURSOR_FAST_PROXY_IP bash -s"
        return try run(
            step: step,
            executable: sshpass,
            arguments: [
                "-e", "ssh",
                "-o", "StrictHostKeyChecking=accept-new",
                "-o", "PreferredAuthentications=password",
                "-o", "PubkeyAuthentication=no",
                "-o", "NumberOfPasswordPrompts=1",
                "-o", "ConnectTimeout=25",
                "\(credentials.user)@\(credentials.ip)",
                "bash", "-s",
            ],
            environment: [
                "SSHPASS": credentials.password,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            ],
            standardInput: Data(script.utf8),
            display: display,
            secrets: credentials.secrets
        )
    }

    func writeClient(credentials: ZshrcSettings.Credentials, material: RealityPublic?) throws {
        guard let material else {
            throw WorkflowError(step: "клиент", message: "нет ключей с VPS")
        }
        let json = try SingBoxConfig.client(server: credentials.ip, material: material)
        try log("write \(paths.display(paths.clientConfig))", secrets: credentials.secrets)
        try TextFiles.write(paths.clientConfig, json, permissions: 0o600)
    }

    func installAgent(singBox: String) throws {
        let xml = LaunchAgentPlist.xml(singBoxPath: singBox, configPath: paths.clientConfig.path)
        try log("write \(paths.display(paths.launchAgent))", secrets: [:])
        try TextFiles.write(paths.launchAgent, xml, permissions: 0o644)
        try unloadAgent()
        try bootstrapAgent()
    }

    func unloadAgent() throws {
        let domain = "gui/\(uid)"
        let target = "\(domain)/\(ProxyCanon.label)"
        _ = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["bootout", target],
            display: "launchctl bootout \(target)",
            secrets: [:],
            allowFailure: true
        )
        _ = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["bootout", domain, paths.launchAgent.path],
            display: "launchctl bootout \(domain) \(paths.display(paths.launchAgent))",
            secrets: [:],
            allowFailure: true,
            record: false
        )
        for _ in 0..<15 {
            if try !serviceLoaded() { return }
            pause(0.2)
        }
    }

    func bootstrapAgent() throws {
        let domain = "gui/\(uid)"
        let first = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["bootstrap", domain, paths.launchAgent.path],
            display: "launchctl bootstrap \(domain) \(paths.display(paths.launchAgent))",
            secrets: [:],
            allowFailure: true
        )
        if first.status == 0 { return }
        if !Self.bootstrapBusy(first) {
            try requireStatus(first, step: "демон", secrets: [:])
        }
        try unloadAgent()
        _ = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["bootstrap", domain, paths.launchAgent.path],
            display: "launchctl bootstrap \(domain) \(paths.display(paths.launchAgent))",
            secrets: [:],
            allowFailure: false
        )
    }

    func serviceLoaded() throws -> Bool {
        let target = "gui/\(uid)/\(ProxyCanon.label)"
        let result = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["print", target],
            display: "launchctl print \(target)",
            secrets: [:],
            allowFailure: true,
            record: false
        )
        if result.status != 0 { return false }
        let text = result.stdout + result.stderr
        if text.contains("Could not find service") { return false }
        return text.contains("state =")
    }

    static func bootstrapBusy(_ result: ShellResult) -> Bool {
        if result.status == 5 { return true }
        let text = result.stdout + result.stderr
        return text.contains("Input/output error") || text.contains("service already loaded") || text.contains("Bootstrap failed")
    }

    func installCursorProxy(_ rules: Exclusions) throws {
        try rewrite(paths.cursorSettings, display: paths.display(paths.cursorSettings), create: true) { text in
            try CursorFiles.applySettings(text, rules: rules)
        }
        try rewrite(paths.cursorArgv, display: paths.display(paths.cursorArgv), create: true) { text in
            try CursorFiles.applyArgv(text, rules: rules)
        }
    }

    public var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    public var onProgress: (@Sendable (Double, Double) -> Void)?

    public struct RemoteWipe: Sendable {
        public var credentials: ZshrcSettings.Credentials
        public var sshpass: String
        public var script: String

        public init(credentials: ZshrcSettings.Credentials, sshpass: String, script: String) {
            self.credentials = credentials
            self.sshpass = sshpass
            self.script = script
        }
    }

    func verifyListen(secrets: [String: String]) throws {
        let port = ProxyCanon.listenPort
        var output = ""
        for attempt in 0..<20 {
            let result = try run(
                step: "проверка",
                executable: "/usr/sbin/lsof",
                arguments: ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN"],
                display: "lsof -nP -iTCP:\(port) -sTCP:LISTEN",
                secrets: secrets,
                allowFailure: true,
                record: attempt == 0
            )
            output = result.stdout
            if output.contains("127.0.0.1:\(port)") { break }
            if attempt < 19 { pause(0.5) }
        }
        if !output.contains("127.0.0.1:\(port)") {
            throw WorkflowError(step: "проверка", message: "порт \(port) не слушает 127.0.0.1")
        }
        if output.contains("0.0.0.0:\(port)") || output.contains("*:\(port)") || output.contains("[::]:\(port)") {
            throw WorkflowError(step: "проверка", message: "прокси слушает не только localhost")
        }
    }

    func verifyTunnel(_ target: Harness, secrets: [String: String]) throws {
        let result = try run(
            step: "туннель",
            executable: "/usr/bin/curl",
            arguments: NetworkDiagnostics.curlArguments(target),
            display: "curl -x \(ProxyCanon.proxyURL) --max-time 20 \(target.probe)",
            secrets: secrets,
            allowFailure: true
        )
        if TunnelProbe.reached(status: result.status, httpCode: result.stdout) {
            return
        }
        throw WorkflowError(
            step: "туннель",
            message: "порт 18081 слушает, но запрос через него до облака \(target.rawValue) не дошёл. Настройки приложений не меняю."
        )
    }

    func removeAgent() throws {
        let target = "gui/\(uid)/\(ProxyCanon.label)"
        _ = try run(
            step: "демон",
            executable: "/bin/launchctl",
            arguments: ["bootout", target],
            display: "launchctl bootout \(target)",
            secrets: [:],
            allowFailure: true
        )
        if FileManager.default.fileExists(atPath: paths.launchAgent.path) {
            try log("rm \(paths.display(paths.launchAgent))", secrets: [:])
            try FileManager.default.removeItem(at: paths.launchAgent)
        }
    }

    func removeClient() throws {
        guard FileManager.default.fileExists(atPath: paths.clientConfig.path) else { return }
        try log("rm \(paths.display(paths.clientConfig))", secrets: [:])
        try FileManager.default.removeItem(at: paths.clientConfig)
    }

    func removeCursorProxy() throws {
        if FileManager.default.fileExists(atPath: paths.cursorSettings.path) {
            try rewrite(paths.cursorSettings, display: paths.display(paths.cursorSettings), create: false) { text in
                try CursorFiles.removeSettings(text ?? "")
            }
        }
        if FileManager.default.fileExists(atPath: paths.cursorArgv.path) {
            try rewrite(paths.cursorArgv, display: paths.display(paths.cursorArgv), create: false) { text in
                try CursorFiles.removeArgv(text ?? "")
            }
        }
    }

    func rewrite(_ url: URL, display: String, create: Bool, transform: (String?) throws -> String) throws {
        let existing = try TextFiles.read(url)
        if existing == nil && !create { return }
        let updated = try transform(existing)
        try log("write \(display)", secrets: [:])
        try TextFiles.write(url, updated, permissions: nil)
    }

    func run(
        step: String,
        executable: String,
        arguments: [String],
        environment: [String: String] = [:],
        standardInput: Data? = nil,
        display: String,
        secrets: [String: String],
        allowFailure: Bool = false,
        record: Bool = true
    ) throws -> ShellResult {
        if record { try log(display, secrets: secrets) }
        let result: ShellResult
        do {
            result = try shell.run(
                executable: executable,
                arguments: arguments,
                environment: environment,
                standardInput: standardInput
            )
        } catch {
            throw WorkflowError(step: step, message: String(describing: error))
        }
        if !allowFailure {
            try requireStatus(result, step: step, secrets: secrets)
        }
        return result
    }

    func requireStatus(_ result: ShellResult, step: String, secrets: [String: String]) throws {
        if result.status == 0 { return }
        let detail = trimmed(result.stderr.isEmpty ? result.stdout : result.stderr)
        let message = detail.isEmpty ? "код \(result.status)" : detail
        throw WorkflowError(step: step, message: CommandLog.mask(message, secrets: secrets))
    }

    func log(_ command: String, secrets: [String: String]) throws {
        let line = CommandLog.commandLine(date: now(), command: command, secrets: secrets, timeZone: timeZone)
        try CommandLog.append(line, to: paths.commandLog)
    }

    func record(_ error: Error, fallbackStep: String, secrets: [String: String]) -> WorkflowError {
        let workflow: WorkflowError
        if let existing = error as? WorkflowError {
            workflow = WorkflowError(step: existing.step, message: CommandLog.mask(existing.message, secrets: secrets))
        } else {
            workflow = WorkflowError(step: fallbackStep, message: CommandLog.mask(ErrorText.describe(error), secrets: secrets))
        }
        let line = CommandLog.errorLine(
            date: now(),
            step: workflow.step,
            message: workflow.message,
            secrets: secrets,
            timeZone: timeZone
        )
        try? CommandLog.append(line, to: paths.commandLog)
        return workflow
    }

    func trimmed(_ text: String) -> String {
        let cut = text.count > 500 ? String(text.prefix(500)) : text
        return cut.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
