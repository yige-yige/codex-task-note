import AppKit
import SwiftUI

private struct Saved: Codable {
    var since: Double
    // Existing installations store ended turns under "reviewed".
    var reviewed: [String: String] = [:]
    var nextStep: [String: String] = [:]

    init(since: Double) { self.since = since }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        since = try values.decode(Double.self, forKey: .since)
        reviewed = try values.decode([String: String].self, forKey: .reviewed)
        nextStep = try values.decodeIfPresent([String: String].self, forKey: .nextStep) ?? [:]
    }
}

final class Store: ObservableObject {
    @Published private(set) var rows = [Entry]()
    @Published private(set) var available = false
    @Published private(set) var nextStepExpanded = false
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
        updated?()
    }

    @Published var pinned = UserDefaults.standard.bool(forKey: "pinned")
    var updated: (() -> Void)?
    private let source: DesktopSource
    private let queue = DispatchQueue(label: "local.codexnote.read", qos: .utility)
    private static let defaultFile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CodexNote/state.json")
    private let file: URL
    init(file: URL? = nil, source: DesktopSource = DesktopSource()) {
        self.file = file ?? Self.defaultFile
        self.source = source
    }

    private var saved: Saved?
    private var fetching = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var desktopClosed = false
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
        if !available { available = true }
        updated?()
    }

    func markReadFailed() {
        if available { available = false }
        updated?()
    }

    func desktopDidClose() {
        generation += 1
        snapshot = []
        rows = []
        lastSync = nil
        desktopClosed = true
        markReadFailed()
    }

    func refresh() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.openai.codex")
            .first(where: { !$0.isTerminated }) else {
            if !desktopClosed { desktopDidClose() }
            return
        }
        if desktopClosed { desktopClosed = false }
        guard !fetching else { return }
        let launchedAt = app.launchDate
        do {
            let state = try load()
            fetching = true
            let version = generation
            queue.async {
                let result = Result { try self.source.read(since: state.since, launchedAt: launchedAt) }
                DispatchQueue.main.async {
                    self.fetching = false
                    guard version == self.generation else { return }
                    switch result {
                    case .success(let latest):
                        do { try self.accept(latest) } catch { self.markReadFailed(); return }
                    case .failure: self.markReadFailed()
                    }
                }
            }
        } catch { markReadFailed() }
    }

    func accept(_ latest: [Entry]) throws {
        var state = try load()
        var changed = false
        for row in latest {
            if let turn = state.nextStep[row.id], turn != row.turn {
                state.nextStep.removeValue(forKey: row.id)
                changed = true
            }
        }
        if changed { try save(state) }
        lastSync = Date()
        snapshot = latest
        publish()
    }

    enum Choice { case nextStep, end }

    func choose(_ choice: Choice, for row: Entry) {
        guard available, row.isComplete, rows.contains(row), var state = saved else { return }
        switch choice {
        case .nextStep:
            guard row.needsReview else { return }
            state.nextStep[row.id] = row.turn
        case .end:
            state.nextStep.removeValue(forKey: row.id)
            state.reviewed[row.id] = row.turn
        }
        do { try save(state); publish() } catch { markReadFailed() }
    }

    func open(_ row: Entry) {
        guard available, rows.contains(row),
              let url = URL(string: "codex://threads/\(row.id)"),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") else { return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
            if error != nil { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
        }
    }
}
