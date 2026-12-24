import AppKit
import ServiceManagement
import SwiftUI

@main
@MainActor
final class QuotaBar: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        // Only an explicit request changes this user's login item. Normal launches
        // respect any later change made in the menu or in System Settings.
        if let command = CommandLine.arguments.dropFirst().first,
           command == "--enable-login" || command == "--login-status" {
            let service = SMAppService.mainApp
            if command == "--enable-login", service.status != .enabled, service.status != .requiresApproval {
                do { try service.register() }
                catch {
                    print("Registration failed: \(error as NSError)")
                    exit(1)
                }
            }
            switch service.status {
            case .enabled: print("enabled")
            case .requiresApproval: print("requiresApproval")
            case .notRegistered: print("notRegistered")
            case .notFound: print("notFound")
            @unknown default: print("unknown")
            }
            return
        }
        let app = NSApplication.shared
        let delegate = QuotaBar()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let meter = Meter(client: CodexClient(), login: LoginMonitor())
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var strip: WindowStrip?
    private var temporaryCompact = false
    private var currentIcon = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.autosaveName = "CodexQuotaMenu"
        guard let button = status.button else { return }
        button.target = self
        button.action = #selector(toggle(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel("Codex 剩余额度")
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = true
        meter.didChange = { [weak self] in self?.render() }
        let events = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            events.addObserver(self, selector: #selector(sleep), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            events.addObserver(self, selector: #selector(wake), name: name, object: nil)
        }
        strip = WindowStrip(meter: meter) { [weak self] in self?.settings() }
        meter.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        strip?.stop()
        meter.stop()
        NSStatusBar.system.removeStatusItem(status)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { showPanel() }
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        temporaryCompact = false
        strip?.focusChanged()
        render()
    }

    @objc private func sleep() {
        popover.performClose(nil)
        strip?.suspend(true)
        meter.sleep()
    }

    @objc private func wake() {
        strip?.suspend(false)
        meter.wake()
        render()
    }

    private func render() {
        guard let button = status.button else { return }
        let style = temporaryCompact && meter.style == .inline ? DisplayStyle.compact : meter.style
        let now = Date()
        let data = meter.quota
        let problem = meter.problem != nil
        let key = [style.rawValue, data.short?.percentage(at: now) ?? "", data.week?.percentage(at: now) ?? "",
                   problem ? "!" : ""].joined(separator: "/")
        if key != currentIcon {
            currentIcon = key
            button.image = MenuImage.render(quota: data, style: style, warning: problem, now: now)
            if style == .inline {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in self?.checkSpace() }
            }
        }
        button.toolTip = meter.tooltip
        button.setAccessibilityValue(meter.tooltip)
    }

    private func checkSpace() {
        guard meter.style == .inline, !temporaryCompact, let window = status.button?.window,
              let screen = window.screen ?? NSScreen.main,
              let available = screen.auxiliaryTopRightArea else { return }
        if window.frame.width > 0 && window.frame.minX < available.minX {
            temporaryCompact = true
            render()
        }
    }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        strip?.closeDetails()
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if popover.isShown { popover.performClose(nil) }
            settings()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = status.button else { return }
        meter.opened()
        let view = MeterPanel(meter: meter, onSettings: { [weak self] in self?.settings() },
                              onUsage: { [weak self] in self?.openUsage() })
        let host = NSHostingController(rootView: view)
        popover.contentViewController = host
        popover.contentSize = host.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        status.button?.highlight(false)
        popover.contentViewController = nil
    }

    private func settings() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, to parent: NSMenu, _ action: Selector?, _ checked: Bool = false,
                 key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            if checked { item.state = .on }
            parent.addItem(item)
            return item
        }

        let reload = add("立即刷新", to: menu, #selector(reload), key: "r")
        reload.isEnabled = !meter.refreshing
        reload.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(.separator())
        add("显示窗口底部浮条", to: menu, #selector(toggleStrip), strip?.enabled == true)
        if strip?.enabled == true {
            let hint = add("单击看重置时间，拖动可移位", to: menu, nil)
            hint.isEnabled = false
            add("按住 ⌥ 临时穿透", to: menu, nil).isEnabled = false
            add("恢复浮条位置", to: menu, #selector(restoreStrip))
        }
        menu.addItem(.separator())
        let display = NSMenu()
        let current = temporaryCompact && meter.style == .inline ? DisplayStyle.compact : meter.style
        for style in DisplayStyle.allCases {
            let subitem = add(style.title, to: display, #selector(changeStyle(_:)), style == current)
            subitem.representedObject = style.rawValue
        }
        add("菜单栏显示", to: menu, nil).submenu = display
        let frequency = NSMenu()
        for seconds in Meter.intervals {
            let title = seconds == 30 ? "30 秒" : "\(seconds / 60) 分钟"
            add(title, to: frequency, #selector(changeInterval(_:)), meter.interval == seconds).tag = seconds
        }
        add("自动刷新", to: menu, nil).submenu = frequency
        let state = SMAppService.mainApp.status
        add(state == .requiresApproval ? "在系统设置中允许登录时打开…" : "登录时打开",
            to: menu, #selector(toggleLogin), state == .enabled)
        menu.addItem(.separator())
        add("退出 Codex 余量", to: menu, #selector(quit), key: "q")
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func changeStyle(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let choice = DisplayStyle(rawValue: raw) else { return }
        temporaryCompact = false
        meter.setStyle(choice)
    }
    @objc private func changeInterval(_ item: NSMenuItem) { meter.setInterval(item.tag) }
    @objc private func toggleStrip() {
        if let strip { strip.setEnabled(!strip.enabled) }
    }
    @objc private func restoreStrip() { strip?.restorePosition() }
    @objc private func reload() { meter.refresh(forceReconnect: true) }
    @objc private func quit() { NSApp.terminate(nil) }

    private func openUsage() {
        guard let page = URL(string: "https://chatgpt.com/codex/settings/usage") else { return }
        popover.performClose(nil)
        NSWorkspace.shared.open(page)
    }

    @objc private func toggleLogin() {
        Task { @MainActor in
            let service = SMAppService.mainApp
            do {
                switch service.status {
                case .enabled: try await service.unregister()
                case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
                default:
                    try service.register()
                    if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "无法更改登录项"
                alert.informativeText = "可将应用移到“应用程序”文件夹后重试，或在“系统设置 → 通用 → 登录项与扩展”中添加。"
                alert.addButton(withTitle: "好")
                alert.addButton(withTitle: "打开登录项")
                if alert.runModal() == .alertSecondButtonReturn { SMAppService.openSystemSettingsLoginItems() }
            }
        }
    }
}
