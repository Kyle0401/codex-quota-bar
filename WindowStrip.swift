import AppKit
import SwiftUI

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class DragSurface: NSView {
    var move: ((NSPoint, Bool) -> Void)?
    var showSettings: (() -> Void)?
    var clicked: (() -> Void)?
    private var gesture: StripGesture?
    var dragging: Bool { gesture != nil }

    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func rightMouseDown(with event: NSEvent) { showSettings?() }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        gesture = StripGesture(down: window.convertPoint(toScreen: event.locationInWindow),
                               origin: window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let firstMove = gesture?.moved == nil
        if let origin = gesture?.step(window.convertPoint(toScreen: event.locationInWindow)) {
            if firstMove { NSCursor.closedHand.push() }
            move?(origin, false)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let gesture else { return }
        cancel()
        if let origin = gesture.moved {
            move?(origin, true)
        } else {
            clicked?()
        }
    }
    func cancel() {
        if gesture?.moved != nil { NSCursor.pop() }
        gesture = nil
    }
}

/// A separate, non-activating AppKit panel. Read only the frontmost app's
/// window geometry. Never capture a screen, query controls, or inject input.
@MainActor
final class WindowStrip: NSObject {
    private let panel: PassivePanel
    private let meter: Meter
    private var details: PassivePanel?
    private var outsideClick: Any?
    private let surface = DragSurface(frame: NSRect(origin: .zero, size: StripLayout.size))
    private let defaults: UserDefaults
    private(set) var enabled: Bool
    private var layout: StripLayout
    private var timer: Timer?
    private var pid: pid_t?
    private var host: CGRect?
    private var nextScan: TimeInterval = 0
    private var asleep = false
    private let workspace = NSWorkspace.shared
    private var frontObserver: NSKeyValueObservation?
    private var focusRetry: Timer?
    private var releasedSince: TimeInterval?

    init(meter: Meter, defaults: UserDefaults = .standard, onSettings: @escaping () -> Void) {
        self.meter = meter
        self.defaults = defaults
        enabled = defaults.object(forKey: "stripEnabled") as? Bool ?? true
        if let fraction = defaults.object(forKey: "stripX") as? Double {
            layout = StripLayout(fraction: fraction, bottom: defaults.double(forKey: "stripY"))
        } else { layout = .initial }

        panel = PassivePanel(contentRect: NSRect(origin: .zero, size: StripLayout.size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "Codex 余量浮条"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.isMovable = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.ignoresMouseEvents = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        let view = NSHostingView(rootView: StripView(meter: meter))
        view.frame = surface.bounds
        view.autoresizingMask = [.width, .height]
        surface.addSubview(view)
        surface.showSettings = { [weak self] in
            self?.closeDetails()
            onSettings()
        }
        surface.clicked = { [weak self] in self?.toggleDetails() }
        surface.move = { [weak self] origin, finished in self?.move(origin: origin, save: finished) }
        panel.contentView = surface
        for event in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                      NSWorkspace.didUnhideApplicationNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(focusChanged),
                                                      name: event, object: nil)
        }
        // A workspace notification can arrive before frontmostApplication changes,
        // especially while restoring a fullscreen Space. Observe the property too.
        frontObserver = workspace.observe(\.frontmostApplication, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { [weak self] in self?.focusChanged() }
        }
        focusChanged()
    }

    private func toggleDetails() {
        if details != nil { closeDetails(); return }
        guard let host else { return }
        meter.opened()
        let frame = StripLayout.detailsFrame(for: panel.frame, inside: host)
        let card = PassivePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        card.title = "额度重置时间"
        card.hidesOnDeactivate = false
        card.isReleasedWhenClosed = false
        card.level = .floating
        card.isMovable = false
        card.isOpaque = false
        card.backgroundColor = .clear
        card.collectionBehavior = panel.collectionBehavior
        card.hasShadow = true
        card.animationBehavior = .none
        card.isExcludedFromWindowsMenu = true
        card.contentView = NSHostingView(rootView: ResetDetails(meter: meter) { [weak self] in self?.closeDetails() })
        card.setFrame(frame, display: true)
        details = card
        panel.addChildWindow(card, ordered: .above)
        card.orderFrontRegardless()
        // Only observe that an outside mouse-down occurred while expanded.
        // No keyboard event or clicked content is collected.
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closeDetails()
        }
    }

    func closeDetails() {
        if let observer = outsideClick { NSEvent.removeMonitor(observer); outsideClick = nil }
        if let card = details {
            panel.removeChildWindow(card)
            card.orderOut(nil)
            card.contentView = nil
            details = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        defaults.set(enabled, forKey: "stripEnabled")
        focusChanged()
    }

    func restorePosition() {
        defaults.removeObject(forKey: "stripX")
        defaults.removeObject(forKey: "stripY")
        layout = .initial
        focusChanged()
    }

    private func move(origin: NSPoint, save: Bool) {
        guard let host else { return }
        closeDetails()
        layout = .forDrag(origin: origin, in: host)
        panel.setFrame(layout.frame(in: host), display: true)
        if save {
            defaults.set(layout.fraction, forKey: "stripX")
            defaults.set(layout.bottom, forKey: "stripY")
        }
    }

    func suspend(_ value: Bool) {
        asleep = value
        focusChanged()
    }

    func stop() {
        frontObserver?.invalidate()
        frontObserver = nil
        suspend(true)
        workspace.notificationCenter.removeObserver(self)
    }

    private func hide() {
        closeDetails()
        if panel.isVisible { panel.orderOut(nil) }
        host = nil
        surface.cancel()
        panel.ignoresMouseEvents = false
    }

    @objc func focusChanged() {
        timer?.invalidate()
        timer = nil
        pid = nil
        focusRetry?.invalidate()
        focusRetry = nil
        guard enabled, !asleep else { hide(); return }
        guard let front = workspace.frontmostApplication, front.bundleIdentifier == "com.openai.codex" else {
            hide()
            // Keep a low-frequency fallback even if macOS misses an activation.
            // This path only checks app identity and never enumerates other windows.
            let retry = Timer(timeInterval: 1.5, target: self, selector: #selector(recheckFocus),
                              userInfo: nil, repeats: true)
            retry.tolerance = 0.2
            focusRetry = retry
            RunLoop.main.add(retry, forMode: .common)
            return
        }
        pid = front.processIdentifier
        nextScan = 0
        let clock = Timer(timeInterval: 0.1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        clock.tolerance = 0.025
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
        tick()
    }

    @objc private func recheckFocus() {
        if enabled && !asleep && pid == nil && workspace.frontmostApplication?.bundleIdentifier == "com.openai.codex" {
            focusChanged()
        }
    }

    @objc private func tick() {
        guard let pid else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if surface.dragging {
            // A Space transition can swallow mouse-up. Give queued events
            // time to land before discarding a gesture that has gone stale.
            if NSEvent.pressedMouseButtons & 1 == 1 { releasedSince = nil; return }
            guard let since = releasedSince else { releasedSince = now; return }
            if now - since < 0.5 { return }
            surface.cancel()
        }
        releasedSince = nil
        if now >= nextScan {
            guard workspace.frontmostApplication?.processIdentifier == pid else { focusChanged(); return }
            nextScan = now + (NSEvent.pressedMouseButtons & 1 == 1 ? 0.1 : 0.65)
            guard let (frame, onScreen) = Self.activeWindow(of: pid, stripNumber: panel.windowNumber) else {
                hide()
                return
            }
            host = frame
            let target = layout.frame(in: frame)
            if target != panel.frame { panel.setFrame(target, display: true) }
            // AppKit can still mark a window visible after it leaves the current Space.
            if !panel.isVisible || !onScreen {
                if panel.isVisible { panel.orderOut(nil) }
                panel.orderFrontRegardless()
            }
            if let details {
                let next = StripLayout.detailsFrame(for: target, inside: frame)
                if details.frame != next { details.setFrame(next, display: true) }
            }
        }
        guard panel.isVisible else { return }
        // The entire strip is draggable. Option temporarily exposes controls
        // underneath it. Do not change hit testing during a drag.
        let passThrough = NSEvent.modifierFlags.contains(.option)
        if passThrough && details != nil { closeDetails() }
        if panel.ignoresMouseEvents != passThrough { panel.ignoresMouseEvents = passThrough }
        let opacity: CGFloat = passThrough ? 0.13 : 1
        if panel.alphaValue != opacity { panel.alphaValue = opacity }
    }

    /// Window Server coordinates start at the top left of the main display.
    /// Ignore toolbars, the menu bar and other small auxiliary windows.
    private static func activeWindow(of pid: pid_t, stripNumber: Int) -> (CGRect, Bool)? {
        guard let top = NSScreen.screens.first?.frame.maxY,
              let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        let onScreen = entries.contains { ($0[kCGWindowNumber as String] as? Int) == stripNumber }
        for info in entries {
            guard info[kCGWindowOwnerPID as String] as? Int32 == pid,
                  info[kCGWindowLayer as String] as? Int == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 340, rect.height >= 260 else { continue }
            let window = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
            let regions = NSScreen.screens.map { $0.frame.intersection(window) }.filter { !$0.isNull }
            if let area = regions.max(by: { $0.width * $0.height < $1.width * $1.height }),
               area.width >= 220, area.height >= 70 { return (area, onScreen) }
        }
        return nil
    }
}
