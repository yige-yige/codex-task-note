import Foundation

struct TurnLocation: Codable, Equatable {
    let file: String
    let start, end: Int64
    let completed: Double

    // The history index uses an inclusive start and an exclusive end offset.
    func excerpts(for turn: String) -> (request: String, final: String)? {
        guard start >= 0, end > start, let file = FileHandle(forReadingAtPath: file) else { return nil }
        defer { try? file.close() }
        func records(_ offset: Int64, _ length: Int64) throws -> [Data.SubSequence] {
            try file.seek(toOffset: UInt64(offset))
            let bytes = try file.read(upToCount: Int(length)) ?? Data()
            return bytes.split(separator: 10)
        }
        func event(_ line: Data.SubSequence?) -> [String: Any]? {
            guard let line, let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  json["type"] as? String == "event_msg" else { return nil }
            return json["payload"] as? [String: Any]
        }
        do {
            let length = min(end-start, 131072)
            let head = try records(start, length)
            let tail = try records(end-length, length)
            guard let first = event(head.first), first["type"] as? String == "task_started",
                  first["turn_id"] as? String == turn, let last = event(tail.last),
                  last["turn_id"] as? String == turn, last["type"] as? String == "task_complete",
                  let answer = last["last_agent_message"] as? String else { return nil }
            let request = head.compactMap { line -> String? in
                if let payload = event(line), payload["type"] as? String == "user_message" {
                    return payload["message"] as? String
                }
                guard let item = try? JSONSerialization.jsonObject(with:Data(line)) as? [String:Any],
                      item["type"] as? String == "response_item", let payload = item["payload"] as? [String:Any],
                      payload["type"] as? String == "message", payload["role"] as? String == "user",
                      let content = payload["content"] as? [[String:Any]] else { return nil }
                return content.compactMap { part -> String? in
                    guard part["type"] as? String == "input_text", let text = part["text"] as? String,
                          !text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("<") else { return nil }
                    return text
                }.first
            }.first
            return (request ?? "", answer)
        } catch { return nil }
    }
    func evidence(for turn: String, previous: TurnLocation? = nil, previousTurn: String? = nil) -> Evidence? {
        guard let text = excerpts(for: turn) else { return nil }
        if let evidence = Evidence(request: text.request, final: text.final) { return evidence }
        // Read at most the immediately preceding turn, and only for an explicit generic result.
        let generic = text.final.trimmingCharacters(in: CharacterSet(charactersIn:" 。！!\n"))
        guard ["已经改好了","已改好","改好了","已完成","已经完成","已修复"].contains(generic),
              let previous, let previousTurn, let prior = previous.excerpts(for: previousTurn),
              let object = Evidence.units(prior.request).first, object.count <= 36 else { return nil }
        return Evidence(request:text.request, final:generic, previousRequest:object)
    }

}

struct Evidence {
    let request: String
    let sentences: [String]
    var previousRequest: String? = nil
    var localArtifact: String? = nil
    private init(request: String, sentences: [String], previousRequest: String) {
        self.request = Self.units(request).first ?? ""
        self.sentences = sentences
        self.previousRequest = previousRequest
    }
    init(request: String, final: String, previousRequest: String) {
        self.init(request:request,sentences:[final],previousRequest:previousRequest)
    }

    // Only complete, short prose units. Never send fenced code, paths, URLs,
    // assignments or token-like strings. Drop the entire unit on uncertainty.
    static func safe(_ s: String) -> Bool {
        let forbidden = #"(?i)(https?://|[/\\]|@|[<>{}`=]|(?:api.?key|secret|password|bearer|token|密钥|密码|令牌|凭据)|(?:sk-|gh[pousr]_|akia|xox[baprs]-)|[a-zA-Z0-9_+\-]{20,}|\d{8,})"#
        return !s.isEmpty && s.range(of: forbidden, options: .regularExpression) == nil
    }
    static func units(_ text: String) -> [String] {
        var out = [String](), fenced = false
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { fenced.toggle(); continue }
            guard !fenced, !line.hasPrefix("    "), !line.hasPrefix("\t"), safe(trimmed) else { continue }
            for part in trimmed.components(separatedBy: "。") {
                let s = part.trimmingCharacters(in: CharacterSet(charactersIn: " *-\t"))
                if (4...72).contains(s.count), safe(s) { out.append(s) }
            }
        }
        return out
    }
    static func cleanProse(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?m)^\s*(?:#{1,6}\s+)?(?:[0-9]{1,3}[.、)]\s+|[-+*]\s+)?"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    init?(request: String, final: String) {
        self.request = Self.units(request).first ?? ""
        // A fenced plaintext brief is itself a deliverable. Describe its subject and
        // constraints locally; instructions and illustrative outcomes never become evidence of execution.
        let lines = final.trimmingCharacters(in:.whitespacesAndNewlines).components(separatedBy:.newlines)
        if lines.first == "```text", lines.last == "```", lines.count >= 5,
           let opening = lines[1].components(separatedBy:"。").first, Self.safe(opening),
           opening.range(of:#"^请(修改|开发|实现|设计|制作|更新|改进)"#,options:.regularExpression) != nil {
            let headings = lines.filter { $0.range(of:#"^[一二三四五六七八九十]+、.{2,30}$"#,options:.regularExpression) != nil }
            if headings.count >= 2 {
                var subject = String(opening.dropFirst(3)).trimmingCharacters(in:.whitespaces)
                for divider in ["现有的","现有","中的"] {
                    if let tail = subject.components(separatedBy:divider).last, tail != subject, tail.count >= 4 { subject = tail; break }
                }
                let detail = headings.map { String($0.drop(while:{$0 != "、"}).dropFirst()) }.first {
                    Self.safe($0) && $0.range(of:"最多|至少|不超过|只支持|仅支持",options:.regularExpression) != nil
                }
                sentences = []
                localArtifact = subject + "的开发要求已整理" + (detail.map { "，其中要求" + $0 } ?? "")
                return
            }
        }
        var candidates = [String]()
        var fenced = false
        for line in final.components(separatedBy:.newlines) {
            let clean = line.trimmingCharacters(in:.whitespaces)
            if clean.hasPrefix("```") || clean.hasPrefix("~~~") { fenced.toggle(); continue }
            guard !fenced, !line.hasPrefix("    "), !line.hasPrefix("\t"), !clean.hasPrefix(">"), !clean.hasPrefix("|") else { continue }
            // Section titles and table fragments are topics, not outcomes.
            guard clean.range(of: #"^#{1,6}\s|[|｜]"#, options: .regularExpression) == nil else { continue }
            // Strip citation links entirely before filtering individual sentences.
            let prose = clean.replacingOccurrences(of:#"\[[^\]]*\]\(https?://[^)]*\)"#,with:"",options:.regularExpression)
                .replacingOccurrences(of:"**",with:"")
            for original in Self.units(Self.cleanProse(prose)) {
                let hypothetical = #"(拟稿|台词|话术|转述|假设|例如|比如|可以说|据说|如果|预计|可能|是否|会带|下一步我|我将|计划|拟于|将会|打算|草稿|发言|[？?])"#
                if Self.interpretation(original) != nil { candidates.append(original); continue }
                guard original.range(of:hypothetical,options:.regularExpression) == nil,
                      !original.contains("“"), !original.contains("”"),
                      Self.isResult(original) else { continue }
                candidates.append(original)
            }
        }
        sentences = Array(candidates.prefix(6))
        if sentences.isEmpty { return nil }
    }

    // A recommendation or assessment is a result of advice work. Keep its modality.
    static func interpretation(_ text:String) -> String? {
        if text.contains("？") || text.contains("?") || text.range(of:"拟稿|假设|台词|示例|可以说|例如|比如",options:.regularExpression) != nil { return nil }
        if text.hasPrefix("结合"), let range = text.range(of:#"，我(?:会)?把.{1,6}定位为「"#,options:.regularExpression),
           text.hasSuffix("」") {
            let subject = String(text[range.upperBound...].dropLast())
            guard !subject.isEmpty else { return nil }
            let context = String(text[..<range.lowerBound])
            if context.contains("HR"), subject.hasSuffix("岗") {
                return "按 HR 的描述，更像" + subject
            }
            return context + "，初步判断为" + subject
        }
        if let scope = text.range(of:#"^如果你想先做一个自己能用、也能让(.+?)试用的\s*(.+?)，我建议(.+)$"#,options:.regularExpression), scope == text.startIndex..<text.endIndex {
            return text.replacingOccurrences(of:#"^如果你想先做一个自己能用、也能让(.+?)试用的\s*(.+?)，我建议(.+)$"#,with:"$2建议$3，供自己和$1试用",options:.regularExpression)
        }
        if text.hasPrefix("我建议") || text.hasPrefix("建议优先") || text.contains("，我建议") {
            guard !text.contains("“"), !text.contains("」") else { return nil }
            return text.replacingOccurrences(of:"如果你想先做一个",with:"若要做")
                .replacingOccurrences(of:"自己能用、也能让",with:"自用并供")
                .replacingOccurrences(of:"，我建议",with:"，建议")
        }
        return nil
    }

    static func concise(_ text:String) -> String {
        if let assessment = interpretation(text) { return assessment }
        var result = displayFact(text) ?? text
        let changes = [
            (#"「([^「」]{1,30})」通过了(.{0,8})签名验证"#, "$1通过$2签名验证"),
            (#"主程序仅包含 ([^，。；]+) 架构"#, "主程序仅含 $1"),
            (#"未覆盖 ([A-Za-z0-9-]+) 芯片（[a-zA-Z0-9_-]+）"#, "未覆盖 $1")
        ]
        for (pattern,replacement) in changes {
            result = result.replacingOccurrences(of:pattern,with:replacement,options:.regularExpression)
        }
        return result
    }
    var localSummary: String? {
        if let localArtifact { return localArtifact }
        guard previousRequest == nil else { return nil }
        let first = sentences.first(where:{ Self.interpretation($0) != nil }) ?? sentences.first
        guard let first else { return nil }
        let lead = Self.concise(first)
        if Self.interpretation(first) == nil, let next = sentences.dropFirst().first,
           next.range(of:"仅含|仅包含|尚未|未覆盖|仍未|但|例外",options:.regularExpression) != nil {
            let combined = lead + "；" + Self.concise(next)
            if combined.count <= 62 { return combined }
        }
        return lead
    }

    static func isResult(_ text: String) -> Bool {
        if displayFact(text) != nil { return true }
        return text.range(of: #"(通过|未通过|包含|仅含|未覆盖|不含|未包含|已发布|被.*拦截|仍被|仍受阻|缺少.*权限|已上线|已生成|已更新|尚未|仍未|验证成功|验证失败|未验证|不支持|没有|仅支持|验证通过)"#, options:.regularExpression) != nil
    }
    // Keep quantities, objects and polarity attached to their predicates.
    // Only transform standalone declarative clauses, never arbitrary substrings.
    static func displayFact(_ sentence: String) -> String? {
        let parts = sentence.components(separatedBy: CharacterSet(charactersIn: "，；,;"))
        let object = #"[\p{Han}A-Za-z0-9][\p{Han}A-Za-z0-9 ·-]{1,20}"#
        let verb = "(核实|核对|整理|修复|完成|确认|验证|定位|汇总|导出|合并|提交|筛选|归档|发布|测试|标注)"
        var result = [String]()
        for part in parts {
            let clause = part.trimmingCharacters(in: .whitespaces)
            if clause.range(of: "^(?:已经|已)" + verb + "(" + object + ")$", options: .regularExpression) != nil {
                result.append(clause.replacingOccurrences(of: "^(?:已经|已)" + verb + "(.+)$", with: "$2已$1", options: .regularExpression))
            } else if clause.range(of: "^" + object + "(?:已经|已|尚未|待)(?:核完|核实|核对|整理|修复|完成|确认|验证|定位|汇总|导出|合并|提交|筛选|归档|发布|测试|标注)$", options: .regularExpression) != nil {
                result.append(clause.replacingOccurrences(of: "尚未确认$", with: "待确认", options: .regularExpression)
                    .replacingOccurrences(of: "已经", with: "已"))
            } else {
                return nil
            }
        }
        return result.joined(separator: "，")
    }
}

struct CitedSummary: Codable {
    let sentence: String
    let evidenceIDs: [Int]
    var quotes: [String]? = nil

    func checked(against evidence: Evidence) -> String? {
        guard !evidenceIDs.isEmpty, evidenceIDs.allSatisfy(evidence.sentences.indices.contains),
              Set(evidenceIDs).count == evidenceIDs.count, sentence.count <= 120 else { return nil }
        let cited = evidenceIDs.map { evidence.sentences[$0] }
        guard quotes == cited else { return nil }
        let result = sentence.trimmingCharacters(in:CharacterSet(charactersIn:" 。\n"))
        guard Evidence.safe(result) else { return nil }
        // Verify entire assertions. A model may select or reorder evidence, but cannot drop
        // a qualification, exception or negation inside one assertion.
        let forms = [cited, cited.map { Evidence.displayFact($0) ?? $0 }, cited.map(Evidence.concise)]
        for form in forms {
            for joiner in ["，","；","。","、","；另，"] where result == form.joined(separator:joiner) { return cited.map(Evidence.concise).joined(separator:joiner) }
        }
        // Permit short reformulations with equivalent predicates and the same ordered
        // content. Keep numbers, objects, comparisons, attribution and negation intact.
        func canonical(_ input:String) -> String {
            var value = input
            for (from,to) in [("如果","若"),("如需","若要"),("推荐","建议"),("起步","开始"),
                              ("尚未","未"),("还没有","未"),("只包含","仅含"),("仅包含","仅含"),
                              ("初步判断为","更像"),("通过了","通过"),("已经","已")] {
                value = value.replacingOccurrences(of:from,with:to)
            }
            return value.components(separatedBy:.whitespacesAndNewlines).joined()
                .replacingOccurrences(of:#"[，；。、「」]"#,with:"",options:.regularExpression)
        }
        if forms.contains(where:{ canonical($0.joined(separator:"，")) == canonical(result) }) { return result }
        return nil
    }
}
