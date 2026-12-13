import AppKit
import SwiftUI
import SQLite3

let fm=FileManager.default
let tmp=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at:tmp,withIntermediateDirectories:true)
defer { try? fm.removeItem(at:tmp) }
let suite=UUID().uuidString
let prefs=UserDefaults(suiteName:suite)!
defer { prefs.removePersistentDomain(forName:suite) }

func sql(_ name:String,_ query:String) {
    var db:OpaquePointer?
    precondition(sqlite3_open(tmp.appendingPathComponent(name+".sqlite").path,&db)==SQLITE_OK)
    defer { sqlite3_close(db) }
    precondition(sqlite3_exec(db,query,nil,nil,nil)==SQLITE_OK,String(cString:sqlite3_errmsg(db)))
}
sql("state_5","CREATE TABLE threads(id,name,title,first_user_message,archived,originator,source,attached_thread_parent_id,rollout_path)")
sql("thread_history_1","CREATE TABLE thread_items(thread_id,item_type,created_at_ms); CREATE TABLE thread_turns(thread_id,turn_id,rollout_ordinal,status,error_json,completed_at,rollout_byte_offset,rollout_end_byte_offset,first_user_item_id)")
let base=Int(Date().timeIntervalSince1970)-20000
func action(_ chat:String,_ seconds:Int,_ type:String="userMessage") {
    sql("thread_history_1","INSERT INTO thread_items VALUES ('\(chat)','\(type)',\((base+seconds)*1000))")
}
func chat(_ title:String)->String {
    let id=UUID().uuidString
    sql("state_5","INSERT INTO threads VALUES ('\(id)','\(title)','','',0,'Codex Desktop','vscode',NULL,'\(tmp.path)/\(id)')")
    return id
}
func finish(_ id:String,_ text:String,_ seconds:Int) throws {
    let turn=UUID().uuidString, file=tmp.appendingPathComponent(id)
    var data=(try? Data(contentsOf:file)) ?? Data()
    let start=data.count
    for event in [["type":"task_started","turn_id":turn],["type":"user_message","message":"请核对结果"],["type":"task_complete","turn_id":turn,"last_agent_message":text]] {
        data += try JSONSerialization.data(withJSONObject:["type":"event_msg","payload":event])+Data([10])
    }
    try data.write(to:file)
    sql("thread_history_1","INSERT INTO thread_turns VALUES ('\(id)','\(turn)',\(seconds),'completed',NULL,\(base+seconds),\(start),\(data.count),'user')")
}
func spin(_ seconds:Double) {RunLoop.main.run(until:Date().addingTimeInterval(seconds))}
func wait(_ name:String,_ condition:()->Bool) {
    let limit=Date().addingTimeInterval(4)
    while !condition() && Date()<limit {spin(0.02)}
    precondition(condition(),name)
}
let a=chat("官网文案"), b=chat("安装测试"), c=chat("访谈研究")
action(b,-9000)
action(a,0)
action(c,120)
action(a,140)
try finish(a,"产品页已上线。",200)
try finish(b,"DMG 已发布，M2 首次打开时被系统拦截。",340)
try finish(c,"我建议先访谈三位试用用户。",300)
action(a,3800,"agentMessage")
let history=WorkHistory(home:tmp)
let earlier=try history.next(after:.distantPast)
precondition(earlier?.candidates.isEmpty==true,"后台不能触发本工作段")
action(c,3740) // exactly 60 minutes since the last user message
let period=try history.next(after:.distantPast)!
precondition(Set(period.candidates.map(\.topic.chat))==Set([a,b,c]))
precondition(period.start.timeIntervalSince1970==Double(base))
precondition(period.end.timeIntervalSince1970==Double(base+340))
precondition(period.candidates.contains{$0.topic.result.contains("我建议")})
var calls=0
let resume=Resume(defaults:prefs,read:history.next,generate:{ _,item in
    calls += 1
    let s=item.evidence!.sentences[0]
    return CitedSummary(sentence:s,evidenceIDs:[0],quotes:[s])
})
resume.settings(mode:.personal,encouragement:true)
let file=tmp.appendingPathComponent("store.json")
let store=Store(file:file,resume:resume)
let row=Entry(id:a,turn:"live",title:"官网文案",start:Date().timeIntervalSince1970-581,duration:581)
try store.accept([row])
wait("面板关闭也生成"){resume.review?.topics.count==3}
precondition(calls==3 && resume.review?.read==false && store.pendingCount==1)
let screenshots=CommandLine.arguments.dropFirst().first
func frame(_ name:String, width: CGFloat = 420, height: CGFloat? = nil) throws {
    guard let screenshots else {return}
    let dir=URL(fileURLWithPath:screenshots)
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    let host=NSHostingView(rootView:Note(store:store,pin:{}).preferredColorScheme(.light))
    host.sizingOptions = []
    let size = NSSize(width: width, height: height ?? CGFloat(89 + resume.footerHeight(compact: width < Note.compactWidth)))
    let window = StickyPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
    window.contentView=host
    host.layoutSubtreeIfNeeded();window.displayIfNeeded()
    precondition(host.bounds.size == size)
    let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
    host.cacheDisplay(in:host.bounds,to:rep)
    try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
}
precondition(resume.review?.summary == "DMG 已发布，M2 首次打开时被系统拦截。")
let markdown = "## 3. 百度地图商业化产品 | 广告变现产品，收获取决于是否通过审核"
precondition(Evidence(request: "", final: markdown) == nil)
let prose = Evidence(request: "", final: markdown + "\n1. **产品页已上线**。")
precondition(prose?.localSummary == "产品页已上线")
var longReview = resume.review!
longReview.topics = [WorkTopic(chat: a, title: "安装测试", result: "## 3. 已完成安装包的构建和下载测试，但在尚未安装过本应用的设备上首次打开仍被拦截")]
precondition(longReview.summary.count <= 32 && !longReview.summary.contains("已完成"))
precondition(longReview.topics[0].displayResult.hasPrefix("已完成"))
precondition(longReview.topics[0].displayResult.hasSuffix("仍被拦截"))
if screenshots != nil {
    let more = [Entry(id:b, turn:"long", title:"排查 Anti-gravity 客户端连接问题",start:row.start, duration:10),
                Entry(id:c, turn:"running", title:"核对产品摘要显示逻辑", start:row.start, duration:nil)]
    try store.accept([row] + more)
    try frame("04-窄窗口", width: 300, height: 294)
    try frame("05-宽窗口", width: 510, height: 225)
    try store.accept([row])
}
resume.opened(); try frame("01-未读")
resume.toggle();try frame("02-已读展开")
try frame("06-最小展开", width: 300, height: 190)
resume.toggle();try frame("03-已读收起")
precondition(resume.review?.read==true && !resume.expanded)
for i in 0..<10 {
    action(c,3750+i*3)
    resume.opened(); store.refreshResume();spin(0.05)
}
precondition(calls==3 && resume.idlePhrase==nil)
let restored=Resume(defaults:prefs,read:history.next,generate:{_,_ in fatalError("重复云调用")})
restored.opened();restored.refresh(rows:[],available:true);spin(0.1)
precondition(restored.review==resume.review)
resume.hold(hover:true);resume.hold(focus:true)
try finish(c,"已整理四篇论文的方法。",3810)
action(c,8000)
let old=resume.review
resume.opened();store.refreshResume()
wait("下一段生成"){calls==4}
spin(0.15)
precondition(resume.review==old)
resume.hold(hover:false);precondition(resume.review==old)
resume.hold(focus:false)
precondition(resume.review != old && resume.review?.read==false)
let last=resume.review
store.invalidate();precondition(store.rows==[row] && resume.review==last && store.lastSync != nil)
try store.accept([]);precondition(store.available && store.pendingCount==0 && resume.review==last)
action(c,12000) // No supported outcome in the preceding period.
resume.opened();store.refreshResume();spin(0.2)
precondition(calls==4 && resume.review==last)
print("通过：60 分钟边界、先前创建的对话、三主题及建议、后台消息、持续工作去重、静默生成、已读持久化、悬停与焦点延后、断连重连、空段保留。")
