import Foundation

/// Decode only the two time windows. Account details, credits and tokens are never stored.
struct UsageWindow: Decodable, Equatable {
    let usedPercent: Double?
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var resetDate: Date? {
        guard let seconds = resetsAt, seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    func remaining(at now: Date) -> Int? {
        guard let usedPercent, usedPercent.isFinite else { return nil }
        // Never carry a reading across a reset boundary, or assume a full refill.
        if let resetDate, resetDate <= now { return nil }
        let left = max(0, min(100, 100 - usedPercent))
        return Int(left.rounded())
    }

    func percentage(at now: Date) -> String {
        remaining(at: now).map { "\($0)%" } ?? "—"
    }
}

private struct Bucket: Decodable {
    let limitId: String?
    let primary: UsageWindow?
    let secondary: UsageWindow?
}

struct Quota: Decodable, Equatable {
    var short: UsageWindow?
    var week: UsageWindow?

    init(short: UsageWindow? = nil, week: UsageWindow? = nil) {
        self.short = short
        self.week = week
    }

    // The named bucket takes precedence over the legacy single-bucket view.
    private struct Buckets: Decodable { let codex: Bucket? }
    private enum CodingKeys: CodingKey { case rateLimitsByLimitId, rateLimits }
    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        let map = try data.decodeIfPresent(Buckets.self, forKey: .rateLimitsByLimitId)
        let bucket = try map?.codex ?? data.decodeIfPresent(Bucket.self, forKey: .rateLimits)
        guard let bucket, bucket.limitId == nil || bucket.limitId == "codex" else { return }
        for window in [bucket.primary, bucket.secondary].compactMap({$0}) {
            switch window.windowDurationMins {
            case 300: short = window
            case 10_080: week = window
            default: break
            }
        }
    }
    var hasUsage: Bool { short?.usedPercent != nil || week?.usedPercent != nil }
    func nextReset(after date: Date) -> Date? {
        [short?.resetDate, week?.resetDate].compactMap { $0 }.filter { $0 > date }.min()
    }
}

enum QuotaError: Error, Equatable {
    case missingCLI, failedToStart, reconnect, timeout, signIn, unavailable, noWindows

    var label: String {
        switch self {
        case .missingCLI: return "找不到 Codex，请安装或更新客户端"
        case .failedToStart: return "无法启动 Codex，请检查客户端"
        case .reconnect: return "Codex 连接中断，稍后重试"
        case .timeout: return "读取超时，请检查网络"
        case .signIn: return "请在 Codex 中用 ChatGPT 账号登录"
        case .unavailable: return "未能更新，请检查网络或登录状态"
        case .noWindows: return "当前账号未返回这两项额度"
        }
    }
    var clearReading: Bool {
        self == .signIn || self == .noWindows
    }

    static func fromRPC(_ message: String) -> QuotaError {
        let lower = message.lowercased()
        return ["unauthorized", "401", "not logged", "sign in", "log in", "login required", "not authenticated",
                "requires chatgpt", "requires a chatgpt", "authentication required", "api key", "api-key"]
            .contains(where: { lower.contains($0) }) ? .signIn : .unavailable
    }
}

enum DisplayStyle: String, CaseIterable {
    case icon, inline, compact, short, week
    var title: String {
        switch self {
        case .icon: return "仅双环图标"
        case .inline: return "两项并排"
        case .compact: return "双行紧凑"
        case .short: return "仅 5 小时"
        case .week: return "仅每周"
        }
    }
}

enum LocalTime {
    static func clock(_ date: Date, seconds: Bool = false) -> String {
        let d = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .second], from: date)
        let time = String(format: "%02d:%02d", d.hour ?? 0, d.minute ?? 0)
        return seconds ? time + String(format: ":%02d", d.second ?? 0) : time
    }

    static func reset(_ date: Date, now: Date) -> String {
        let calendar = Calendar.autoupdatingCurrent
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: date)).day
        let day: String
        switch days {
        case 0: day = "今天"
        case 1: day = "明天"
        default: day = "\(calendar.component(.month, from: date)) 月 \(calendar.component(.day, from: date)) 日"
        }
        return "\(day) \(clock(date))"
    }

    static func countdown(to date: Date, now: Date) -> String {
        let seconds = max(0, Int(ceil(date.timeIntervalSince(now))))
        let days = seconds / 86400
        let hours = seconds / 3600 % 24
        let mins = seconds / 60 % 60
        if days > 0 { return "\(days) 天 \(hours) 小时后" }
        if hours > 0 { return "\(hours) 小时 \(mins) 分后" }
        if mins > 0 { return "\(mins) 分 \(seconds % 60) 秒后" }
        return "\(seconds) 秒后"
    }
}
