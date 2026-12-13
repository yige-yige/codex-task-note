import SwiftUI
import AppKit

struct ResumeFooter: View {
    let store: Store
    @ObservedObject var resume: Resume
    let availableHeight: CGFloat
    @FocusState private var focused: String?

    var body: some View {
        if let review = resume.review {
            VStack(alignment: .leading, spacing: 0) {
                Divider()
                HStack(spacing: 6) {
                    Button { resume.toggle() } label: {
                        HStack(spacing: 6) {
                            Text("工作回顾").font(.system(size: 13, weight: .medium)).fixedSize()
                            if !review.read {
                                Circle().fill(Color.accentColor).frame(width: 6, height: 6).accessibilityLabel("未读")
                            }
                            Spacer(minLength: 0)
                            TimelineView(.everyMinute) { clock in
                                Text(review.period(now: clock.date)).font(.system(size: 11))
                                    .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                                    .help(review.period(now: clock.date))
                            }
                            Image(systemName: resume.expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }.frame(height: 30).contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focused, equals: "header")
                    if !resume.cloudNotice.isEmpty {
                        Button { ResumeSettings.show(store) } label: {
                            Image(systemName: "info.circle").foregroundStyle(.secondary)
                        }.buttonStyle(.plain).help(resume.cloudNotice).accessibilityLabel(resume.cloudNotice)
                    }
                }
                if resume.expanded {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(review.topics, id: \.chat) { topic in
                                Button { store.openTopic(topic) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack {
                                            Text(topic.title).font(.system(size: 12, weight: .medium))
                                                .lineLimit(1)
                                            Spacer()
                                            Image(systemName: "arrow.up.right").font(.system(size: 10))
                                        }.foregroundStyle(.secondary)
                                        Text(topic.displayResult).font(.system(size: 13)).lineSpacing(2)
                                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).focused($focused, equals: topic.chat)
                                    .help("在 Codex 中打开「" + topic.title + "」").disabled(!store.available)
                            }
                        }
                    }.frame(height: min(max(46, availableHeight - 142), CGFloat(min(3, review.topics.count) * 60)))
                } else {
                    Button { resume.toggle() } label: {
                        Text(review.summary).font(.system(size: 13)).lineSpacing(2)
                            .multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).focused($focused, equals: "preview").help("展开工作回顾")
                }
            }.padding(.horizontal, 14).padding(.bottom, 10)
                .contentShape(Rectangle()).onHover { resume.hold(hover: $0) }
                .onChange(of: focused) { _, value in resume.hold(focus: value != nil) }
                .onDisappear { resume.hold(hover: false, focus: false) }
        } else if let phrase = resume.idlePhrase {
            Divider().padding(.horizontal, 12)
            Text(phrase).font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 14).frame(height: 30)
        }
    }
}

final class NoteApplication: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           let editor = (event.window ?? keyWindow)?.firstResponder as? NSTextView,
           editor.isFieldEditor {
            var parent = editor.superview
            while let view = parent {
                if let field = view as? ResumeKeyField, field.handleShortcut(event, editor: editor) { return }
                parent = view.superview
            }
        }
        super.sendEvent(event)
    }
}

final class ResumeKeyField: NSSecureTextField {
    var pasteboard: NSPasteboard = .general

    func handleShortcut(_ event: NSEvent, editor: NSTextView) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": insertFromClipboard(editor); return true
        case "a": editor.selectAll(nil); return true
        default: return false
        }
    }

    @objc func pasteKey(_ sender: Any?) {
        selectText(nil)
        guard let editor = currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        insertFromClipboard(editor)
    }

    private func insertFromClipboard(_ editor: NSTextView) {
        guard let text = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            NSSound.beep()
            return
        }
        editor.insertText(text, replacementRange: editor.selectedRange())
    }
}
