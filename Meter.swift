import AppKit
import Combine

@MainActor
final class Meter: NSObject, ObservableObject {
    @Published private(set) var quota = Quota()
    @Published private(set) var updated: Date?
    @Published private(set) var problem: QuotaError?
    @Published private(set) var refreshing = false
    @Published private(set) var switching = false
    @Published private(set) var style: DisplayStyle
    @Published private(set) var interval: Int
    static let intervals = [30, 60, 180, 300]

    var didChange: (() -> Void)?
    private let client: CodexClient
    private let login: LoginMonitor
    private let prefs: UserDefaults
    private var timer: Timer?
    private var paused = false
    private var failures = 0

    init(client: CodexClient, login: LoginMonitor, prefs: UserDefaults = .standard) {
        self.client = client
        self.login = login
        self.prefs = prefs
        style = DisplayStyle(rawValue: prefs.string(forKey: "display") ?? "") ?? .icon
        let saved = prefs.integer(forKey: "interval")
        interval = Self.intervals.contains(saved) ? saved : 30
        super.init()
        login.onChange = { [weak self] in self?.loginChanged() }
        client.onAccountChange = { [weak self] in
            guard let self, !self.login.check() else { return }
            self.loginChanged(reconnect: false)
        }
        client.onResult = { [weak self] result in self?.received(result) }
        client.onChange = { [weak self] quota in
            guard let self, !self.refreshing, !self.switching, !self.paused, !self.login.check() else { return }
            // Partial notifications trigger a full read, never mix snapshots.
            if quota.short == nil || quota.week == nil { self.refresh() }
            else { self.received(.success(quota)) }
        }
    }

    func start() {
        login.start()
        if !switching { refresh() }
    }

    func stop() {
        paused = true
        timer?.invalidate()
        login.stop()
        client.stop()
    }

    func setStyle(_ value: DisplayStyle) {
        style = value
        prefs.set(value.rawValue, forKey: "display")
        didChange?()
    }

    func setInterval(_ value: Int) {
        guard Self.intervals.contains(value) else { return }
        interval = value
        prefs.set(value, forKey: "interval")
        refresh()
    }

    func sleep() {
        paused = true
        timer?.invalidate()
        client.stop()
        refreshing = false
    }

    func wake() {
        paused = false
        refresh()
    }

    private func loginChanged(reconnect: Bool = true) {
        timer?.invalidate()
        if reconnect { client.stop() }
        quota = Quota()
        updated = nil
        problem = nil
        refreshing = false
        failures = 0
        switching = true
        didChange?()
        // Allow a logout followed immediately by a login to finish.
        if !paused { schedule(after: 0.55) }
    }

    func refresh(forceReconnect: Bool = false) {
        guard !paused, !login.check(), !refreshing else { return }
        timer?.invalidate()
        // For Keychain-only installs there may be no file event at all.
        // Obtain a fresh login from Codex on every query in that case.
        if forceReconnect || (!login.hasFile && !switching) { client.stop() }
        refreshing = true
        didChange?()
        client.read()
    }

    func opened() {
        guard !login.check(), !switching else { return }
        if problem != nil || updated.map({ Date().timeIntervalSince($0) > 5 }) != false {
            refresh()
        }
    }

    private func received(_ result: Result<Quota, QuotaError>) {
        guard !paused, !login.check() else { return }
        refreshing = false
        switching = false
        let now = Date()
        switch result {
        case .success(let reading):
            failures = 0
            quota = reading
            updated = now
            problem = nil
        case .failure(let error):
            failures = min(failures + 1, 6)
            problem = error
            if error.clearReading || !login.hasFile {
                quota = Quota()
                updated = nil
            }
        }
        didChange?()
        let delay = min(300, interval * (1 << max(0, failures - 1)))
        let untilReset = quota.nextReset(after: now).map { $0.timeIntervalSince(now) + 0.25 }
        schedule(after: min(TimeInterval(delay), untilReset ?? .infinity))
    }

    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        let next = Timer(timeInterval: delay, target: self, selector: #selector(tick), userInfo: nil, repeats: false)
        next.tolerance = delay < 5 ? 0 : 0.5
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    @objc private func tick() { refresh() }

    var tooltip: String {
        if switching { return "Codex · 正在读取新登录的额度" }
        let now = Date()
        var lines = ["Codex 剩余额度"]
        for (title, window) in [("5 小时", quota.short), ("每周", quota.week)] {
            let value = window?.percentage(at: now) ?? "—"
            var line = "\(title)  \(value)"
            if let reset = window?.resetDate, reset > now {
                line += "  ·  \(LocalTime.reset(reset, now: now)) 重置"
            }
            lines.append(line)
        }
        if let problem { lines.append(problem.label) }
        if let updated { lines.append("上次更新  " + LocalTime.clock(updated, seconds: true)) }
        return lines.joined(separator: "\n")
    }
}
