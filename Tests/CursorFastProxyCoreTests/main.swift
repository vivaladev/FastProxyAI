import CursorFastProxyCore
import Foundation

enum Check {
    static var failed = 0

    static func expect(_ condition: Bool, _ message: String) {
        if !condition {
            failed += 1
            fputs("FAIL \(message)\n", stderr)
        }
    }

    static func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
        expect(actual == expected, "\(message): got \(actual)")
    }

    static func expectThrows(_ message: String, _ body: () throws -> Void) -> Error? {
        do {
            try body()
            expect(false, "\(message): не было ошибки")
            return nil
        } catch {
            return error
        }
    }
}

let zone = TimeZone(secondsFromGMT: 0)!
let stamp = Date(timeIntervalSince1970: 1_759_700_000)

func sample() -> ZshrcSettings.Credentials {
    ZshrcSettings.Credentials(ip: "203.0.113.10", user: "root", password: "hunter2")
}

func temporaryHome() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func jsonObject(_ text: String) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
}

func testMasksSecretsByName() {
    let secrets = sample().secrets
    let line = CommandLog.commandLine(
        date: stamp,
        command: "ssh root@203.0.113.10 with hunter2",
        secrets: secrets,
        timeZone: zone
    )
    Check.expect(line.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}-"#, options: .regularExpression) != nil, "формат даты")
    Check.expect(line.contains("CURSOR_FAST_PROXY_IP"), "маска ip")
    Check.expect(line.contains("CURSOR_FAST_PROXY_PASS"), "маска пароля")
    Check.expect(!line.contains("203.0.113.10"), "сырой ip не пишется")
    Check.expect(!line.contains("hunter2"), "сырой пароль не пишется")
    let error = CommandLog.errorLine(date: stamp, step: "ssh", message: "bad hunter2", secrets: secrets, timeZone: zone)
    Check.expect(error.contains("-ERROR ssh:"), "формат ошибки")
    Check.expect(!error.contains("hunter2"), "ошибка без пароля")
}

func testSettingsRoundTripKeepsUnrelatedKeys() {
    let original = """
    {
      // keep me
      "editor.fontSize": 14,
      "http.proxy": "socks5://127.0.0.1:10818"
    }
    """
    guard let applied = try? CursorFiles.applySettings(original) else {
        Check.expect(false, "apply settings")
        return
    }
    Check.expect(applied.contains("// keep me"), "комментарий сохранён")
    Check.expect(applied.contains("\"editor.fontSize\": 14"), "чужой ключ сохранён")
    Check.expect(applied.contains(ProxyCanon.proxyURL), "proxy url")
    Check.expect(applied.contains(".local"), "local в noProxy")
    Check.expect(applied.contains("\"cursor.general.disableHttp2\": true"), "disableHttp2")
    guard let removed = try? CursorFiles.removeSettings(applied) else {
        Check.expect(false, "remove settings")
        return
    }
    Check.expect(removed.contains("// keep me"), "комментарий после удаления")
    Check.expect(removed.contains("\"editor.fontSize\": 14"), "чужой ключ после удаления")
    Check.expect(!removed.contains("http.proxy"), "http.proxy вырезан")
    Check.expect(!removed.contains("http.noProxy"), "http.noProxy вырезан")
    Check.expect(!removed.contains("disableHttp2"), "disableHttp2 вырезан")
    Check.expect(!removed.contains("proxySupport"), "proxySupport вырезан")
}

func testArgvRoundTrip() {
    guard let applied = try? CursorFiles.applyArgv("{\n  \"crash-reporter-id\": \"abc\"\n}\n") else {
        Check.expect(false, "apply argv")
        return
    }
    guard let object = jsonObject(applied) else {
        Check.expect(false, "argv json: \(applied)")
        return
    }
    Check.expectEqual(object["proxy-server"] as? String, ProxyCanon.proxyURL, "proxy-server")
    Check.expectEqual(object["proxy-bypass-list"] as? String, ProxyCanon.bypassList, "bypass")
    Check.expect((object["proxy-bypass-list"] as? String)?.contains("*.local") == true, "local bypass")
    Check.expectEqual(object["crash-reporter-id"] as? String, "abc", "чужой ключ argv")
    guard let removed = try? CursorFiles.removeArgv(applied), let after = jsonObject(removed) else {
        Check.expect(false, "remove argv")
        return
    }
    Check.expect(after["proxy-server"] == nil, "proxy-server удалён")
    Check.expect(after["proxy-bypass-list"] == nil, "bypass удалён")
    Check.expectEqual(after["crash-reporter-id"] as? String, "abc", "чужой ключ argv остался")
}

func testClientConfigStaysOnLoopback() {
    let material = RealityPublic(uuid: "11111111-1111-4111-8111-111111111111", publicKey: "PUBLICKEY", shortId: "abcdef12")
    guard let text = try? SingBoxConfig.client(server: "203.0.113.10", material: material) else {
        Check.expect(false, "client json")
        return
    }
    Check.expect(text.contains("127.0.0.1"), "listen localhost")
    Check.expect(text.contains("18081"), "локальный порт")
    Check.expect(text.contains("8443"), "порт vps")
    Check.expect(text.contains("PUBLICKEY"), "public key")
    Check.expect(!text.contains("tun"), "без tun")
    let parsed = try? SingBoxConfig.parseBootstrap("noise\nUUID=\(material.uuid)\nPUBLIC_KEY=\(material.publicKey)\nSHORT_ID=\(material.shortId)\n")
    Check.expectEqual(parsed, material, "разбор ответа VPS")
    let dirty = try? SingBoxConfig.parseBootstrap("UUID=old\nUUID='11111111-1111-4111-8111-111111111111'\r\nPUBLIC_KEY=\"PUBLICKEY\"\nSHORT_ID=abcdef12\n")
    Check.expectEqual(dirty?.uuid, "11111111-1111-4111-8111-111111111111", "берётся последний uuid без кавычек")
    Check.expectEqual(dirty?.publicKey, "PUBLICKEY", "public key без кавычек")
}

func testPlistUsesAbsolutePaths() {
    let xml = LaunchAgentPlist.xml(singBoxPath: "/opt/homebrew/bin/sing-box", configPath: "/tmp/demo/cursor-egress/sing-box-client.json")
    Check.expect(xml.contains(ProxyCanon.label), "label")
    Check.expect(xml.contains("/opt/homebrew/bin/sing-box"), "бинарь")
    Check.expect(xml.contains("/tmp/demo/cursor-egress/sing-box-client.json"), "конфиг")
    Check.expect(xml.contains("<integer>10</integer>"), "throttle")
    Check.expect(!xml.contains("~/"), "launchd без тильды")
}

func testStepRunnerStopsOnFirstFailure() {
    var ranSecond = false
    let error = Check.expectThrows("остановка") {
        try StepRunner.run([
            ("one", { throw WorkflowError(step: "one", message: "boom") }),
            ("two", { ranSecond = true }),
        ])
    }
    let workflow = error as? WorkflowError
    Check.expectEqual(workflow?.step, "one", "шаг ошибки")
    Check.expectEqual(workflow?.message, "boom", "текст ошибки")
    Check.expect(!ranSecond, "второй шаг не запускался")
}

func testVersionMatchesFile() {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let version = (try? String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
    Check.expectEqual(version, AppVersion.current, "VERSION")
}

func testApplyThenRemoveOnTemporaryHome() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    try? Data("export PATH=/usr/bin\n".utf8).write(to: paths.zshrc)
    var scripts = [String]()
    let shell = FakeShell { executable, arguments, environment, input in
        if let curl = curlResult(executable) { return curl }
        if executable.contains("sshpass") {
            scripts.append(String(decoding: input ?? Data(), as: UTF8.self))
            Check.expectEqual(environment["SSHPASS"], "hunter2", "SSHPASS")
            Check.expect(!arguments.joined(separator: " ").contains("hunter2"), "пароль не в argv")
            return ShellResult(status: 0, stdout: "UUID=11111111-1111-4111-8111-111111111111\nPUBLIC_KEY=PUBLICKEY\nSHORT_ID=abcdef1234\n", stderr: "")
        }
        if executable.hasSuffix("lsof") {
            return ShellResult(status: 0, stdout: "sing-box 1 user 4u IPv4 TCP 127.0.0.1:18081 (LISTEN)\n", stderr: "")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    let workflow = ProxyWorkflow(
        paths: paths,
        shell: shell,
        binaryExists: { _ in true },
        uid: 501,
        now: { stamp },
        timeZone: zone
    )
    do {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: nil, sshpass: "/bin/sshpass",
                           script: "unused", transport: .ssh)
        let agent = try TextFiles.read(paths.launchAgent) ?? ""
        let config = try TextFiles.read(paths.clientConfig) ?? ""
        Check.expect(scripts.isEmpty && agent.contains("--ssh-socks"), "SSH не выполняет установку на сервере")
        Check.expect(!agent.contains("hunter2") && !config.contains("hunter2"), "пароль не сохранён")
        Check.expect(Transport.configured(paths.clientConfig) == .ssh && config.contains("18083") && config.contains("18081"), "локальный SOCKS")
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: nil, sshpass: "/bin/sshpass",
                           script: "rotate", rotate: true)
        Check.expect(scripts == ["FASTPROXY_ROTATE=1\nrotate"], "явная ротация")
        Check.expect(Transport.configured(paths.clientConfig) == .reality, "возврат REALITY")
        try workflow.apply(
            credentials: sample(),
            singBox: "/opt/homebrew/bin/sing-box",
            brew: "/opt/homebrew/bin/brew",
            sshpass: "/opt/homebrew/bin/sshpass",
            script: "echo remote"
        )
        Check.expect(scripts.last == "echo remote", "повторное подключение без ротации")
    } catch {
        Check.expect(false, "apply: \(error)")
        return
    }
    let codex = home.appendingPathComponent(".codex/.env")
    let claude = home.appendingPathComponent(".claude/settings.json")
    let support = home.appendingPathComponent("Library/Application Support")
    let profiles = ["Codex/Default", "Codex/Default/Partitions/codex-browser-app", "Codex/codex-browser-app", "Claude", "Claude/Partitions/main"].map {
        support.appendingPathComponent($0 + "/Preferences")
    }
    do {
        try TextFiles.write(codex, "OTHER=keep", permissions: 0o600)
        try TextFiles.write(claude, #"{"env":{"OTHER":"keep"},"theme":"dark"}"#, permissions: 0o600)
        let cli: Set<Harness> = [.claude, .codex]
        for url in profiles {
            try TextFiles.write(url, #"{"profile":{"keep":true},"other":[42]}"#, permissions: 0o600)
        }
        var running = workflow
        running.desktopRunning = { $0 == .codex }
        let calls = shell.commands.count
        _ = Check.expectThrows("открытый профиль") {
            try running.apply(credentials: sample(), singBox: "x", brew: nil, sshpass: "x", script: "x", targets: cli)
        }
        Check.expectEqual(shell.commands.count, calls, "проверка до SSH")
        let conflict = #"{"proxy":{"mode":"direct"}}"#
        try TextFiles.write(profiles[0], conflict, permissions: 0o600)
        _ = Check.expectThrows("чужой прокси") {
            try workflow.apply(credentials: sample(), singBox: "x", brew: nil, sshpass: "x", script: "x", targets: cli)
        }
        Check.expectEqual(try? TextFiles.read(profiles[0]), conflict, "чужой прокси сохранён")
        try TextFiles.write(profiles[0], #"{"profile":{"keep":true}}"#, permissions: 0o600)
        for selection in [cli, cli, [.codex], Set(Harness.allCases)] {
            try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: nil,
                               sshpass: "/bin/sshpass", script: "x", targets: selection)
            for url in profiles {
                let data = jsonObject(try TextFiles.read(url) ?? "")
                let proxy = data?["proxy"] as? [String: String]
                let target: Harness = url.path.contains("/Claude/") ? .claude : .codex
                Check.expectEqual(proxy?["server"], selection.contains(target) ? ProxyCanon.proxyURL : nil, "Desktop proxy")
                Check.expectEqual((data?["profile"] as? [String: Bool])?["keep"], true, "остальные параметры")
            }
            let dotenv = try TextFiles.read(codex) ?? ""
            Check.expectEqual(dotenv.components(separatedBy: "HTTPS_PROXY=" + ProxyCanon.proxyURL).count, 2, "Codex .env без повторов")
            let data = jsonObject(try TextFiles.read(claude) ?? "")
            let env = data?["env"] as? [String: String]
            Check.expectEqual(env?["OTHER"], "keep", "Claude сохранил окружение")
            Check.expectEqual(env?["HTTPS_PROXY"], selection.contains(.claude) ? ProxyCanon.proxyURL : nil, "Claude после перезапуска")
            let saved = try Harness.selected(paths)
            Check.expect(saved == selection, "выбор сохранён")
            let profile = try TextFiles.read(paths.zshrc) ?? ""
            Check.expectEqual(profile.components(separatedBy: "function codex ").count, 2, "один codex")
            Check.expect(profile.contains("function claude ") == selection.contains(.claude), "выбор Claude")
            Check.expect(!profile.contains("export HTTP_PROXY"), "нет общего прокси")
            let cursor = try TextFiles.read(paths.cursorSettings) ?? ""
            Check.expect(cursor.contains("http.proxy") == selection.contains(.cursor), "смена Cursor")
        }
        for endpoint in ["https://api.anthropic.com/", "https://api.openai.com/"] {
            Check.expect(shell.commands.contains { $0.1.last == endpoint }, "проверка облака")
        }
    } catch { Check.expect(false, "смена выбора: \(error)") }
    let client = (try? String(contentsOf: paths.clientConfig, encoding: .utf8)) ?? ""
    Check.expect(client.contains("203.0.113.10"), "клиент знает ip")
    Check.expect(!client.contains("hunter2"), "в клиенте нет пароля")
    let mode = (try? FileManager.default.attributesOfItem(atPath: paths.clientConfig.path)[.posixPermissions]) as? NSNumber
    Check.expectEqual(mode?.uint16Value, UInt16(0o600), "режим 600")
    let settings = jsonObject((try? String(contentsOf: paths.cursorSettings, encoding: .utf8)) ?? "")
    Check.expectEqual(settings?["http.proxy"] as? String, ProxyCanon.proxyURL, "settings proxy")
    Check.expect(((settings?["http.noProxy"] as? String) ?? "").contains(".local"), "settings local")
    let argv = jsonObject((try? String(contentsOf: paths.cursorArgv, encoding: .utf8)) ?? "")
    Check.expectEqual(argv?["proxy-server"] as? String, ProxyCanon.proxyURL, "argv proxy")
    Check.expect(FileManager.default.fileExists(atPath: paths.launchAgent.path), "plist создан")
    let log = (try? String(contentsOf: paths.commandLog, encoding: .utf8)) ?? ""
    Check.expect(!log.contains("hunter2"), "лог без пароля")
    Check.expect(!log.contains("203.0.113.10"), "лог без ip")
    Check.expect(log.contains("CURSOR_FAST_PROXY_IP"), "лог с именем ip")
    Check.expect(shell.commands.contains { $0.0.contains("launchctl") && $0.1.contains("bootstrap") }, "launchctl bootstrap")
    Check.expect(!shell.commands.contains { $0.1.contains("kickstart") }, "без kickstart -k")

    try? Data("{\n  \"editor.fontSize\": 14,\n  \"http.proxy\": \"http://127.0.0.1:18081\"\n}\n".utf8).write(to: paths.cursorSettings)
    do {
        let count = try workflow.importExclusions("exclude:\n  - google.com\n  - GOOGLE.com\n")
        Check.expectEqual(count, 1, "исключения без дублей")
        for url in [paths.cursorSettings, paths.cursorArgv, codex, claude, paths.zshrc] + profiles {
            let text = try TextFiles.read(url) ?? ""
            Check.expect(text.contains("google.com"), "исключения в " + url.lastPathComponent)
        }
        for bad in ["*", "a.com;echo", "http://example.org", "a.com'"] {
            Check.expect((try? Exclusions(yaml: "exclude:\n  - " + bad)) == nil, "неверный домен")
        }
        _ = try workflow.importExclusions("exclude:\n  - example.org\n")
        for url in [paths.cursorSettings, paths.cursorArgv, codex, claude, paths.zshrc] + profiles {
            let text = try TextFiles.read(url) ?? ""
            Check.expect(!text.contains("google.com") && text.contains("example.org"), "замена списка")
        }
        let before = shell.commands.count
        try workflow.remove(targets: [.codex, .claude])
        Check.expectEqual(before, shell.commands.count, "без остановки туннеля и SSH")
        for url in profiles {
            let data = jsonObject(try TextFiles.read(url) ?? "")
            Check.expect(data?["proxy"] == nil && data?["profile"] != nil, "восстановление Desktop")
        }
        let active = try Harness.selected(paths)
        Check.expect(active == [.cursor], "остался Cursor")
        Check.expect(FileManager.default.fileExists(atPath: paths.launchAgent.path), "демон сохранён")
        Check.expectEqual(try? TextFiles.read(codex), "OTHER=keep", "Codex отключён")
    } catch { Check.expect(false, "импорт или удаление: \(error)") }
    let sshBefore = shell.commands.filter { $0.0.contains("sshpass") }.count
    do { try workflow.remove(targets: [.cursor]) } catch {
        Check.expect(false, "remove: \(error)")
        return
    }
    Check.expect(!FileManager.default.fileExists(atPath: paths.clientConfig.path), "клиент удалён")
    Check.expect(!FileManager.default.fileExists(atPath: paths.launchAgent.path), "plist удалён")
    let stripped = (try? String(contentsOf: paths.cursorSettings, encoding: .utf8)) ?? ""
    Check.expect(stripped.contains("editor.fontSize"), "чужой ключ settings остался")
    Check.expect(!stripped.contains("http.proxy"), "proxy вырезан при удалении")
    let zshrc = (try? String(contentsOf: paths.zshrc, encoding: .utf8)) ?? ""
    Check.expectEqual(zshrc, "export PATH=/usr/bin\n", "zshrc не трогали")
    Check.expectEqual(try? TextFiles.read(codex), "OTHER=keep", "восстановление .env")
    let restored = jsonObject((try? TextFiles.read(claude)) ?? "")
    Check.expectEqual(restored?["env"] as? [String: String], ["OTHER": "keep"], "восстановление Claude")
    let journal = home.appendingPathComponent("test.log")
    try? TextFiles.write(journal, (1...310).map(String.init).joined(separator: "\n"), permissions: nil)
    let lines = (try? CommandLog.tail(journal))?.split(separator: "\n")
    Check.expect(lines?.count == 300 && lines?.first == "11" && lines?.last == "310", "последние записи журнала")
    let sshAfter = shell.commands.filter { $0.0.contains("sshpass") }.count
    Check.expectEqual(sshAfter, sshBefore, "локальное удаление не ходит на vps")
}

func testExternalProxyInventory() {
    let paths = AppPaths(home: temporaryHome())
    let shell = FakeShell { _, _, _, _ in ShellResult(status: 0, stdout: "", stderr: "") }
    let workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501)
    let script = paths.home.appendingPathComponent(".local/bin/codex")
    let scriptBody = "#!/bin/sh\nPROXY_URL='http://127.0.0.1:18081'\nexport HTTPS_PROXY=$PROXY_URL\n"
    do {
        try TextFiles.write(paths.zshrc, "export PATH=/bin\n\n# >>> FastProxyAI >>>\n# Cursor\n# <<< FastProxyAI <<<\n", permissions: nil)
        try TextFiles.write(script, scriptBody, permissions: 0o700)
        try TextFiles.write(paths.cursorSettings, CursorFiles.applySettings(nil), permissions: nil)
        try TextFiles.write(paths.clientConfig, "test", permissions: 0o600)
        try TextFiles.write(paths.launchAgent, "test", permissions: nil)
        let detected = try ProxyInventory.scan(paths)
        Check.expect(detected.managed == [.cursor] && detected.external == [.codex], "внешний Codex и Cursor")
        let wipe = ProxyWorkflow.RemoteWipe(credentials: sample(), sshpass: "sshpass", script: "test")
        _ = Check.expectThrows("защита VPS при внешнем скрипте") {
            try workflow.remove(targets: [.cursor], remote: wipe)
        }
        try workflow.remove(targets: [.cursor])
        let after = try ProxyInventory.scan(paths)
        Check.expect(after.managed.isEmpty && after.external == [.codex], "удалён только Cursor")
        Check.expectEqual(try? TextFiles.read(script), scriptBody, "внешний скрипт сохранён")
        Check.expectEqual(try? TextFiles.read(paths.clientConfig), "test", "конфигурация туннеля сохранена")
        Check.expectEqual(try? TextFiles.read(paths.launchAgent), "test", "агент сохранён")
        Check.expect(shell.commands.isEmpty, "не запускались SSH или launchctl")
        Check.expect(after.description(.codex).contains("Не настроено"), "скрипт не считается настройкой FastProxyAI")
        Check.expect(after.externalDescription(.codex)?.contains(".local/bin/codex") == true, "источник вынесен отдельно")
        try workflow.resetServer(wipe)
        Check.expect(shell.commands.count == 1 && shell.commands[0].0 == "sshpass", "серверный сброс вызывает только SSH")
        Check.expectEqual(try? TextFiles.read(paths.clientConfig), "test", "локальный клиент сохранён при сбросе VPS")
        Check.expectEqual(try? TextFiles.read(paths.launchAgent), "test", "локальный агент сохранён при сбросе VPS")
        Check.expectEqual(try? TextFiles.read(script), scriptBody, "скрипт сохранён при сбросе VPS")
        try TextFiles.write(script, "# http://127.0.0.1:18081\nexport HTTP_PROXY=http://127.0.0.1:180810", permissions: nil)
        try TextFiles.write(paths.cursorArgv, CursorFiles.applyArgv(nil), permissions: nil)
        let other = paths.home.appendingPathComponent("Library/Application Support/Claude/Preferences")
        let prefs = #"{"proxy":{"server":"http://127.0.0.1:18081","mode":"fixed_servers"}}"#
        try TextFiles.write(other, prefs, permissions: nil)
        let env = paths.home.appendingPathComponent(".codex/.env")
        try TextFiles.write(env, "HTTPS_PROXY=http://localhost:18081", permissions: nil)
        let manual = try ProxyInventory.scan(paths)
        Check.expect(manual.managed == [.cursor] && manual.external == [.codex,.claude], "распознавание без маркера zsh")
        try workflow.remove(targets: [.cursor])
        Check.expectEqual(try? TextFiles.read(other), prefs, "чужой профиль не меняется")
        try FileManager.default.removeItem(at: env)
        try FileManager.default.removeItem(at: other)
        let cleared = try ProxyInventory.scan(paths)
        Check.expect(cleared.external.isEmpty, "комментарий и другой порт не учитываются")
        try workflow.remove(targets: [])
        Check.expect(!FileManager.default.fileExists(atPath: paths.launchAgent.path), "после удаления внешней зависимости туннель можно остановить")
    } catch { Check.expect(false, "внешние настройки: \(error)") }
}

func testRemoveOnVpsSendsTeardownWithoutPassword() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    var sent = ""
    let shell = FakeShell { executable, arguments, environment, input in
        if executable.contains("sshpass") {
            Check.expectEqual(environment["SSHPASS"], "hunter2", "SSHPASS")
            Check.expect(!arguments.joined(separator: " ").contains("hunter2"), "пароль не в argv")
            sent = String(data: input ?? Data(), encoding: .utf8) ?? ""
            return ShellResult(status: 0, stdout: "", stderr: "")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    let workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    do {
        try workflow.remove(remote: ProxyWorkflow.RemoteWipe(
            credentials: sample(),
            sshpass: "/bin/sshpass",
            script: "rm -rf /etc/sing-box-cursor\n"
        ))
    } catch {
        Check.expect(false, "remove vps: \(error)")
        return
    }
    Check.expect(sent.contains("/etc/sing-box-cursor"), "на vps ушёл teardown")
    Check.expect(!sent.contains("hunter2"), "в скрипте нет пароля")
    let log = (try? String(contentsOf: paths.commandLog, encoding: .utf8)) ?? ""
    Check.expect(!log.contains("hunter2"), "лог удаления без пароля")
    Check.expect(log.contains("CURSOR_FAST_PROXY_IP"), "лог маскирует адрес")
}

func testApplyProgressReachesEnd() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    let shell = FakeShell { executable, _, _, _ in
        if let curl = curlResult(executable) { return curl }
        if executable.contains("sshpass") {
            return ShellResult(status: 0, stdout: "UUID=11111111-1111-4111-8111-111111111111\nPUBLIC_KEY=PUBLICKEY\nSHORT_ID=abcdef1234\n", stderr: "")
        }
        if executable.hasSuffix("lsof") {
            return ShellResult(status: 0, stdout: "TCP 127.0.0.1:18081 (LISTEN)\n", stderr: "")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    var workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    let marks = ProgressMarks()
    workflow.onProgress = { floor, ceil in
        marks.values.append(floor)
        Check.expect(ceil + 0.0001 >= floor, "потолок не ниже пола")
    }
    workflow.pause = { _ in }
    do {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: "/bin/brew", sshpass: "/bin/sshpass", script: "x")
    } catch {
        Check.expect(false, "progress apply: \(error)")
        return
    }
    Check.expectEqual(marks.values.first ?? -1, 0, "прогресс с нуля")
    Check.expectEqual(marks.values.last ?? -1, 1, "прогресс доходит до 100")
}

final class ProgressMarks: @unchecked Sendable {
    var values: [Double] = []
}

func testSshFailureStopsBeforeLaunchAgent() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    let shell = FakeShell { executable, _, _, _ in
        if executable.contains("sshpass") {
            return ShellResult(status: 255, stdout: "", stderr: "nope hunter2")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    let workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    let error = Check.expectThrows("ssh") {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: "/bin/brew", sshpass: "/bin/sshpass", script: "x")
    }
    Check.expectEqual((error as? WorkflowError)?.step, "ssh", "шаг ssh")
    Check.expect(!shell.commands.contains { $0.0.contains("launchctl") }, "launchctl не вызывался")
    Check.expect(!FileManager.default.fileExists(atPath: paths.clientConfig.path), "клиент не записан")
    let log = (try? String(contentsOf: paths.commandLog, encoding: .utf8)) ?? ""
    Check.expect(log.contains("ERROR ssh:"), "строка ошибки")
    Check.expect(!log.contains("hunter2"), "в ошибке нет пароля")
    Check.expect(log.contains("CURSOR_FAST_PROXY_PASS"), "пароль замаскирован")
}

func testMissingHomebrewStopsImmediately() {
    let home = temporaryHome()
    let shell = FakeShell { _, _, _, _ in
        Check.expect(false, "команд быть не должно")
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    let workflow = ProxyWorkflow(paths: AppPaths(home: home), shell: shell, binaryExists: { _ in false }, uid: 1, now: { stamp }, timeZone: zone)
    let error = Check.expectThrows("brew") {
        try workflow.apply(credentials: sample(), singBox: "/opt/homebrew/bin/sing-box", brew: nil, sshpass: "/opt/homebrew/bin/sshpass", script: "x")
    }
    Check.expectEqual((error as? WorkflowError)?.step, "sing-box", "шаг sing-box")
    Check.expect(((error as? WorkflowError)?.message ?? "").contains("brew.sh"), "подсказка Homebrew")
    Check.expect(shell.commands.isEmpty, "команд не было")
}

func testPortCheckWaitsUntilListen() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    try? Data("export PATH=/bin\n".utf8).write(to: paths.zshrc)
    var polls = 0
    let shell = FakeShell { executable, _, _, _ in
        if let curl = curlResult(executable) { return curl }
        if executable.contains("sshpass") {
            return ShellResult(status: 0, stdout: "UUID=11111111-1111-4111-8111-111111111111\nPUBLIC_KEY=PUBLICKEY\nSHORT_ID=abcdef1234\n", stderr: "")
        }
        if executable.hasSuffix("lsof") {
            polls += 1
            if polls < 3 {
                return ShellResult(status: 1, stdout: "", stderr: "")
            }
            return ShellResult(status: 0, stdout: "sing-box 1 user 4u IPv4 TCP 127.0.0.1:18081 (LISTEN)\n", stderr: "")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    var pauses = 0
    var workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    workflow.pause = { _ in pauses += 1 }
    do {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: "/bin/brew", sshpass: "/bin/sshpass", script: "x")
    } catch {
        Check.expect(false, "ожидание порта: \(error)")
        return
    }
    Check.expectEqual(polls, 3, "три опроса lsof")
    Check.expectEqual(pauses, 2, "две паузы")
    let log = (try? String(contentsOf: paths.commandLog, encoding: .utf8)) ?? ""
    Check.expectEqual(log.components(separatedBy: "lsof ").count, 2, "lsof в логе один раз")
}

func testBootstrapRetriesWhenServiceStillLoaded() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    var bootstraps = 0
    var prints = 0
    let shell = FakeShell { executable, arguments, _, _ in
        if let curl = curlResult(executable) { return curl }
        if executable.contains("sshpass") {
            return ShellResult(status: 0, stdout: "UUID=11111111-1111-4111-8111-111111111111\nPUBLIC_KEY=PUBLICKEY\nSHORT_ID=abcdef1234\n", stderr: "")
        }
        if executable.hasSuffix("lsof") {
            return ShellResult(status: 0, stdout: "TCP 127.0.0.1:18081 (LISTEN)\n", stderr: "")
        }
        if arguments.contains("print") {
            prints += 1
            if prints == 1 {
                return ShellResult(status: 0, stdout: "state = running\n", stderr: "")
            }
            return ShellResult(status: 3, stdout: "", stderr: "Could not find service")
        }
        if arguments.contains("bootstrap") {
            bootstraps += 1
            if bootstraps == 1 {
                return ShellResult(status: 5, stdout: "", stderr: "Bootstrap failed: 5: Input/output error\n")
            }
            return ShellResult(status: 0, stdout: "", stderr: "")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    var workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    workflow.pause = { _ in }
    do {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: "/bin/brew", sshpass: "/bin/sshpass", script: "x")
    } catch {
        Check.expect(false, "повтор bootstrap: \(error)")
        return
    }
    Check.expectEqual(bootstraps, 2, "bootstrap повторён после кода 5")
    Check.expect(prints >= 2, "ждали выгрузку сервиса")
}

final class MemoryStore: CredentialStore {
    var value: ZshrcSettings.Credentials?
    var discard = false
    func read() throws -> ZshrcSettings.Credentials? { value }
    func write(_ value: ZshrcSettings.Credentials) throws {
        if !discard { self.value = value }
    }
}

func testMigration() {
    let paths = AppPaths(home: temporaryHome())
    let store = MemoryStore()
    let before = "# profile\n"
    let after = "export PATH=/bin\n# >>> FastProxyAI >>>\n# Cursor\n# <<< FastProxyAI <<<"
    let legacy = before + """
    # >>> cursor-fast-proxy >>>
    export CURSOR_FAST_PROXY_IP='203.0.113.10'
    export CURSOR_FAST_PROXY_USER='root'
    export CURSOR_FAST_PROXY_PASS='new'\\''secret'
    # <<< cursor-fast-proxy <<<
    """ + "\n" + after
    do {
        try store.save(sample())
        Check.expect(!FileManager.default.fileExists(atPath: paths.zshrc.path), "нет записи в профиль")
        try TextFiles.write(paths.zshrc, legacy, permissions: 0o600)
        _ = Check.expectThrows("конфликт") { _ = try store.loadMigrating(paths) }
        Check.expectEqual(store.value, sample(), "сохранена существующая запись")
        store.value = nil
        store.discard = true
        _ = Check.expectThrows("запись не подтверждена") { _ = try store.loadMigrating(paths) }
        Check.expectEqual(try? TextFiles.read(paths.zshrc), legacy, "данные сохранены при ошибке")
        store.discard = false
        let result = try store.loadMigrating(paths)
        Check.expect(result.1 && result.0?.password == "new'secret", "перенос с кавычкой")
        Check.expectEqual(try? TextFiles.read(paths.zshrc), before + after, "прочие строки нетронуты")
        let repeated = try store.loadMigrating(paths)
        Check.expect(!repeated.1 && repeated.0 == result.0, "однократный перенос")
        try store.save(sample())
        Check.expectEqual(store.value, sample(), "обновление данных")
        let damaged = legacy.replacingOccurrences(of: ZshrcSettings.end, with: "# missing")
        try TextFiles.write(paths.zshrc, damaged, permissions: 0o600)
        _ = Check.expectThrows("оборванный блок") { _ = try store.loadMigrating(paths) }
        Check.expectEqual(try? TextFiles.read(paths.zshrc), damaged, "не трогать повреждённый блок")
    } catch { Check.expect(false, "перенос: \(error)") }
}

func testTunnelFailureLeavesCursorUntouched() {
    let home = temporaryHome()
    let paths = AppPaths(home: home)
    try? Data("export PATH=/bin\n".utf8).write(to: paths.zshrc)
    let shell = FakeShell { executable, _, _, _ in
        if executable.contains("sshpass") {
            return ShellResult(status: 0, stdout: "UUID=11111111-1111-4111-8111-111111111111\nPUBLIC_KEY=PUBLICKEY\nSHORT_ID=abcdef1234\n", stderr: "")
        }
        if executable.hasSuffix("lsof") {
            return ShellResult(status: 0, stdout: "TCP 127.0.0.1:18081 (LISTEN)\n", stderr: "")
        }
        if executable.hasSuffix("curl") {
            return ShellResult(status: 28, stdout: "000", stderr: "timeout")
        }
        return ShellResult(status: 0, stdout: "", stderr: "")
    }
    let workflow = ProxyWorkflow(paths: paths, shell: shell, binaryExists: { _ in true }, uid: 501, now: { stamp }, timeZone: zone)
    let error = Check.expectThrows("туннель") {
        try workflow.apply(credentials: sample(), singBox: "/bin/sing-box", brew: "/bin/brew", sshpass: "/bin/sshpass", script: "x")
    }
    Check.expectEqual((error as? WorkflowError)?.step, "туннель", "шаг туннель")
    let settings = (try? String(contentsOf: paths.cursorSettings, encoding: .utf8)) ?? ""
    Check.expect(!settings.contains("http.proxy"), "cursor не переключён на мёртвый туннель")
}

func testDiagnosticsReportsEachCheck() {
    let shell = FakeShell { executable, arguments, _, _ in
        if executable.hasSuffix("launchctl") {
            return ShellResult(status: 0, stdout: "state = running\n", stderr: "")
        }
        if executable.hasSuffix("nc"), arguments.contains("127.0.0.1") {
            return ShellResult(status: 0, stdout: "", stderr: "")
        }
        if executable.hasSuffix("nc") {
            return ShellResult(status: 1, stdout: "", stderr: "")
        }
        if executable.hasSuffix("curl") {
            return ShellResult(status: 0, stdout: "200", stderr: "")
        }
        return ShellResult(status: 1, stdout: "", stderr: "")
    }
    guard let report = try? NetworkDiagnostics.collect(shell: shell, uid: 501, vpsHost: "203.0.113.10") else {
        Check.expect(false, "диагностика")
        return
    }
    Check.expectEqual(report.count, 4, "четыре проверки")
    Check.expectEqual(report[0].state, .ok, "агент запущен")
    Check.expectEqual(report[1].state, .ok, "порт отвечает")
    Check.expectEqual(report[2].state, .failed, "прямой путь закрыт")
    Check.expectEqual(report[3].state, .ok, "туннель жив")
    Check.expect(report[2].hover.contains("Amnezia"), "описание прямого пути")
    Check.expect(report[3].detail.contains("api2.cursor.sh"), "описание туннеля")
    guard let missing = try? NetworkDiagnostics.collect(shell: shell, uid: 501, vpsHost: " ") else {
        Check.expect(false, "пустой ip")
        return
    }
    Check.expectEqual(missing[2].status, "в настройках нет ip", "нет адреса vps")
}

func testDiagnosticLog() {
    let probe = FakeShell { executable, args, _, _ in
        if executable.hasSuffix("route") { return ShellResult(status: 0, stdout: " interface: utun4\n", stderr: "") }
        if executable.hasSuffix("curl") {
            Check.expect(args.contains("--noproxy") && args.first == "-q", "без влияния окружения и curlrc")
            if args.last == "https://api.anthropic.com/" {
                return ShellResult(status: 28, stdout: "200/000", stderr: "private details")
            }
            return ShellResult(status: 0, stdout: "200/403", stderr: "")
        }
        return ShellResult(status: 0, stdout: "state = running", stderr: "")
    }
    var lines = [String]()
    let results = try? NetworkDiagnostics.collect(shell: probe, uid: 501, vpsHost: "203.0.113.10",
        targets: Set(Harness.allCases), clientHost: "203.0.113.11") { lines.append($0) }
    let ssh = try? NetworkDiagnostics.collect(shell: probe, uid: 501, vpsHost: "203.0.113.10", transport: .ssh)
    Check.expect(ssh?[2].status == "TCP 22 открыт", "диагностика SSH")
    let text = lines.joined(separator: "\n")
    Check.expect(results?.last?.state == .failed, "частичный отказ не скрыт")
    Check.expect(text.contains("utun4") && text.contains("разные адреса"), "маршрут и конфликт адресов")
    Check.expect(text.contains("curl 28") && text.contains("CONNECT 200") && text.contains("HTTP 403"), "этапы HTTP")
    Check.expect(text.contains("Codex") && text.contains("Claude") && text.contains("Cursor"), "проверены все приложения")
    Check.expect(!text.contains("203.0.113") && !text.contains("private details"), "без адреса VPS и сырого stderr")
}

func curlResult(_ executable: String) -> ShellResult? {
    guard executable.hasSuffix("curl") else { return nil }
    return ShellResult(status: 0, stdout: "200", stderr: "")
}

final class FakeShell: Shell {
    var commands: [(String, [String])] = []
    var handler: (String, [String], [String: String], Data?) throws -> ShellResult

    init(_ handler: @escaping (String, [String], [String: String], Data?) throws -> ShellResult) {
        self.handler = handler
    }

    func run(executable: String, arguments: [String], environment: [String: String], standardInput: Data?) throws -> ShellResult {
        commands.append((executable, arguments))
        return try handler(executable, arguments, environment, standardInput)
    }
}

testMasksSecretsByName()
testSettingsRoundTripKeepsUnrelatedKeys()
testArgvRoundTrip()
testClientConfigStaysOnLoopback()
testPlistUsesAbsolutePaths()
testStepRunnerStopsOnFirstFailure()
testVersionMatchesFile()
testExternalProxyInventory()
testApplyThenRemoveOnTemporaryHome()
testSshFailureStopsBeforeLaunchAgent()
testMissingHomebrewStopsImmediately()
testMigration()
testPortCheckWaitsUntilListen()
testBootstrapRetriesWhenServiceStillLoaded()
testRemoveOnVpsSendsTeardownWithoutPassword()
testApplyProgressReachesEnd()
testTunnelFailureLeavesCursorUntouched()
testDiagnosticLog()
testDiagnosticsReportsEachCheck()

if Check.failed > 0 {
    fputs("\(Check.failed) failed\n", stderr)
    exit(1)
}
print("ok")
