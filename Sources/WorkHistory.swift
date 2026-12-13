import Foundation
import SQLite3

struct WorkTopic: Codable, Equatable {
    let chat, title: String
    var result: String

    // Apply the same cleanup to stored reviews and newly generated results.
    var displayResult: String {
        Evidence.cleanProse(result).trimmingCharacters(in: CharacterSet(charactersIn: " 。\n"))
    }
}

struct WorkReview: Codable, Equatable {
    let returned, start, end: Date
    var topics: [WorkTopic]
    var read = false
    var summary: String {
        // Keep complete assertions together, including any qualifications.
        var twoLineFact: String?
        for topic in topics {
            let result = topic.displayResult
            guard !result.isEmpty else { continue }
            let fact = result.hasPrefix("这轮") ? topic.title + "：" + result : result
            let sentence = fact + (fact.hasSuffix("！") || fact.hasSuffix(".") ? "" : "。")
            if sentence.count <= 28 { return sentence }
            if sentence.count <= 36, twoLineFact == nil { twoLineFact = sentence }
        }
        if let twoLineFact { return twoLineFact }
        if let title = topics.first?.title, !title.isEmpty, title.count <= 16 {
            if topics.count == 1 { return "展开查看「\(title)」的结果" }
            return "「\(title)」等 \(topics.count) 项工作有新结果"
        }
        return "展开查看 \(topics.count) 项工作的结果"
    }

    func period(now: Date) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let clock = DateFormatter()
        clock.locale = Locale(identifier:"zh_CN")
        clock.dateFormat = "HH:mm"
        let day = DateFormatter()
        day.locale = clock.locale
        day.dateFormat = calendar.component(.year, from:start) == calendar.component(.year, from:now) ? "M月d日" : "yyyy年M月d日"
        func label(_ date:Date) -> String {
            calendar.isDate(date,inSameDayAs:now) ? "今天" : day.string(from:date)
        }
        let endDay = calendar.isDate(start,inSameDayAs:end) ? "" : label(end) + " "
        return label(start) + " " + clock.string(from:start) + "–" + endDay + clock.string(from:end)
    }
}

struct ReviewCandidate {
    let topic: WorkTopic
    let turn: String
    let evidence: Evidence?
}

struct ReviewPeriod {
    let returned, start, end: Date
    let candidates: [ReviewCandidate]
}

struct WorkHistory {
    let home: URL
    static let gap: Double = 3600

    /// Only a user message can end a break. Completion timestamps locate outcomes,
    /// never the return. Read metadata first, then excerpts only for the chosen period.
    func next(after processed:Date) throws -> ReviewPeriod? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(home.appendingPathComponent("state_5.sqlite").path,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_URI,nil) == SQLITE_OK else { throw SyncError.unavailable }
        sqlite3_busy_timeout(db,250)
        let uri = home.appendingPathComponent("thread_history_1.sqlite").absoluteString.replacingOccurrences(of:"'",with:"''")
        guard sqlite3_exec(db,"PRAGMA query_only=ON; ATTACH DATABASE '\(uri)?mode=ro' AS h; BEGIN",nil,nil,nil) == SQLITE_OK else { throw SyncError.unavailable }
        let desktop = "t.archived=0 AND t.originator='Codex Desktop' AND t.source='vscode' AND t.attached_thread_parent_id IS NULL"
        let actions = """
        SELECT i.created_at_ms FROM h.thread_items i JOIN threads t ON t.id=i.thread_id
        WHERE \(desktop) AND i.item_type='userMessage' ORDER BY i.created_at_ms DESC
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db,actions,-1,&stmt,nil)==SQLITE_OK else { throw SyncError.unavailable }
        var newer: Double?, returned: Double?, last: Double?, first: Double?
        defer { sqlite3_finalize(stmt) }
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw SyncError.unavailable }
            let action = sqlite3_column_double(stmt,0)/1000
            if let newer, newer-action >= Self.gap {
                if returned != nil { break }
                guard newer > processed.timeIntervalSince1970 else { return nil }
                returned = newer
                last = action
            }
            if returned != nil { first = action }
            newer = action
        }
        guard let returned, let first, let last else { return nil }
        // Count results up to the inactivity threshold; a result appearing while
        // the user is already away cannot be attributed to the previous session.
        let cutoff = min(returned,last+Self.gap)
        let outcomes = """
        SELECT t.id,coalesce(nullif(t.name,''),nullif(nullif(t.title,t.first_user_message),''),'未命名对话'),
               r.turn_id,r.status,r.error_json IS NOT NULL,r.completed_at,
               t.rollout_path,r.rollout_byte_offset,r.rollout_end_byte_offset
        FROM h.thread_turns r JOIN threads t ON r.thread_id=t.id
        WHERE \(desktop) AND r.first_user_item_id IS NOT NULL AND r.completed_at>=? AND r.completed_at<?
        ORDER BY r.completed_at DESC,r.rollout_ordinal DESC
        """
        var rows:OpaquePointer?
        guard sqlite3_prepare_v2(db,outcomes,-1,&rows,nil)==SQLITE_OK else { throw SyncError.unavailable }
        defer { sqlite3_finalize(rows) }
        // completed_at is stored in whole seconds; never take a new turn's
        // completion from the same second as the return event.
        sqlite3_bind_double(rows,1,floor(first))
        sqlite3_bind_double(rows,2,floor(cutoff))
        var candidates = [ReviewCandidate]()
        var seen = Set<String>()
        var end = last
        func text(_ i:Int32)->String { sqlite3_column_text(rows,i).map { String(cString:$0) } ?? "" }
        while true {
            let step = sqlite3_step(rows)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw SyncError.unavailable }
            let chat = text(0), title = String(text(1).split(whereSeparator: { $0.isWhitespace }).joined(separator:" ").prefix(64))
            guard !seen.contains(chat) else { continue }
            let status = text(3), time = sqlite3_column_double(rows,5)
            let loc = TurnLocation(file:text(6),start:sqlite3_column_int64(rows,7),end:sqlite3_column_int64(rows,8),completed:time)
            let turn = text(2)
            let evidence:Evidence?
            let result:String
            if sqlite3_column_int(rows,4) != 0 || status == "failed" {
                result = "这轮执行失败，尚无成功结果"
                evidence = nil
            } else if ["interrupted","cancelled","canceled"].contains(status) {
                result = "这轮执行已中断"
                evidence = nil
            } else if status == "completed" {
                evidence = loc.evidence(for:turn)
                guard let fact = evidence?.localSummary, fact != title else { continue }
                result = fact
            } else { continue }
            seen.insert(chat)
            end = max(end,time)
            let topic = WorkTopic(chat:chat,title:title,result:result)
            candidates.append(ReviewCandidate(topic:topic,turn:turn,evidence:evidence))
        }
        return ReviewPeriod(returned:Date(timeIntervalSince1970:returned),start:Date(timeIntervalSince1970:first),
                            end:Date(timeIntervalSince1970:end),candidates:candidates)
    }
}
