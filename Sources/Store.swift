import AppKit
import SwiftUI

private struct Saved: Codable {
    var lastSync: Date?
    var snapshot: [Entry]?
    var since: Double
    // Existing installations store ended turns under "reviewed".
    var reviewed: [String: String] = [:]
    var nextStep: [String: String] = [:]

    var markedAt: [String: Double] = [:]

    init(since: Double) { self.since = since }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lastSync = try values.decodeIfPresent(Date.self, forKey: .lastSync)
        snapshot = try values.decodeIfPresent([Entry].self, forKey: .snapshot)
        since = try values.decode(Double.self, forKey: .since)
        reviewed = try values.decode([String: String].self, forKey: .reviewed)
        markedAt = try values.decodeIfPresent([String: Double].self, forKey: .markedAt) ?? [:]
        nextStep = try values.decodeIfPresent([String: String].self, forKey: .nextStep) ?? [:]
    }
}

final class Store: ObservableObject {
    @Published private(set) var rows = [Entry]()
    @Published private(set) var available = false
    @Published private(set) var nextStepExpanded = false
    private(set) var lastSync: Date?
    var menuText: String {
        guard lastSync != nil else { return "正在连接 Codex…" }
        return "\(pendingCount) 项待处理" + (available ? "" : " · 离线")
    }
    func syncLabel(at now: Date) -> String? {
        guard !available, let lastSync else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier:"zh_CN")
        format.dateFormat = Calendar.current.isDate(lastSync,inSameDayAs:now) ? "HH:mm:ss" : "yyyy-MM-dd HH:mm:ss"
        return "上次同步：" + format.string(from:lastSync)
    }
    func displayTime(_ now: Date) -> Date { !available ? lastSync ?? now : now }
    var reviews: [Entry] { rows.filter(\.needsReview) }
    var nextSteps: [Entry] { rows.filter(\.nextStep) }
    var running: [Entry] { rows.filter { !$0.isComplete } }
    var pendingCount: Int { rows.filter(\.isComplete).count }
    var visibleRowCount: Int {
        let grouped = nextSteps.count
        if grouped == 0 { return rows.count }
        return rows.count + 1 - (nextStepExpanded ? 0 : grouped)
    }

    func toggleNextStepGroup() {
        nextStepExpanded.toggle()
        refreshResume()
        updated?()
    }

    @Published var pinned = UserDefaults.standard.bool(forKey: "pinned")
    let resume: Resume
    func refreshResume() { resume.refresh(rows: rows, available: available) }
    var updated: (() -> Void)?
    private let source: DesktopSource
    private let queue = DispatchQueue(label: "local.codexnote.read", qos: .utility)
    private static let defaultFile: URL = {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let original = root.appendingPathComponent("CodexNote/state.json")
        guard Bundle.main.bundleIdentifier == "local.codexnote.resume-trial" else { return original }
        let folder = root.appendingPathComponent("CodexNote-ResumeTrial")
        let trial = folder.appendingPathComponent("state.json")
        if !FileManager.default.fileExists(atPath: trial.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: original, to: trial)
        }
        return trial
    }()
    private let file: URL
    init(file: URL? = nil, source: DesktopSource = DesktopSource(), resume: Resume = Resume()) {
        self.resume = resume
        self.file = file ?? Self.defaultFile
        self.source = source
        if let state = try? load(), let date = state.lastSync, let entries = state.snapshot {
            snapshot = entries
            lastSync = date
            publish()
        }
    }

    private var saved: Saved?
    private var fetching = false
    private var lastSuccess: TimeInterval = 0
    private var generation = 0
    private var snapshot = [Entry]()

    private func save(_ state: Saved) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
        saved = state
    }

    private func load() throws -> Saved {
        if let saved { return saved }
        do {
            let state = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
            saved = state
            return state
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            let state = Saved(since: Date().timeIntervalSince1970)
            try save(state)
            return state
        }
    }

    private func publish() {
        let filtered = snapshot.compactMap { entry -> Entry? in
            guard saved?.reviewed[entry.id] != entry.turn else { return nil }
            var row = entry
            row.nextStep = entry.isComplete && saved?.nextStep[entry.id] == entry.turn
            return row
        }
        if nextStepExpanded && !filtered.contains(where: \.nextStep) { nextStepExpanded = false }
        if rows != filtered { rows = filtered }
        refreshResume()
        updated?()
    }

    func invalidate() {
        generation += 1
        if available { available = false }
        refreshResume()
        updated?()
    }

    func refresh() {
        do {
            let state = try load()
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
                .first(where: { !$0.isTerminated }) else { invalidate(); return }
            if fetching {
                if ProcessInfo.processInfo.systemUptime - lastSuccess > 4 && available { invalidate() }
                return
            }
            fetching = true
            let version = generation
            let launchedAt = app.launchDate
            queue.async {
                let result = Result { try self.source.read(since: state.since, launchedAt: launchedAt) }
                DispatchQueue.main.async {
                    self.fetching = false
                    guard version == self.generation else { return }
                    switch result {
                    case .success(let latest):
                        do { try self.accept(latest) } catch { self.invalidate(); return }
                        self.lastSuccess = ProcessInfo.processInfo.systemUptime
                    case .failure: self.invalidate()
                    }
                }
            }
        } catch { invalidate() }
    }

    func accept(_ latest: [Entry], at date: Date = Date()) throws {
        var state = try load()
        for row in latest {
            if let turn = state.nextStep[row.id], turn != row.turn {
                state.markedAt.removeValue(forKey: row.id)
                state.nextStep.removeValue(forKey: row.id)
            }
        }
        state.lastSync = date
        state.snapshot = latest
        try save(state)
        lastSync = date
        if !available { available = true }
        snapshot = latest
        publish()
    }

    enum Choice { case nextStep, end }

    func choose(_ choice: Choice, for row: Entry) {
        guard available, row.isComplete, rows.contains(row), var state = saved else { return }
        switch choice {
        case .nextStep:
            guard row.needsReview else { return }
            state.markedAt[row.id] = Date().timeIntervalSince1970
            state.nextStep[row.id] = row.turn
        case .end:
            state.markedAt.removeValue(forKey: row.id)
            state.nextStep.removeValue(forKey: row.id)
            state.reviewed[row.id] = row.turn
        }
        do { try save(state); publish() } catch { invalidate() }
    }

    func open(_ row: Entry) {
        guard available, rows.contains(row) else { return }
        openChat(row.id)
    }

    func openTopic(_ topic: WorkTopic) {
        guard available, resume.review?.topics.contains(topic) == true else { return }
        openChat(topic.chat)
    }

    private func openChat(_ chat:String) {
        guard UUID(uuidString:chat) != nil,
              let url = URL(string: "codex://threads/\(chat)"),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
            if error != nil { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        }
    }
}
