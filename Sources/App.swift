import AppKit
import SwiftUI

final class StickyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var escape: (() -> Void)?
    var resizingCorner = false
    var didResizeCorner: ((NSSize) -> Void)?
    override func cancelOperation(_ sender: Any?) { escape?() }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store: Store
    init(store: Store = Store()) { self.store = store }
    let panel = StickyPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 104),
                            styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: true)
    private(set) var item: NSStatusItem!
    private var timer: Timer?
    private var externalClick: Any?
    private var internalClick: Any?
    private var movingProgrammatically = false
    private var requestedWidth: CGFloat {
        let saved = UserDefaults.standard.double(forKey: "noteWidth")
        return saved > 0 ? saved : 420
    }
    private var requestedHeight: CGFloat { UserDefaults.standard.double(forKey: "noteHeight") }
    private var resizeStart: NSSize?

    func windowWillStartLiveResize(_ notification: Notification) {
        resizeStart = panel.frame.size
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let previous = resizeStart else { return }
        resizeStart = nil
        saveSize(previous: previous)
    }

    private func saveSize(previous: NSSize) {
        let size = panel.frame.size
        if size.width != previous.width { UserDefaults.standard.set(size.width, forKey: "noteWidth") }
        if size.height != previous.height { UserDefaults.standard.set(size.height, forKey: "noteHeight") }
        sizeAndClamp()
        if store.pinned { rememberPosition() }
    }

    private func resetSize() {
        UserDefaults.standard.removeObject(forKey: "noteWidth")
        UserDefaults.standard.removeObject(forKey: "noteHeight")
        sizeAndClamp()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.title = store.menuText
        panel.title = "任务便利贴"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.didResizeCorner = { [weak self] size in self?.saveSize(previous: size) }
        panel.escape = { [weak self] in self?.closePanel() }
        let host = NSHostingView(rootView: Note(store: store, pin: { [weak self] in self?.togglePin() },
                                                resetSize: { [weak self] in self?.resetSize() }))
        host.sizingOptions = []
        panel.contentView = host
        store.resume.changed = { [weak self] in self?.render() }
        store.resume.didSaveSettings = { [weak self] in
            guard let self else { return }
            if !self.panel.isVisible { self.show(pinned:self.store.pinned) }
            self.store.refreshResume()
        }
        store.updated = { [weak self] in self?.render() }
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(activeChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        externalClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hideIfTemporary() }
        internalClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if let self, event.window !== self.panel, event.window !== self.item.button?.window { self.hideIfTemporary() }
            return event
        }
        store.refresh()
        timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.store.refresh() }
        RunLoop.main.add(timer!, forMode: .common)
        if store.pinned { show(pinned: true) }
    }

    private func render() {
        let title = store.menuText
        if item.button?.title != title { item.button?.title = title }
        if panel.isVisible { sizeAndClamp() }
    }

    private func screenAtPointer() -> NSScreen {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private func sizeAndClamp(screen given: NSScreen? = nil, topLeft: NSPoint? = nil) {
        guard resizeStart == nil, !panel.resizingCorner, !panel.inLiveResize, !NSScreen.screens.isEmpty else { return }
        let screen = given ?? panel.screen ?? screenAtPointer()
        let rect = screen.visibleFrame.insetBy(dx: 6, dy: 6)
        let top = topLeft ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        let minimumHeight: CGFloat = store.resume.review == nil ? 110 : 190
        panel.minSize = NSSize(width: min(300, rect.width), height: min(minimumHeight, rect.height))
        if panel.maxSize != rect.size { panel.maxSize = rect.size }
        let width = min(max(requestedWidth, panel.minSize.width), rect.width)
        let compact = width < Note.compactWidth
        let rowHeight = compact ? 52 : 36
        let autoHeight = 53 + max(1, min(9, store.visibleRowCount)) * rowHeight
            + store.resume.footerHeight(compact: compact)
        let desired = requestedHeight > 0 ? requestedHeight : CGFloat(autoHeight)
        let height = min(rect.height, max(panel.minSize.height, desired))
        let x = min(max(top.x, rect.minX), rect.maxX - width)
        let y = min(max(top.y, rect.minY + height), rect.maxY) - height
        let frame = NSRect(x: x, y: y, width: width, height: height)
        if panel.frame != frame {
            movingProgrammatically = true
            panel.setFrame(frame, display: true)
            movingProgrammatically = false
        }
    }

    private func show(pinned: Bool) {
        store.resume.opened()
        var screen = screenAtPointer()
        let bounds = screen.visibleFrame
        var point = NSPoint(x: bounds.maxX - requestedWidth - 14, y: bounds.maxY - 10)
        if pinned, let value = UserDefaults.standard.string(forKey: "position") {
            let saved = NSPointFromString(value)
            if let found = NSScreen.screens.first(where: { $0.frame.contains(saved) }) {
                screen = found
                point = saved
            }
        } else if !pinned, let button = item.button, let window = button.window {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            point = NSPoint(x: anchor.midX - requestedWidth / 2, y: anchor.minY - 4)
        }
        sizeAndClamp(screen: screen, topLeft: point)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    @objc private func togglePanel() {
        if panel.isVisible { closePanel() } else { show(pinned: store.pinned) }
    }
    private func togglePin() {
        if store.pinned { closePanel(); return }
        store.pinned = true
        UserDefaults.standard.set(true, forKey: "pinned")
        show(pinned: true)
        rememberPosition()
    }
    private func closePanel() {
        if store.pinned {
            rememberPosition()
            store.pinned = false
            UserDefaults.standard.set(false, forKey: "pinned")
        }
        store.resume.closed()
        panel.orderOut(nil)
    }
    private func rememberPosition() {
        let point = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(point), forKey: "position")
    }
    func windowDidMove(_ notification: Notification) {
        if store.pinned && !movingProgrammatically && resizeStart == nil && !panel.resizingCorner {
            rememberPosition()
        }
    }
    private func hideIfTemporary() {
        if !store.pinned && panel.isVisible { store.resume.closed(); panel.orderOut(nil) }
    }
    @objc private func activeChanged(_ notification: Notification) {
        if (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid() {
            hideIfTemporary()
        }
    }
    @objc private func screensChanged() { if panel.isVisible { sizeAndClamp() } }
    @objc private func waking() { store.refresh() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(pinned: store.pinned)
        return true
    }
}

