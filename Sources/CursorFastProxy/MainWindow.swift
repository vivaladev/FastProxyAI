import AppKit
import CursorFastProxyCore
import SwiftUI
import UniformTypeIdentifiers

struct MainWindow: View {
    @StateObject private var model = AppModel()

    @State private var importing = false
    @State private var link = ""
    @State private var confirmReset = false
    @State private var removing = Set<Harness>()
    @State private var transport = Transport.reality
    @State private var confirmRotation = false
    @State private var choosing = false
    @State private var targets = Set<Harness>()

    private static let notes = AppResources.url(forResource: "CHANGELOG", withExtension: "md")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "CHANGELOG.md"

    var body: some View {
        ZStack {
            PixelTheme.paper.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("FastProxy").foregroundStyle(PixelTheme.text) + Text("AI").foregroundStyle(PixelTheme.green)
                    Spacer()
                    Text("v\(AppVersion.current)").font(.custom("Silkscreen", size: 16))
                        .padding(8).background(PixelTheme.field).foregroundStyle(PixelTheme.green)
                }
                .font(PixelTheme.title(24))
                HStack(spacing: 4) {
                    ForEach([PixelTheme.green, PixelTheme.sky, PixelTheme.orange, PixelTheme.red], id: \.self) { $0 }
                }.frame(height: 4)
                if model.showsLogs {
                    logs
                } else if model.showsDiagnostics {
                    diagnostics
                } else if model.showsSettings {
                    settings
                } else {
                    actions
                }
                Spacer(minLength: 0)
                Text(model.status)
                    .font(PixelTheme.body(10))
                    .foregroundStyle(model.failed ? PixelTheme.red : PixelTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if model.showsNyan {
                    NyanBar(floor: model.nyanFloor, ceil: model.nyanCeil)
                }
            }
            .padding(26)
            .disabled(model.showsRemoveConfirm)
            if model.showsRemoveConfirm {
                removeConfirm
            }
        }
        .frame(minWidth: 590, minHeight: 630)
        .alert("Удалить сервис и ключи на VPS?", isPresented: $confirmReset) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить только на VPS", role: .destructive) { model.resetServer() }
        } message: {
            Text("Сервер \(model.ip). Все устройства с этими ключами потеряют доступ через sing-box. Настройки Mac, SSH и Amnezia сохранятся. Для повторной установки нажми «Вжух и прокси».")
        }
        .sheet(isPresented: $importing) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Добавить исключения").font(PixelTheme.body(16).bold())
                Text("Домены из файла и их поддомены будут открываться напрямую. Новый список заменит предыдущий.")
                    .fixedSize(horizontal: false, vertical: true)
                TextField("Ссылка на файл .yaml на GitHub", text: $link).textFieldStyle(.roundedBorder)
                PixelActionButton(title: "Загрузить с GitHub", fill: PixelTheme.green, foreground: .black, kind: .proxy, disabled: link.isEmpty) {
                    importing = false
                    model.importRules(link: link)
                    link = ""
                }
                PixelActionButton(title: "Выбрать файл в Finder", fill: PixelTheme.sky, foreground: .black, kind: .log, disabled: false) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.yaml]
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        importing = false
                        model.importRules(file: url)
                    }
                }
                Button("Отмена") { importing = false }.keyboardShortcut(.cancelAction)
            }.padding(26).frame(width: 490).background(PixelTheme.paper).preferredColorScheme(.dark)
        }
        .sheet(isPresented: $choosing) {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Туннель", selection: $transport) {
                    Text(Transport.reality.rawValue).tag(Transport.reality)
                    Text(Transport.ssh.rawValue).tag(Transport.ssh)
                }.pickerStyle(.segmented)
                Text(transport == .ssh ? "Через SSH на порту 22. Сервис REALITY на VPS останется без изменений." : "Через sing-box на порту 8443. При подключении существующие ключи сохраняются.")
                    .font(PixelTheme.body(11)).fixedSize(horizontal: false, vertical: true)
                Text("Каким приложениям нужен прокси?").font(PixelTheme.body(16).bold())
                ForEach(Harness.allCases, id: \.self) { item in
                    Toggle(item.rawValue, isOn: Binding(get: { targets.contains(item) }, set: { on in
                        if on { targets.insert(item) } else { targets.remove(item) }
                    })).toggleStyle(.checkbox).tint(PixelTheme.green)
                }
                Text("Закрой Codex Desktop и Claude Desktop через ⌘Q до изменения настроек. Выбор действует и для CLI. После подключения запускай приложения как обычно.")
                    .font(PixelTheme.body(10)).foregroundStyle(PixelTheme.muted).fixedSize(horizontal: false, vertical: true)
                PixelActionButton(title: "Подключить", fill: PixelTheme.green, foreground: .black, kind: .proxy, disabled: targets.isEmpty) {
                    choosing = false
                    model.applyProxy(targets, transport: transport)
                }
                if transport == .reality {
                    Button("Перегенерировать ключи REALITY…") { confirmRotation = true }
                        .disabled(targets.isEmpty)
                        .alert("Заменить ключи REALITY на VPS?", isPresented: $confirmRotation) {
                            Button("Заменить и подключить", role: .destructive) {
                                choosing = false
                                model.applyProxy(targets, transport: .reality, rotate: true)
                            }
                            Button("Отмена", role: .cancel) {}
                        } message: {
                            Text("Старые ключи перестанут работать на всех устройствах, даже если проверка на этом Mac не пройдёт. На других Mac повтори обычное подключение.")
                        }
                }
                Button("Отмена") { choosing = false }.keyboardShortcut(.cancelAction)
            }.padding(26).frame(width: 490).font(PixelTheme.body(13)).background(PixelTheme.paper).preferredColorScheme(.dark)
        }
        .onAppear { model.loadSaved() }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            PixelActionButton(title: "Вжух и прокси", fill: PixelTheme.green, foreground: PixelTheme.ink, kind: .proxy, disabled: model.busy) {
                targets = model.active
                transport = model.currentTransport
                choosing = true
            }
            PixelActionButton(title: "Удалить настройки прокси", fill: PixelTheme.red, foreground: .white, kind: .trash, disabled: model.busy) {
                removing = []
                model.showRemoval()
            }
            PixelActionButton(title: "Добавить исключения", fill: PixelTheme.sky, foreground: .black, kind: .log, disabled: model.busy) {
                importing = true
            }
            PixelActionButton(title: "Настройки", fill: PixelTheme.orange, foreground: PixelTheme.ink, kind: .gear, disabled: model.busy) {
                model.showsDiagnostics = false
                model.showsSettings = true
            }
            PixelActionButton(title: "Диагностика", fill: PixelTheme.sky, foreground: PixelTheme.ink, kind: .diag, disabled: model.busy) {
                model.showsSettings = false
                model.showsDiagnostics = true
                model.runDiagnostics()
            }
            PixelActionButton(title: "Логи", fill: PixelTheme.gray, foreground: PixelTheme.ink, kind: .log, disabled: model.busy) {
                model.openLogs()
            }
        }
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Журнал команд").font(PixelTheme.body(15).bold()).foregroundStyle(PixelTheme.text)
            ScrollViewReader { reader in
                ScrollView {
                    Text(verbatim: model.logText)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(PixelTheme.text).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    Color.clear.frame(height: 1).id("end")
                }
                .background(PixelTheme.field)
                .onChange(of: model.logText, initial: true) { _, _ in reader.scrollTo("end", anchor: .bottom) }
            }
            HStack(spacing: 12) {
                PixelActionButton(title: "Обновить", fill: PixelTheme.sky, foreground: .black, kind: .log,
                                  disabled: model.busy, expands: false, showsGlyph: false) { model.openLogs() }
                PixelActionButton(title: "Назад", fill: PixelTheme.gray, foreground: .black, kind: .log,
                                  disabled: model.busy, expands: false, showsGlyph: false) {
                    model.showsLogs = false
                    model.status = "Готово к работе."
                    model.failed = false
                }
            }
        }
    }

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.busy {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small).colorScheme(.dark)
                    Text("Проверяю соединение…").font(PixelTheme.body(11)).foregroundStyle(PixelTheme.green)
                }.padding(.vertical, 6)
            }
            ForEach(model.diagnostics) { item in
                DiagnosticRow(item: item)
            }
            Text("Журнал проверки").font(PixelTheme.body(11).bold()).foregroundStyle(PixelTheme.green)
            ScrollViewReader { reader in
                ScrollView {
                    Text(verbatim: model.diagnosticLog)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(PixelTheme.text).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    Color.clear.frame(height: 1).id("last")
                }
                .frame(minHeight: 95, maxHeight: 170).background(PixelTheme.field)
                .onChange(of: model.diagnosticLog) { _, _ in reader.scrollTo("last", anchor: .bottom) }
            }
            HStack(spacing: 10) {
                PixelActionButton(
                    title: "Проверить",
                    fill: PixelTheme.sky,
                    foreground: PixelTheme.ink,
                    kind: .diag,
                    disabled: model.busy,
                    expands: false,
                    showsGlyph: false
                ) {
                    model.runDiagnostics()
                }
                PixelActionButton(
                    title: "Назад",
                    fill: PixelTheme.gray,
                    foreground: PixelTheme.ink,
                    kind: .log,
                    disabled: model.busy,
                    expands: false,
                    showsGlyph: false
                ) {
                    model.showsDiagnostics = false
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("IP сервера")
                .font(PixelTheme.body(10))
                .foregroundStyle(PixelTheme.muted)
            PixelField(text: $model.ip, secure: false)
            Text("Пользователь SSH")
                .font(PixelTheme.body(10))
                .foregroundStyle(PixelTheme.muted)
            PixelField(text: $model.user, secure: false)
            Text("Пароль")
                .font(PixelTheme.body(10))
                .foregroundStyle(PixelTheme.muted)
            PixelField(text: $model.password, secure: true)
            HStack(spacing: 10) {
                PixelActionButton(
                    title: "Сохранить",
                    fill: PixelTheme.green,
                    foreground: PixelTheme.ink,
                    kind: .proxy,
                    disabled: model.busy,
                    expands: false,
                    showsGlyph: false
                ) {
                    model.saveAndClose()
                }
                PixelActionButton(
                    title: "Назад",
                    fill: PixelTheme.gray,
                    foreground: PixelTheme.ink,
                    kind: .log,
                    disabled: model.busy,
                    expands: false,
                    showsGlyph: false
                ) {
                    model.showsSettings = false
                }
                Spacer(minLength: 0)
            }
            HStack {
                Text("Release Notes").font(PixelTheme.title(13)).foregroundStyle(PixelTheme.green)
                Spacer()
                PixelActionButton(title: model.update.map { "Установить " + $0.version } ?? "Проверить обновления",
                                  fill: PixelTheme.sky, foreground: .black, kind: .log, disabled: model.busy, expands: false, showsGlyph: false) {
                    if let release = model.update { model.install(release) } else { model.checkUpdate() }
                }
            }
            ScrollView {
                Text(Self.notes).font(PixelTheme.body(10)).foregroundStyle(PixelTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).textSelection(.enabled)
            }.frame(minHeight: 90, maxHeight: 160).background(PixelTheme.field)
        }
    }

    private var removeConfirm: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                let external = !model.inventory.external.isEmpty
                let all = removing == model.active && !external
                Text("Для каких приложений убрать прокси?")
                    .font(PixelTheme.body(14).bold()).foregroundStyle(PixelTheme.text)
                ForEach(Harness.allCases, id: \.self) { item in
                    HStack {
                        Toggle(item.rawValue, isOn: Binding(get: { removing.contains(item) }, set: { on in
                            if on { removing.insert(item) } else { removing.remove(item) }
                        })).toggleStyle(.checkbox).foregroundStyle(PixelTheme.text)
                            .disabled(!model.active.contains(item))
                        Spacer()
                        Text(model.inventory.description(item))
                            .font(PixelTheme.body(9))
                            .foregroundStyle(model.active.contains(item) ? PixelTheme.green : PixelTheme.muted)
                            .multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                }
                if external {
                    ForEach(Harness.allCases, id: \.self) { target in
                        if let source = model.inventory.externalDescription(target) {
                            Text("Вне FastProxyAI • " + target.rawValue + " • " + source)
                                .font(PixelTheme.body(9)).foregroundStyle(PixelTheme.orange)
                        }
                    }
                }
                Text(external ? "В сторонних файлах упомянут порт 18081. Это не означает активное подключение. При удалении на Mac туннель сохранится." :
                    (all ? "Туннель на Mac остановится. Удаление на VPS также сотрёт сервис и ключи на сервере." :
                        (removing.isEmpty ? "Отметь приложения для отключения." : "Для остальных приложений туннель продолжит работать.")))
                    .font(PixelTheme.body(10)).foregroundStyle(PixelTheme.muted).fixedSize(horizontal: false, vertical: true)
                PixelActionButton(title: model.active.isEmpty && !external ? "Удалить остатки туннеля" : "Удалить на Mac", fill: PixelTheme.red, foreground: .white, kind: .trash, disabled: !all && removing.isEmpty, showsGlyph: false) {
                    model.removeProxy(removing, alsoVPS: false)
                }
                if all {
                    PixelActionButton(title: "Удалить на Mac и VPS", fill: PixelTheme.ink, foreground: .white, kind: .trash, disabled: model.busy, showsGlyph: false) {
                        model.removeProxy(removing, alsoVPS: true)
                    }
                }
                PixelActionButton(title: "Удалить только на VPS…", fill: PixelTheme.orange, foreground: .black, kind: .trash, disabled: model.busy || model.ip.isEmpty, showsGlyph: false) {
                    confirmReset = true
                }
                PixelActionButton(title: "Назад", fill: PixelTheme.gray, foreground: PixelTheme.ink, kind: .log, disabled: model.busy, showsGlyph: false) {
                    model.showsRemoveConfirm = false
                }
            }
            .padding(16)
            .background(PixelTheme.card)
            .overlay(Rectangle().stroke(PixelTheme.muted, lineWidth: 2))
            .padding(22)
        }
    }
}

struct DiagnosticRow: View {
    var item: NetworkDiagnostics.Item

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Rectangle()
                .fill(mark)
                .frame(width: 10, height: 10)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(PixelTheme.body(11))
                    .foregroundStyle(PixelTheme.text)
                Text(item.status)
                    .font(PixelTheme.body(10))
                    .foregroundStyle(PixelTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PixelTheme.field)
        .overlay(Rectangle().stroke(PixelTheme.muted, lineWidth: 2))
        .help(item.hover)
    }

    private var mark: Color {
        switch item.state {
        case .pending: return PixelTheme.gray
        case .ok: return PixelTheme.green
        case .failed: return PixelTheme.red
        }
    }
}

struct NyanBar: View {
    var floor: Double
    var ceil: Double
    @State private var shown = 0.0

    var body: some View {
        GeometryReader { geo in
            let cat = NyanArt.image
            let aspect = max((cat?.size.width ?? 2) / max(cat?.size.height ?? 1, 1), 1)
            let catH: CGFloat = 46
            let catW = min(catH * aspect, geo.size.width * 0.72)
            let travel = max(geo.size.width - catW, 1)
            ZStack(alignment: .bottomLeading) {
                Rectangle()
                    .fill(PixelTheme.field)
                    .frame(height: 6)
                if let cat {
                    Image(nsImage: cat)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: catW, height: catH)
                        .offset(x: travel * shown, y: -8)
                }
            }
        }
        .frame(height: 58)
        .onChange(of: floor) { _, newValue in
            if newValue < shown { shown = newValue }
        }
        .task(id: floor) {
            let cap = floor >= 1 ? 1 : max(floor, ceil - 0.012)
            while !Task.isCancelled && shown < cap - 0.001 {
                try? await Task.sleep(for: .milliseconds(70))
                let step = max(0.004, (cap - shown) * 0.12)
                shown = min(shown + step, cap)
            }
        }
    }
}

enum NyanArt {
    static let image: NSImage? = {
        guard let url = AppResources.url(forResource: "nyan", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()
}

struct PixelField: View {
    @Binding var text: String
    var secure: Bool

    var body: some View {
        Group {
            if secure {
                SecureField("", text: $text)
            } else {
                TextField("", text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(PixelTheme.body(12))
        .foregroundStyle(PixelTheme.text)
        .padding(8)
        .background(PixelTheme.field)
        .overlay(Rectangle().stroke(PixelTheme.muted, lineWidth: 2))
    }
}
