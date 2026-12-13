import AppKit
import SwiftUI

/// Side effects are isolated so settings can be exercised without reading user secrets.
struct ReviewConnections {
    var lookup: (Bool) -> ResumeKey.Lookup = ResumeKey.lookup
    var storeKey: (String) -> Bool = ResumeKey.store
    var removeKey: () -> Bool = ResumeKey.remove
    var test: (String) async throws -> Void = ResumeCloud.test
    var currentInvite: () -> TrialAccess? = { TrialAccess.current }
    var install: (TrialAccess) throws -> Void = { try $0.install() }
}

@MainActor
final class ResumeSettings: NSObject, ObservableObject, NSWindowDelegate {
    enum KeyState { case locked, missing, ready, replacing, removing }

    private static var active: ResumeSettings?
    private let resume: Resume
    private let connections: ReviewConnections
    private var window: NSPanel?
    private var verification: Task<Void, Never>?
    private var pendingInvitation: TrialAccess?
    private var storedState: KeyState = .missing

    @Published private(set) var selected: CloudMode
    @Published var encourage: Bool
    @Published private(set) var keyState: KeyState = .missing
    @Published private var displayedInvite: TrialAccess?
    var trialHost: String? { displayedInvite?.endpoint.absoluteString }
    var usingPersonalKey: Bool { resume.mode == .personal }
    @Published private(set) var testing = false
    @Published private(set) var status = ""
    @Published private(set) var failed = false
    @Published var enteredKey = ""
    @Published var showHelp = false
    weak var editor: ResumeKeyField?

    init(_ resume: Resume, connections: ReviewConnections = ReviewConnections()) {
        self.resume = resume
        self.connections = connections
        selected = resume.mode
        encourage = resume.encouragement
        super.init()
        select(selected)
    }

    static func show(_ store: Store) {
        NSApp.activate(ignoringOtherApps: true)
        if let active {
            active.window?.makeKeyAndOrderFront(nil)
            return
        }
        let settings = ResumeSettings(store.resume)
        active = settings
        settings.makePanel().makeKeyAndOrderFront(nil)
    }

    func makePanel() -> NSPanel {
        let panel = PreferencesPanel(contentRect: NSRect(x: 0, y: 0, width: 450, height: 410),
                                     styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.title = "工作回顾"
        panel.setAccessibilityLabel(panel.title)
        panel.delegate = self
        window = panel
        let host = NSHostingView(rootView: ReviewPreferences(model: self))
        host.sizingOptions = []
        panel.contentView = host
        panel.center()
        return panel
    }

    func fit(_ height: CGFloat) {
        guard let window, height > 0, height.isFinite else { return }
        var frame = window.frame
        let height = ceil(height)
        guard frame.height != height else { return }
        frame.origin.y += frame.height - height
        frame.size.height = height
        if let screen = window.screen?.visibleFrame {
            frame.origin.y = max(screen.minY, min(frame.origin.y, screen.maxY - frame.height))
        }
        window.setFrame(frame, display: true)
        window.invalidateShadow()
    }

    func windowWillClose(_ notification: Notification) {
        cancelVerification()
        window = nil
        if Self.active === self { Self.active = nil }
    }

    func cancel() {
        cancelVerification()
        window?.close()
    }

    private func cancelVerification() {
        verification?.cancel()
        verification = nil
        enteredKey = ""
        pendingInvitation = nil
    }

    private func message(_ text: String = "", error: Bool = false) {
        failed = error
        status = text.replacingOccurrences(of: "。", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func select(_ mode: CloudMode) {
        guard !testing else { return }
        selected = mode
        enteredKey = ""
        pendingInvitation = nil
        message(mode == resume.mode ? resume.cloudNotice : "", error: true)
        switch mode {
        case .local: break
        case .trial:
            displayedInvite = connections.currentInvite()
        case .personal:
            switch connections.lookup(false) {
            case .saved: storedState = .ready
            case .missing: storedState = .missing
            case .authorization: storedState = .locked
            }
            keyState = storedState
            if keyState == .locked || status.contains("钥匙串需要授权") { message() }
        }
    }

    var inputVisible: Bool { keyState == .missing || keyState == .replacing }
    private var cleanKey: String { enteredKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    var actionTitle: String {
        if testing { return "正在验证…" }
        switch selected {
        case .local: return "保存"
        case .trial: return resume.mode == .trial && !resume.needsConsent && pendingInvitation == nil ? "保存" : "开始试用"
        case .personal:
            if keyState == .locked { return "授权并启用" }
            if inputVisible { return "验证并启用" }
            return resume.mode == .personal && !resume.needsConsent ? "保存" : "启用云端回顾"
        }
    }
    var canSave: Bool {
        guard !testing else { return false }
        switch selected {
        case .local: return true
        case .trial: return trialHost != nil
        case .personal: return keyState != .removing && (!inputVisible || !cleanKey.isEmpty)
        }
    }

    func chooseInvitation() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] result in
            if result == .OK, let url = panel.url { self?.stageInvitation(url) }
        }
    }

    // Don't replace the active endpoint if the user later cancels the dialog.
    func stageInvitation(_ url: URL) {
        guard selected == .trial else { return }
        do {
            let invite = try TrialAccess.decode(url)
            pendingInvitation = invite
            displayedInvite = invite
            message()
        } catch {
            pendingInvitation = nil
            displayedInvite = nil
            message("邀请文件无效，请重新选择", error: true)
        }
    }

    func editKey(_ state: KeyState) {
        guard !testing else { return }
        enteredKey = ""
        keyState = state
        message()
    }

    func restoreKey() { editKey(storedState) }

    func removeKey() {
        guard !testing, keyState == .removing else { return }
        guard connections.removeKey() else {
            message("未能移除 Key，请允许访问钥匙串后重试", error: true)
            return
        }
        if resume.mode == .personal {
            resume.settings(mode: .local, encouragement: resume.encouragement)
            resume.didSaveSettings?()
        }
        select(resume.mode)
        message("已从本机移除 Key")
    }

    func save() {
        guard canSave else { return }
        switch selected {
        case .local: break
        case .personal:
            if keyState != .ready || resume.mode != .personal || resume.needsConsent {
                verify(save: true)
                return
            }
        case .trial:
            do {
                if let pendingInvitation { try connections.install(pendingInvitation) }
                else if connections.currentInvite() != displayedInvite {
                    select(.trial)
                    message("试用邀请已变更，请确认后再启用", error: true)
                    return
                }
            } catch {
                message("无法保存试用邀请，请重试", error: true)
                return
            }
        }
        apply()
    }

    private func apply() {
        resume.settings(mode: selected, encouragement: encourage)
        enteredKey = ""
        window?.close()
        resume.didSaveSettings?()
    }

    func verify(save: Bool) {
        guard !testing, selected == .personal, canSave else { return }
        let newKey = inputVisible ? cleanKey : ""
        let result: ResumeKey.Lookup = newKey.isEmpty ? connections.lookup(true) : .saved(newKey)
        guard case .saved(let key) = result else {
            if case .missing = result {
                storedState = .missing
                editKey(.missing)
            } else {
                storedState = .locked
                editKey(.locked)
                message("未能读取 Key，请允许访问钥匙串后重试", error: true)
            }
            return
        }
        testing = true
        message("正在用示例测试连接…")
        verification = Task { [weak self] in
            guard let self else { return }
            defer { testing = false; verification = nil }
            do {
                try await connections.test(key)
                guard !Task.isCancelled else { return }
                if save {
                    guard newKey.isEmpty || connections.storeKey(key) else {
                        message("验证成功，但无法保存 Key，请允许访问钥匙串后重试", error: true)
                        return
                    }
                    apply()
                } else { message("连接成功，测试只使用了示例内容") }
            } catch {
                guard !Task.isCancelled else { return }
                if let response = error as? ResumeCloud.ResponseError {
                    message(response.status == 401 ? "Key 无效，请检查后重试" : response.localizedDescription, error: true)
                } else {
                    message("连接失败，请检查网络后重试", error: true)
                }
            }
        }
    }
}

private final class PreferencesPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            close()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct KeyInput: NSViewRepresentable {
    let model: ResumeSettings
    final class Delegate: NSObject, NSTextFieldDelegate {
        let model: ResumeSettings
        init(_ model: ResumeSettings) { self.model = model }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? ResumeKeyField { model.enteredKey = field.stringValue }
        }
    }
    func makeCoordinator() -> Delegate { Delegate(model) }
    func makeNSView(context: Context) -> ResumeKeyField {
        let field = ResumeKeyField()
        field.placeholderString = "粘贴 API Key"
        field.setAccessibilityLabel("百炼 API Key")
        field.delegate = context.coordinator
        field.controlSize = .large
        field.bezelStyle = .roundedBezel
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        model.editor = field
        return field
    }
    func updateNSView(_ field: ResumeKeyField, context: Context) {
        field.isEnabled = !model.testing
        if field.stringValue != model.enteredKey { field.stringValue = model.enteredKey }
    }
}

private struct ConfirmationButton: ButtonStyle {
    let primary: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(primary ? Color.white : Color.primary)
            .padding(.horizontal, 14).frame(height: 34)
            .background(primary ? Color.accentColor : Color.primary.opacity(0.075), in: Capsule())
            .contentShape(Capsule())
            .opacity(!enabled ? 0.48 : configuration.isPressed ? 0.7 : 1)
    }
}

struct ReviewPreferences: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var model: ResumeSettings
    private var isPersonal: Bool { model.selected == .personal }
    private let help = "如果你有至少 1 小时没给 Codex 发消息，下次发消息时，便利贴会自动整理上次的工作\n只查看对话不会生成回顾"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    .padding(-5).accessibilityHidden(true)
                Text("工作回顾").font(.system(size: 20, weight: .semibold))
                Spacer()
                Button { model.showHelp.toggle() } label: {
                    HStack(spacing: 3) {
                        Text("何时生成？")
                        Image(systemName: model.showHelp ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }.buttonStyle(.link).accessibilityValue(model.showHelp ? "已展开" : "已折叠")
            }
            if model.showHelp { detail(help).padding(.top, 14) }
            Group {
                Picker("回顾方式", selection: Binding(get: { model.selected }, set: { model.select($0) })) {
                    ForEach([CloudMode.local, .trial, .personal], id: \.self) { mode in
                        Text(mode.label).tag(mode)
                    }
                }.pickerStyle(.segmented).labelsHidden().controlSize(.large).padding(.top, 20)
                VStack(alignment: .leading, spacing: 5) {
                    switch model.selected {
                    case .local:
                        heading("在这台 Mac 上整理")
                        detail("无需 API Key，便利贴不会上传对话内容")
                    case .trial:
                        HStack {
                            heading(model.trialHost == nil ? "需要试用邀请" : "邀请已导入")
                            Spacer()
                            Button(model.trialHost == nil ? "导入邀请…" : "更换邀请…",
                                   action: model.chooseInvitation).buttonStyle(.link)
                        }
                        if let host = model.trialHost { detail("试用服务 · " + host) }
                        detail("试用费用由提供方承担")
                    case .personal: keySection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(Color(nsColor: .labelColor).opacity(0.042), in: RoundedRectangle(cornerRadius: 14))
                .padding(.top, 18)
                if model.selected != .local {
                    detail(isPersonal
                        ? "每次回顾最多向百炼（北京）发送 3 个对话的标题和过滤后的问答片段\n面板关闭时也会发送，按你的账号计费"
                        : "每次回顾最多向试用服务发送 3 个对话的问答片段，经过滤且不含标题\n面板关闭时也会发送")
                        .padding(.top, 14)
                }
                Toggle("没有任务和回顾时，显示鼓励语", isOn: $model.encourage)
                    .toggleStyle(.checkbox).padding(.top, 18)
            }.disabled(model.testing)
            if !model.status.isEmpty {
                Text(model.status).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(model.failed ? Color(nsColor: .systemRed) : Color.secondary)
                    .padding(.top, 10)
            }
            Divider().padding(.vertical, 18)
            HStack(spacing: 10) {
                Spacer()
                Button(action: model.cancel) { Text("取消").frame(minWidth: 56) }
                    .buttonStyle(ConfirmationButton(primary: false)).keyboardShortcut(.cancelAction)
                Button(action: model.save) { Text(model.actionTitle).frame(minWidth: 80) }
                    .buttonStyle(ConfirmationButton(primary: true)).keyboardShortcut(.defaultAction).disabled(!model.canSave)
            }.controlSize(.large)
        }
        .font(.system(size: 13))
        .padding(24).frame(width: 450).fixedSize(horizontal: false, vertical: true)
        .background(scheme == .dark ? Color(nsColor: .windowBackgroundColor) : Color.white, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Color.primary.opacity(0.12)))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.fit($0) }
    }

    private func detail(_ text: String) -> some View {
        Text(text).lineSpacing(3).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold))
    }

    @ViewBuilder private var keySection: some View {
        switch model.keyState {
        case .locked:
            HStack {
                heading("需要访问钥匙串")
                Spacer()
                Button("换一个 Key") { model.editKey(.replacing) }.buttonStyle(.link)
            }
            detail("无需重填 Key，在系统弹窗中允许读取后，便利贴会用示例测试连接，成功后自动启用")
        case .missing, .replacing:
            HStack {
                heading("百炼 API Key")
                Spacer()
                if model.keyState == .replacing {
                    Button("用原来的 Key", action: model.restoreKey).buttonStyle(.link)
                }
            }
            HStack {
                KeyInput(model: model).frame(height: 32)
                Button("粘贴") { model.editor?.pasteKey(nil) }
            }.padding(.vertical, 4)
            detail("用示例测试连接，成功后存入 Mac 钥匙串")
        case .ready:
            HStack {
                Circle().fill(Color.green).frame(width: 8, height: 8)
                heading("API Key 已保存")
                Spacer()
                Button("测试连接") { model.verify(save: false) }.buttonStyle(.link)
            }
            HStack(spacing: 16) {
                Button("更换 Key") { model.editKey(.replacing) }
                Button("移除…") { model.editKey(.removing) }.tint(.red)
            }.buttonStyle(.link).padding(.top, 6)
        case .removing:
            heading("从这台 Mac 移除 Key？")
            detail(model.usingPersonalKey ? "移除后将改为本机整理，百炼账号中的 Key 不受影响" : "仅移除本机保存的 Key，当前回顾方式不变")
            HStack(spacing: 16) {
                Button("保留", action: model.restoreKey)
                Button("确认移除", action: model.removeKey).tint(.red)
            }.buttonStyle(.link).padding(.top, 6)
        }
    }
}
