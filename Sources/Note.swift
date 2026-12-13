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

// The visible grip sits inside the rounded corners, beyond AppKit's edge hit area.
private struct ResizeCorner: NSViewRepresentable {
    final class Grip: NSView {
        private var anchor: (point: NSPoint, frame: NSRect)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? StickyPanel else { return }
            anchor = (panel.convertPoint(toScreen: event.locationInWindow), panel.frame)
            panel.resizingCorner = true
        }

        override func mouseDragged(with event: NSEvent) {
            guard let window, let anchor else { return }
            let mouse = window.convertPoint(toScreen: event.locationInWindow)
            let frame = anchor.frame
            let width = min(window.maxSize.width, max(window.minSize.width, frame.width + mouse.x - anchor.point.x))
            let height = min(window.maxSize.height, max(window.minSize.height, frame.height - mouse.y + anchor.point.y))
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
        }

        override func mouseUp(with event: NSEvent) {
            guard let panel = window as? StickyPanel, let anchor else { return }
            self.anchor = nil
            panel.resizingCorner = false
            panel.didResizeCorner?(anchor.frame.size)
        }
    }

    func makeNSView(context: Context) -> Grip {
        let grip = Grip()
        grip.toolTip = "拖动调整窗口大小"
        return grip
    }
    func updateNSView(_ view: Grip, context: Context) {}
}

private struct TaskRow: View {
    let row: Entry
    let now: Date
    let store: Store
    @State private var hovering = false
    @FocusState private var focus: Int?

    let compact: Bool

    private var title: some View {
        Text(row.title).font(.system(size: 13, weight: .medium))
            .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var status: some View {
        HStack(spacing: 5) {
            Circle().fill(row.nextStep ? Color.green : row.isComplete ? Color.orange : Color.blue)
                .frame(width: 6, height: 6)
            Text(row.statusLabel).font(.system(size: 12))
        }.fixedSize().frame(width: 86, alignment: .leading)
    }

    private var elapsed: some View {
        Text(row.elapsed(at: now.timeIntervalSince1970))
            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            .lineLimit(1).frame(width: 62, alignment: .trailing)
    }

    var body: some View {
        let actionsVisible = row.isComplete && (hovering || focus != nil)
        HStack(spacing: 0) {
            Button { store.open(row) } label: {
                HStack(spacing: 8) {
                    if compact {
                        VStack(alignment: .leading, spacing: 3) {
                            title
                            status
                        }
                    } else {
                        title
                        status
                    }
                    if !actionsVisible { elapsed }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).focused($focus, equals: 1).help(row.title)
            if actionsVisible {
                HStack(spacing: 2) {
                    if row.needsReview {
                        Button { store.choose(.nextStep, for: row) } label: {
                            Image(systemName: "bookmark").frame(width: 30, height: 30).contentShape(Rectangle())
                        }.focused($focus, equals: 2).accessibilityLabel("待推进下一步").help("待推进下一步")
                    }
                    Button { store.choose(.end, for: row) } label: {
                        Image(systemName: "checkmark.circle").frame(width: 30, height: 30).contentShape(Rectangle())
                    }.focused($focus, equals: 3).accessibilityLabel("结束本轮").help("结束本轮")
                }.font(.system(size: 15)).buttonStyle(.plain)
                    .frame(width: 70, alignment: .trailing)
            }
        }.padding(.horizontal, 14).frame(height: compact ? 52 : 36)
            .background(hovering ? Color.primary.opacity(0.045) : .clear)
            .contentShape(Rectangle()).onHover { hovering = $0 }
    }
}

struct Note: View {
    @ObservedObject var store: Store
    static let compactWidth: CGFloat = 380
    let pin: () -> Void
    var resetSize: () -> Void = {}
    @Environment(\.colorScheme) var scheme
    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width + 2 < Self.compactWidth
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("任务便利贴").font(.system(size: 14, weight: .semibold))
                        .fixedSize().allowsHitTesting(false)
                    if !store.available, store.lastSync != nil {
                        TimelineView(.everyMinute) { clock in
                            Text(store.syncLabel(at:clock.date) ?? "").font(.caption)
                                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                                .help(store.syncLabel(at: clock.date) ?? "")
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
                        Button("恢复默认大小", action: resetSize)
                        Button("工作回顾设置…") { ResumeSettings.show(store) }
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
                                taskRows(store.reviews, at: tick.date, compact: compact)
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
                                    if store.nextStepExpanded { taskRows(store.nextSteps, at: tick.date, compact: compact) }
                                }
                                taskRows(store.running, at: tick.date, compact: compact)
                            }.padding(.vertical, 4)
                        }
                    }
                }
                ResumeFooter(store: store, resume: store.resume, availableHeight: geometry.size.height)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .foregroundStyle(.primary)
        .background(scheme == .dark ? Color(red: 0.19, green: 0.18, blue: 0.16) : Color(red: 1, green: 0.982, blue: 0.89))
        .clipShape(RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.primary.opacity(0.13), lineWidth: 1))
        .overlay(alignment: .bottomTrailing) {
            ResizeCorner().frame(width: 20, height: 20)
                .overlay {
                    Image(systemName: "line.diagonal").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary).allowsHitTesting(false).accessibilityHidden(true)
                }
        }
        .padding(1)
    }
    private func taskRows(_ entries: [Entry], at date: Date, compact: Bool) -> some View {
        ForEach(entries) { row in
            TaskRow(row: row, now: store.displayTime(date), store: store, compact: compact).disabled(!store.available).id(row.turn + row.statusLabel)
        }
    }

}
