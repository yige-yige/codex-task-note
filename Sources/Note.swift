import AppKit
import SwiftUI

private struct DragArea: NSViewRepresentable {
    final class Grip: NSView {
        private var grab: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { grab = event.locationInWindow }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let grab else { return }
            let point = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(NSPoint(x: point.x - grab.x, y: point.y - grab.y))
        }
        override func mouseUp(with event: NSEvent) { grab = nil }
    }
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) {}
}

private struct TaskRow: View {
    let row: Entry
    let now: Date
    let store: Store
    @State private var hovering = false
    @FocusState private var focus: Int?

    var body: some View {
        HStack(spacing: 4) {
            Button { store.open(row) } label: {
                HStack(spacing: 12) {
                    Text(row.title).font(.system(size: 13, weight: .medium))
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 5) {
                        Circle().fill(row.isComplete ? Color.orange : Color.blue).frame(width: 6, height: 6)
                        Text(row.statusLabel).font(.system(size: 12))
                    }.frame(width: 89, alignment: .leading)
                    Text(row.elapsed(at: now.timeIntervalSince1970)).monospacedDigit()
                        .font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).focused($focus, equals: 1).help(row.title)
            if row.needsReview {
                Button { store.choose(.nextStep, for: row) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "bookmark")
                        Text("待推进")
                    }.font(.system(size: 11)).fixedSize()
                        .opacity(hovering || focus != nil ? 1 : 0)
                        .frame(width: 56, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).focused($focus, equals: 3)
                    .accessibilityLabel("待推进").help("待推进")
            } else { Color.clear.frame(width: 56) }
            if row.isComplete {
                Button { store.choose(.end, for: row) } label: {
                    Image(systemName: "checkmark.circle").font(.system(size: 16))
                        .opacity(hovering || focus != nil ? 1 : 0).frame(width: 23, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).focused($focus, equals: 2)
                    .accessibilityLabel("结束本轮").help("结束本轮")
            } else { Color.clear.frame(width: 23) }
        }.padding(.leading, 14).padding(.trailing, 9).frame(height: 36)
            .background(hovering ? Color.primary.opacity(0.045) : .clear)
            .contentShape(Rectangle()).onHover { hovering = $0 }
    }
}

struct Note: View {
    @ObservedObject var store: Store
    let pin: () -> Void
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("任务便利贴").font(.system(size: 14, weight: .semibold))
                    .allowsHitTesting(false)
                if !store.available, store.lastSync != nil {
                    TimelineView(.everyMinute) { clock in
                        Text(store.syncLabel(at:clock.date) ?? "").font(.caption)
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                if store.pinned {
                    DragArea().frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityHidden(true)
                } else { Spacer() }
                Button(action: pin) {
                    Image(systemName: store.pinned ? "pin.fill" : "pin")
                        .rotationEffect(.degrees(store.pinned ? 0 : 32)).frame(width: 26, height: 28)
                }.buttonStyle(.plain).accessibilityLabel(store.pinned ? "取消固定并收起" : "固定便利贴")
                    .help(store.pinned ? "取消固定并收起" : "固定便利贴")
                Menu {
                    Button("AI摘要设置") { ResumeSettings.show(store) }
                    Button("退出便利贴") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多操作")
            }.padding(.horizontal, 14).frame(height: 42)

            Divider().padding(.horizontal, 12)
            if store.rows.isEmpty {
                Text(store.lastSync == nil ? "正在连接 Codex…" : "没有待处理或进行中的任务")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    ScrollView {
                        VStack(spacing: 0) {
                            taskRows(store.reviews, at: tick.date)
                            if !store.nextSteps.isEmpty {
                                Button(action: store.toggleNextStepGroup) {
                                    HStack(spacing: 7) {
                                        Image(systemName: "bookmark.fill")
                                        Text("待推进下一步 · \(store.nextSteps.count)")
                                        Spacer()
                                        Image(systemName: store.nextStepExpanded ? "chevron.down" : "chevron.right")
                                    }.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                                        .padding(.horizontal, 14).frame(height: 36).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .accessibilityValue(store.nextStepExpanded ? "已展开" : "已折叠")
                                if store.nextStepExpanded { taskRows(store.nextSteps, at: tick.date) }
                            }
                            taskRows(store.running, at: tick.date)
                        }.padding(.vertical, 4)
                    }
                }
            }
            CloudStatus(resume:store.resume)
            ResumeFooter(store: store, resume: store.resume)
        }
        .foregroundStyle(.primary)
        .background(scheme == .dark ? Color(red: 0.19, green: 0.18, blue: 0.16) : Color(red: 1, green: 0.982, blue: 0.89))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.13), lineWidth: 1))
        .padding(1)
    }
    private func taskRows(_ entries: [Entry], at date: Date) -> some View {
        ForEach(entries) { row in
            TaskRow(row: row, now: store.displayTime(date), store: store).disabled(!store.available).id(row.turn + row.statusLabel)
        }
    }

}
