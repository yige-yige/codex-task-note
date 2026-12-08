import Foundation
import SQLite3

enum SyncError: Error { case unavailable }

struct Entry: Identifiable, Equatable, Codable {
    let id: String
    let turn: String
    let title: String
    let start: TimeInterval
    let duration: TimeInterval?
    var nextStep = false
    var needsReview: Bool { isComplete && !nextStep }
    var statusLabel: String {
        if nextStep { return "待推进下一步" }
        return isComplete ? "等我审阅" : "本轮进行中"
    }
    var isComplete: Bool { duration != nil }
    var changed: TimeInterval { start + (duration ?? 0) }

    func elapsed(at now: TimeInterval) -> String {
        let seconds = Int(max(0, duration ?? (now - start)))
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

// All handles are short-lived and read-only. Reopening detects replaced/rotated stores.
final class DesktopSource {
    let home: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) {
        self.home = home
    }
    private let formatter: ISO8601DateFormatter = {
        let value = ISO8601DateFormatter()
        value.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return value
    }()
    private var startCache = [String: TimeInterval]()

    private func preciseStart(turn: String, file: String, offset: Int64, seconds: Double) -> Double {
        if let cached = startCache[turn] { return cached }
        // A bounded read of the turn-start record. Older formats may only have seconds.
        guard offset >= 0, let handle = FileHandle(forReadingAtPath: file) else { return seconds }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
              let data = try? handle.read(upToCount: 8192), let end = data.firstIndex(of: 10),
              let obj = try? JSONSerialization.jsonObject(with: data[..<end]) as? [String: Any],
              let payload = obj["payload"] as? [String: Any], payload["turn_id"] as? String == turn,
              payload["type"] as? String == "task_started", let ts = obj["timestamp"] as? String,
              let date = formatter.date(from: ts), abs(date.timeIntervalSince1970 - seconds) < 2
        else { return seconds }
        startCache[turn] = date.timeIntervalSince1970
        return date.timeIntervalSince1970
    }

    func read(since: Double, launchedAt: Date?) throws -> [Entry] {
        let history = home.appendingPathComponent("thread_history_1.sqlite")
        let stateFile = home.appendingPathComponent("state_5.sqlite")
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(stateFile.path, &db,
                                 SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        defer { sqlite3_close(db) }
        guard rc == SQLITE_OK else { throw SyncError.unavailable }
        sqlite3_busy_timeout(db, 150)
        // The URI is assembled by Foundation; apostrophes are escaped for the SQL literal.
        let uri = (history.absoluteString + "?mode=ro").replacingOccurrences(of: "'", with: "''")
        guard sqlite3_exec(db, "PRAGMA query_only=ON; ATTACH DATABASE '\(uri)' AS hist", nil, nil, nil) == SQLITE_OK
        else { throw SyncError.unavailable }
        let sql = """
        SELECT t.id,coalesce(nullif(t.name,''),nullif(nullif(t.title,t.first_user_message),''),'未命名对话 · ' || substr(t.id,-4)),h.turn_id,
               h.status,h.started_at,h.completed_at,h.duration_ms,h.error_json IS NOT NULL,
               t.rollout_path,h.rollout_byte_offset
        FROM threads t JOIN hist.thread_turns h ON h.thread_id=t.id
        WHERE t.archived=0 AND t.originator='Codex Desktop' AND t.source='vscode'
          AND t.attached_thread_parent_id IS NULL AND h.rollout_ordinal=(
            SELECT max(n.rollout_ordinal) FROM hist.thread_turns n WHERE n.thread_id=t.id)
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw SyncError.unavailable }
        defer { sqlite3_finalize(stmt) }
        func string(_ i: Int32) -> String {
            sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
        }
        var entries = [Entry]()
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw SyncError.unavailable }
            let id = string(0), turn = string(2), status = string(3)
            guard UUID(uuidString: id) != nil, sqlite3_column_int(stmt, 7) == 0 else { continue }
            if ["interrupted", "failed"].contains(status) { continue }
            let end = sqlite3_column_double(stmt, 5)
            if status == "completed", end + 1 < since { continue }
            guard sqlite3_column_type(stmt, 4) != SQLITE_NULL else { throw SyncError.unavailable }
            let start = preciseStart(turn: turn, file: string(8), offset: sqlite3_column_int64(stmt, 9),
                                     seconds: sqlite3_column_double(stmt, 4))
            var duration: Double?
            switch status {
            case "completed":
                guard end > 0 else { throw SyncError.unavailable }
                duration = sqlite3_column_type(stmt, 6) == SQLITE_NULL ? max(0, end - start) : sqlite3_column_double(stmt, 6)/1000
                guard let duration, duration >= 0 else { throw SyncError.unavailable }
                if end <= since && start + duration < since { continue }
            case "inProgress":
                // Ignore unfinished records left behind by an earlier desktop session.
                if let launchedAt, start + 1 < launchedAt.timeIntervalSince1970 { continue }
            default: throw SyncError.unavailable
            }
            let title = string(1).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            entries.append(Entry(id: id, turn: turn, title: String(title.prefix(80)), start: start, duration: duration))
        }
        return entries.sorted {
            if $0.isComplete != $1.isComplete { return $0.isComplete }
            if $0.changed != $1.changed { return $0.changed > $1.changed }
            return $0.id < $1.id
        }
    }
}
