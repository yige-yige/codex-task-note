import AppKit
import SwiftUI

@MainActor func checkSettings() throws {
    let app = NoteApplication.shared
    app.applicationIconImage = NSImage(contentsOfFile: "Resources/TaskNote.svg")
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let resume = Resume(defaults: prefs, read: { _ in nil })
    var key: ResumeKey.Lookup = .authorization
    var canUnlock = true
    var injectedFailure = false
    var tests = 0, writes = 0
    var invitation: TrialAccess?
    let effects = ReviewConnections(
        lookup: { interactive in
            if interactive && canUnlock { return .saved("example") }
            return key
        },
        storeKey: { key = .saved($0); writes += 1; return true },
        removeKey: { key = .missing; return true },
        test: { _ in tests += 1; if injectedFailure { throw ResumeCloud.ResponseError(status: 403) } },
        currentInvite: { invitation },
        install: { invitation = $0 })
    let settings = ResumeSettings(resume, connections: effects)
    let panel = settings.makePanel()
    defer { panel.close() }

    func waitForUI() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.14))
        precondition(!settings.testing)
    }

    func snapshot(_ name: String) throws {
        guard CommandLine.arguments.count > 1 else { return }
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let view = panel.contentView!
        view.appearance = NSAppearance(named: .aqua)
        view.layoutSubtreeIfNeeded()
        waitForUI()
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
        print(name, view.bounds.size)
    }

    precondition(settings.selected == .local && settings.canSave)
    try snapshot("07-仅本机")
    settings.select(.personal)
    try snapshot("09-钥匙串授权")
    settings.editKey(.replacing)
    try snapshot("10-更换密钥")
    waitForUI()
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    pasteboard.setString("  example-value  ", forType: .string)
    let field = settings.editor!
    field.pasteboard = pasteboard
    field.pasteKey(nil)
    waitForUI()
    precondition(settings.enteredKey == "example-value" && settings.canSave)
    settings.enteredKey = ""
    settings.showHelp = true
    try snapshot("11-展开帮助")
    settings.showHelp = false
    settings.restoreKey()
    settings.select(.trial)
    precondition(!settings.canSave)
    try snapshot("08-云端试用")
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    try Data("{}".utf8).write(to: temp)
    settings.stageInvitation(temp)
    precondition(settings.failed && !settings.canSave)
    let example = TrialAccess(endpoint: URL(string: "https://example.org")!, identity: String(repeating: "x", count: 43))
    try JSONEncoder().encode(example).write(to: temp)
    settings.stageInvitation(temp)
    precondition(settings.canSave && invitation == nil)
    try Data("{}".utf8).write(to: temp)
    settings.stageInvitation(temp)
    settings.save()
    precondition(!settings.canSave && invitation == nil)
    try JSONEncoder().encode(example).write(to: temp)
    settings.stageInvitation(temp)
    settings.select(.local)
    settings.select(.trial)
    precondition(!settings.canSave && invitation == nil)
    settings.stageInvitation(temp)
    settings.save()
    precondition(resume.mode == .trial && !resume.needsConsent && invitation?.endpoint == example.endpoint)

    let changedInvite = ResumeSettings(resume, connections: effects)
    invitation = TrialAccess(endpoint: URL(string: "https://example.org:8443")!, identity: example.identity)
    changedInvite.save()
    precondition(changedInvite.failed && changedInvite.trialHost == "https://example.org:8443")
    key = .saved("old")
    changedInvite.select(.personal)
    changedInvite.editKey(.removing)
    changedInvite.removeKey()
    precondition(changedInvite.selected == .trial && resume.mode == .trial)
    key = .authorization
    let personal = ResumeSettings(resume, connections: effects)
    personal.select(.personal)
    precondition(personal.actionTitle == "授权并启用" && !personal.inputVisible)
    canUnlock = false
    personal.save()
    precondition(personal.failed && tests == 0 && resume.mode == .trial)
    canUnlock = true
    personal.save()
    personal.save()
    waitForUI()
    precondition(tests == 1 && writes == 0 && resume.mode == .personal)

    let editing = ResumeSettings(resume, connections: effects)
    editing.editKey(.replacing)
    editing.enteredKey = "  "
    precondition(!editing.canSave)
    editing.enteredKey = "replacement"
    injectedFailure = true
    editing.save()
    waitForUI()
    precondition(editing.failed && !editing.status.contains("。") && writes == 0 && tests == 2)
    injectedFailure = false
    editing.save()
    waitForUI()
    precondition(tests == 3 && writes == 1 && editing.enteredKey.isEmpty)
    let restored = ResumeSettings(resume, connections: effects)
    precondition(restored.keyState == .ready && restored.actionTitle == "保存")
    restored.encourage = true
    restored.save()
    precondition(tests == 3 && resume.encouragement)
    restored.editKey(.removing)
    restored.restoreKey()
    precondition(restored.keyState == .ready)
    restored.editKey(.removing)
    restored.removeKey()
    precondition(resume.mode == .local && resume.needsConsent)
    let cancelled = ResumeSettings(resume, connections: effects)
    cancelled.select(.personal)
    cancelled.enteredKey = "cancelled"
    cancelled.save()
    cancelled.cancel()
    waitForUI()
    precondition(writes == 1 && resume.mode == .local)
    print("设置通过：邀请校验、取消、授权、验证失败与重试、重复点击、更换与移除、鼓励语，未使用真实密钥和网络")
}

try MainActor.assumeIsolated { try checkSettings() }
