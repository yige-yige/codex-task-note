import Foundation

// Replay the two real desktop conversations captured by the phase-one listener.
struct Observation: Decodable {
    let chat: String, turn: String
    let status: String?
    let start_s: Double?, duration_ms: Double?
    var entry: Entry? {
        guard let status, let start_s else { return nil }
        precondition(status == "inProgress" || status == "completed")
        return Entry(id: chat, turn: turn, title: String(chat.suffix(4)), start: start_s,
                     duration: duration_ms.map { $0 / 1000 })
    }
}

let capture = try String(contentsOfFile: "observations.jsonl", encoding: .utf8)
let events = try capture.split(separator: "\n").compactMap {
    try JSONDecoder().decode(Observation.self, from: Data($0.utf8)).entry
}
let a = events.filter { $0.id == "00000000-0000-4000-8000-000000000001" }
let b = events.filter { $0.id == "00000000-0000-4000-8000-000000000003" }
let oldA = a[1], oldB = b[1], runningA = a[2], runningB = b[2], finishedB = b[3]
precondition(oldA.isComplete && oldB.isComplete && !runningA.isComplete && !runningB.isComplete)
precondition(oldA.turn != runningA.turn && oldB.turn != runningB.turn && finishedB.turn == runningB.turn)

let fm = FileManager.default
let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: folder) }
let file = folder.appendingPathComponent("state.json")
func restart() -> Store { Store(file: file) }
var store = restart()
try store.accept([oldA, oldB])
precondition(store.pendingCount == 2 && store.reviews.count == 2)
store.choose(.nextStep, for: oldA)
precondition(store.pendingCount == 2 && store.nextSteps.count == 1 && !store.nextStepExpanded)
precondition(store.visibleRowCount == 2 && store.nextSteps[0].turn == oldA.turn)
store.toggleNextStepGroup()
precondition(store.visibleRowCount == 3)
store.choose(.end, for: oldB)
precondition(store.pendingCount == 1 && store.rows.count == 1)
store = restart()
try store.accept([oldA, oldB])
let parkedA = store.nextSteps[0]
precondition(!store.nextStepExpanded && store.rows == [parkedA] && store.pendingCount == 1)
store.toggleNextStepGroup()
try store.accept([runningA, oldB])
precondition(store.pendingCount == 0 && store.rows == [runningA] && !store.nextStepExpanded)
store.choose(.end, for: parkedA)
try store.accept([runningA, runningB])
precondition(store.pendingCount == 0 && store.running.count == 2)
try store.accept([runningA, finishedB])
store.choose(.end, for: oldB)
store.choose(.nextStep, for: oldB)
precondition(store.reviews == [finishedB] && store.pendingCount == 1)
store.choose(.nextStep, for: finishedB)
store.choose(.end, for: store.nextSteps[0])
precondition(store.pendingCount == 0 && store.rows == [runningA])
store = restart()
try store.accept([runningA, finishedB])
precondition(store.rows == [runningA])

// A 1.0 state file omits the new key; ended turns must stay hidden after upgrading.
let legacy: [String: Any] = ["since": 1.0, "reviewed": [oldB.id: oldB.turn]]
try JSONSerialization.data(withJSONObject: legacy).write(to: file)
store = restart()
try store.accept([oldA, oldB])
precondition(store.rows == [oldA] && store.nextSteps.isEmpty)
print("Passed A/B count sequence 2 → 2 → 1 → 0 → 1, stale clicks, group dismissal, restart and 1.0 migration.")

let lastSync = store.lastSync
store.invalidate()
precondition(!store.available && store.rows == [oldA] && store.lastSync == lastSync)
try store.accept([])
precondition(store.available && store.rows.isEmpty)
let emptyTime = store.lastSync
store.invalidate()
precondition(!store.available && store.lastSync == emptyTime && store.rows.isEmpty)
