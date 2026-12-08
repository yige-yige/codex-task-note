import SwiftUI
import AppKit

struct ResumeFooter: View {
    let store: Store
    @ObservedObject var resume: Resume
    @FocusState private var focused: String?
    var body: some View {
        if let review=resume.review {
            Divider().padding(.horizontal,12)
            VStack(alignment:.leading,spacing:0) {
                Button { resume.toggle() } label: {
                    VStack(alignment:.leading,spacing:0) {
                        HStack(spacing:6) {
                            Text("工作回顾").font(.system(size:13,weight:.medium))
                            if !review.read { Circle().fill(Color(red:0.35,green:0.46,blue:0.34)).frame(width:6,height:6).accessibilityLabel("未读") }
                            Spacer()
                            TimelineView(.everyMinute) { clock in
                                Text(review.period(now:clock.date)).font(.system(size:11)).foregroundStyle(.secondary)
                            }
                            Image(systemName:resume.expanded ? "chevron.up" : "chevron.down").font(.system(size:11))
                        }.frame(height:29)
                        if !resume.expanded {
                            Text(review.summary).lineLimit(2).fixedSize(horizontal:false,vertical:true).font(.system(size:13)).frame(maxWidth:.infinity,alignment:.leading)
                                .help(review.summary)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).focused($focused,equals:"header")
                if resume.expanded {
                    ScrollView {
                        VStack(alignment:.leading,spacing:0) {
                            ForEach(review.topics,id:\.chat) { topic in
                                Button { resume.toggle() } label: {
                                    HStack(alignment:.firstTextBaseline,spacing:10) {
                                        Text(topic.title).font(.system(size:12,weight:.medium)).foregroundStyle(Color(red:0.40,green:0.51,blue:0.41))
                                            .lineLimit(1).frame(maxWidth:118,alignment:.leading)
                                        Text(topic.result).font(.system(size:13)).lineLimit(2)
                                            .frame(maxWidth:.infinity,alignment:.leading)
                                    }.frame(minHeight:30).contentShape(Rectangle())
                                }.buttonStyle(.plain).focused($focused,equals:topic.chat).help(topic.title+"　"+topic.result)
                            }
                        }
                    }.frame(height:CGFloat(min(5,review.topics.count)*34))
                }
            }.padding(.leading,14).padding(.trailing,12).padding(.vertical,4)
                .contentShape(Rectangle()).onHover { resume.hold(hover:$0) }
                .onChange(of:focused) { _,value in resume.hold(focus:value != nil) }
                .onDisappear {resume.hold(hover:false,focus:false)}
        } else if let phrase=resume.idlePhrase {
            Divider().padding(.horizontal,12)
            Text(phrase).font(.system(size:13,weight:.medium))
                .frame(maxWidth:.infinity,alignment:.leading).padding(.leading,14).frame(height:30)
        }
    }
}

final class NoteApplication: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           let editor = (event.window ?? keyWindow)?.firstResponder as? NSTextView,
           editor.isFieldEditor {
            var parent = editor.superview
            while let view = parent {
                if let field = view as? ResumeKeyField, field.handleShortcut(event, editor: editor) { return }
                parent = view.superview
            }
        }
        super.sendEvent(event)
    }
}

final class ResumeKeyField: NSSecureTextField {
    var pasteboard: NSPasteboard = .general

    func handleShortcut(_ event: NSEvent, editor: NSTextView) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": insertFromClipboard(editor); return true
        case "a": editor.selectAll(nil); return true
        default: return false
        }
    }

    @objc func pasteKey(_ sender: Any?) {
        selectText(nil)
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        insertFromClipboard(editor)
    }

    private func insertFromClipboard(_ editor: NSTextView) {
        guard let text = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            NSSound.beep()
            return
        }
        editor.insertText(text, replacementRange: editor.selectedRange())
    }
}

struct CloudStatus: View {
    @ObservedObject var resume: Resume
    var body: some View {
        if !resume.cloudNotice.isEmpty {
            Text(resume.cloudNotice).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,14).frame(height:24)
        }
    }
}

@MainActor final class ResumeSettings: NSObject, NSWindowDelegate {
    static let title = "AI摘要设置"
    private static var active: ResumeSettings?
    static func show(_ store:Store) {
        if let active { active.alert.window.makeKeyAndOrderFront(nil); return }
        let settings = ResumeSettings(store)
        active = settings
        settings.show()
    }
    func windowWillClose(_ notification: Notification) { Self.active = nil }
    var testing = false

    let store:Store
    let alert = NSAlert()
    let mode = NSPopUpButton()
    let field = ResumeKeyField()
    let status = NSTextField(wrappingLabelWithString:"")
    let personal = NSStackView()
    let inviteButton = NSButton(title:"导入试用邀请…",target:nil,action:nil)
    let encourage = NSButton(checkboxWithTitle:"无回顾且空闲时显示鼓励语",target:nil,action:nil)
    let choices: [CloudMode] = [.local,.trial,.personal]
    var selected: CloudMode { choices[mode.indexOfSelectedItem] }

    init(_ store:Store) { self.store=store }
    func show() {
        NSApp.activate(ignoringOtherApps:true)
        alert.messageText = Self.title
        alert.informativeText = "停工至少 60 分钟后再次在 Codex 发消息，会整理上一段工作的结果。保存云端方式即同意每段最多选三个对话，逐项发送经过滤的请求和结果短句；个人模式另附标题。试用由提供方付费，个人模式使用钥匙串中的 Key 直连北京百炼，按本人账号计费。面板关闭也会生成。"

        mode.addItems(withTitles:choices.map(\.label))
        mode.selectItem(at:choices.firstIndex(of:store.resume.mode)!)
        mode.target=self; mode.action=#selector(update)
        mode.setAccessibilityLabel("摘要方式")
        encourage.state = store.resume.encouragement ? .on : .off
        field.placeholderString = "新 Key（已保存时留空）"
        let paste=NSButton(title:"粘贴",target:field,action:#selector(ResumeKeyField.pasteKey(_:)))
        let test=NSButton(title:"测试连接",target:self,action:#selector(testKey))
        let remove=NSButton(title:"移除已保存的 Key",target:self,action:#selector(removeKey))
        personal.orientation = .vertical; personal.alignment = .leading
        personal.addArrangedSubview(NSStackView(views:[field,paste]))
        personal.addArrangedSubview(NSStackView(views:[test,remove]))
        field.widthAnchor.constraint(equalToConstant:230).isActive=true
        inviteButton.target=self; inviteButton.action=#selector(importInvite)
        let stack=NSStackView(views:[mode,status,inviteButton,personal,encourage])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing=8
        stack.frame.size=NSSize(width:340,height:154)
        alert.accessoryView=stack
        alert.addButton(withTitle:"保存"); alert.addButton(withTitle:"取消")
        update()
        alert.layout()
        alert.window.title = Self.title
        alert.window.setAccessibilityLabel(Self.title)
        alert.buttons[0].target=self; alert.buttons[0].action = #selector(saveSettings)
        alert.buttons[1].target=self; alert.buttons[1].action = #selector(cancel)
        alert.window.delegate=self
        alert.window.center()
        alert.window.makeKeyAndOrderFront(nil)
    }
    @objc func cancel() { alert.window.close() }
    @objc func saveSettings() {
        guard !testing else { return }
        if selected == .personal {
            let replacement=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
            if !replacement.isEmpty || store.resume.mode != .personal || store.resume.cloudNotice.contains("钥匙串需要授权") || ResumeKey.lookup(interactive:false).label == "钥匙串需要授权" {
                verify(save:true)
                return
            }
        }
        apply()
    }
    @objc func update() {
        inviteButton.isHidden = selected != .trial
        personal.isHidden = selected != .personal
        switch selected {
        case .trial:
            status.stringValue = TrialAccess.current.map { "邀请已就绪 · " + ($0.endpoint.host ?? "") } ?? "此安装包未附试用邀请"
        case .personal: status.stringValue = "个人 Key：" + ResumeKey.lookup(interactive:false).label
        case .local: status.stringValue = "仅在本机整理结果"
        }
        if selected != .local && store.resume.needsConsent { status.stringValue += "　保存后启用工作段摘要" }
        if selected == store.resume.mode && !store.resume.cloudNotice.isEmpty {
            status.stringValue += "　" + store.resume.cloudNotice
        }
    }
    @objc func importInvite() {
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK, let url=panel.url else { return }
        do { try TrialAccess.install(from:url); update() }
        catch { status.stringValue="邀请文件无效或无法保存" }
    }
    func apply(retry:Bool = false) {
        store.resume.settings(mode:selected,encouragement:encourage.state == .on,
                              retry:retry || !store.resume.cloudNotice.isEmpty)
        if selected == .trial && TrialAccess.current == nil { store.resume.notice("此安装包未附试用邀请，已使用本地摘要") }
        alert.window.close()
        store.resume.didSaveSettings?()
    }
    @objc func removeKey() {
        guard !testing else { return }
        let confirm=NSAlert()
        confirm.messageText="移除本机保存的个人 Key？"
        confirm.addButton(withTitle:"取消"); confirm.addButton(withTitle:"移除")
        guard confirm.runModal() == .alertSecondButtonReturn else { return }
        guard ResumeKey.remove() else { status.stringValue="钥匙串需要授权"; return }
        if store.resume.mode == .personal {
            store.resume.settings(mode:.local,encouragement:store.resume.encouragement)
        }
        field.stringValue=""
        update()
    }
    @objc func testKey() { verify(save:false) }
    func verify(save:Bool) {
        guard !testing else { return }
        let typed=field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let lookup: ResumeKey.Lookup = typed.isEmpty ? ResumeKey.lookup(interactive:true) : .saved(typed)
        guard case .saved(let key) = lookup else { feedback(lookup.label);return }
        status.stringValue="正在用合成样例测试百炼…"
        testing=true
        mode.isEnabled=false
        alert.buttons.first?.isEnabled=false
        Task { @MainActor in
            defer {
                testing=false
                mode.isEnabled=true
                alert.buttons.first?.isEnabled=true
            }
            do {
                try await ResumeCloud.test(key:key)
                guard Self.active === self else { return }
                if save {
                    guard typed.isEmpty || ResumeKey.store(key) else { feedback("钥匙串需要授权");return }
                    apply(retry:true)
                } else { feedback("百炼已返回测试摘要") }
            } catch {
                let reason = (error as? ResumeCloud.ResponseError)?.status == 401 ? "服务端拒绝此密钥" : error.localizedDescription
                feedback(reason)
            }
        }
    }
    func feedback(_ text:String) { status.stringValue=text }
}
