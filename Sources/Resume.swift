import Foundation
import Combine

final class Resume: ObservableObject {
    typealias Reader = (Date) throws -> ReviewPeriod?
    typealias Generator = (CloudMode, ReviewCandidate) async throws -> CitedSummary?
    private struct Saved: Codable {
        var processed = Date.distantPast
        var review: WorkReview?
    }
    @Published private(set) var review: WorkReview?
    @Published private(set) var expanded = false
    @Published private(set) var mode: CloudMode
    @Published private(set) var encouragement: Bool
    @Published private(set) var cloudNotice: String
    @Published private(set) var idlePhrase: String?
    private let defaults: UserDefaults
    private let read: Reader
    private let generate: Generator
    private var saved: Saved
    private var visible = false, hovered = false, focused = false
    private var available = false, idle = false
    private var pending: WorkReview?
    private var job: Task<Void,Never>?
    private var nextRead = Date.distantPast
    private var phraseTime = Date.distantPast
    private var cloudRevision = 0
    var changed: (() -> Void)?
    var didSaveSettings: (() -> Void)?
    var needsConsent: Bool { !defaults.bool(forKey:"reviewCloudConsent") }
    var footerHeight: Int {
        let notice = cloudNotice.isEmpty ? 0 : 24
        guard let review else { return notice + (idlePhrase == nil ? 0 : 31) }
        return notice + 39 + (expanded ? min(5,review.topics.count)*34 : (review.summary.count<=28 ? 20 : 38))
    }
    init(defaults: UserDefaults = .standard,
         read: @escaping Reader = WorkHistory(home:FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")).next,
         generate: @escaping Generator = Resume.generate) {
        self.defaults=defaults; self.read=read; self.generate=generate
        if defaults === UserDefaults.standard && defaults.object(forKey:"summaryMode") == nil,
           let trial=defaults.persistentDomain(forName:"local.codexnote.resume-trial") {
            for key in ["summaryMode","recentWorkCloud","resumeEncouragement"] where defaults.object(forKey:key)==nil {
                if let value=trial[key] { defaults.set(value,forKey:key) }
            }
        }
        mode = defaults.string(forKey:"summaryMode").flatMap(CloudMode.init(rawValue:)) ?? (defaults.bool(forKey:"recentWorkCloud") ? .personal : .local)
        encouragement = defaults.bool(forKey:"resumeEncouragement")
        cloudNotice = defaults.string(forKey:"reviewCloudNotice") ?? ""
        saved = defaults.data(forKey:"workReview.v1").flatMap { try? JSONDecoder().decode(Saved.self,from:$0) } ?? Saved()
        review = saved.review
    }
    static func generate(mode:CloudMode, item:ReviewCandidate) async throws -> CitedSummary? {
        guard let evidence=item.evidence else { return nil }
        switch mode {
        case .trial:
            guard let access=TrialAccess.current else { throw CloudIssue("尚未导入试用邀请") }
            return try await access.summarize(turn:item.topic.chat+"/"+item.turn,evidence:evidence)
        case .personal: return try await ResumeCloud.summarize(title:item.topic.title,evidence:evidence)
        case .local: return nil
        }
    }
    private func persist() { defaults.set(try? JSONEncoder().encode(saved),forKey:"workReview.v1") }
    func notice(_ message:String) {
        guard cloudNotice != message else { return }
        cloudNotice=message; defaults.set(message,forKey:"reviewCloudNotice"); changed?()
    }
    func settings(mode:CloudMode,encouragement:Bool,retry:Bool=false) {
        cloudRevision += 1
        self.mode=mode; self.encouragement=encouragement
        defaults.set(mode.rawValue,forKey:"summaryMode")
        defaults.set(encouragement,forKey:"resumeEncouragement")
        defaults.set(mode != .local,forKey:"reviewCloudConsent")
        notice(""); updatePhrase()
    }
    func opened() { visible=true; nextRead = .distantPast; updatePhrase() }
    func closed() {
        visible=false; hovered=false; focused=false; expanded=false
        deliverPending(); updatePhrase(); changed?()
    }
    func hold(hover:Bool?=nil,focus:Bool?=nil) {
        if let hover { hovered=hover }; if let focus { focused=focus }
        deliverPending()
    }
    func toggle() {
        guard var current=review else { return }
        expanded.toggle()
        if expanded && !current.read {
            current.read=true; review=current
            if saved.review?.returned==current.returned { saved.review=current; persist() }
        }
        changed?()
    }
    private func deliverPending() {
        guard available, !(visible && (hovered || focused)), let next=pending else { return }
        pending=nil; review=next; expanded=false; updatePhrase(); changed?()
    }
    private func updatePhrase() {
        let phrases=["挑一件小事，慢慢做。","喝口水，给脑袋放个小假。","抬头看看窗外，回来再说。","想到哪儿，就先记在哪儿。"]
        var next=idlePhrase
        if visible && available && idle && review==nil && encouragement {
            if next==nil || Date().timeIntervalSince(phraseTime)>=300 {
                next=phrases.filter { $0 != idlePhrase }.randomElement(); phraseTime=Date()
            }
        } else { next=nil }
        if next != idlePhrase { idlePhrase=next; changed?() }
    }
    func refresh(rows:[Entry],available:Bool) {
        self.available=available; idle=rows.isEmpty; deliverPending(); updatePhrase()
        guard available, job==nil, Date()>=nextRead else { return }
        nextRead=Date().addingTimeInterval(5)
        let watermark=saved.processed, reader=read
        job=Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.job=nil }
            guard let segment=try? await Task.detached(priority:.utility,operation:{try reader(watermark)}).value,
                  self.available, segment.returned>self.saved.processed else { return }
            self.saved.processed=segment.returned
            var topics=segment.candidates.map(\.topic)
            guard !topics.isEmpty else { self.persist(); return }
            var next=WorkReview(returned:segment.returned,start:segment.start,end:segment.end,topics:topics)
            // Persist the local outcome before the first paid request. A crash or
            // relaunch can display it without spending this segment's quota again.
            self.saved.review=next; self.persist()
            let revision=self.cloudRevision
            if self.mode != .local && self.defaults.bool(forKey:"reviewCloudConsent") {
                var warning=""
                for (i,item) in segment.candidates.prefix(3).enumerated() {
                    guard self.cloudRevision==revision, self.available else { break }
                    guard let e=item.evidence,!e.sentences.isEmpty else { continue }
                    do {
                        let answer=try await self.generate(self.mode,item)
                        guard self.cloudRevision==revision else { break }
                        if let fact=answer?.checked(against:e) { topics[i].result=fact }
                    } catch {
                        warning=(error as? CloudIssue)?.message ?? ((error as? ResumeCloud.ResponseError)?.status==401 ? "服务端拒绝此密钥" : "云端摘要暂不可用")
                        break
                    }
                }
                if self.cloudRevision==revision {
                    self.notice(warning.isEmpty ? "" : warning+"，本次回顾保留本地结果")
                    next.topics=topics
                }
            }
            self.saved.review=next; self.persist()
            self.pending=next
            self.deliverPending()
        }
    }
}
