import SwiftUI

struct StripView: View {
    @ObservedObject var meter: Meter
    @Environment(\.colorScheme) var scheme
    private var bright: Bool { scheme == .light }

    private func segment(_ title: String, _ value: Int?, _ accent: Color) -> some View {
        let color: Color = meter.problem != nil || value == nil ? .secondary :
            (value ?? 100) <= 10 ? .red : (value ?? 100) <= 20 ? .orange : accent
        return HStack(spacing: 4) {
            if meter.problem != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10)).foregroundStyle(.orange)
            } else {
                ZStack {
                    Circle().stroke(color.opacity(0.22), lineWidth: 2)
                    Circle().trim(from: 0, to: CGFloat(value ?? 0) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 9, height: 9)
                .padding(.trailing, 2)
            }
            Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
            Text(value.map { "\($0)%" } ?? "—")
                .monospacedDigit()
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(meter.problem != nil ? Color.secondary : Color.primary)
                .frame(minWidth: 28, alignment: .trailing)
        }
        .fixedSize()
    }

    var body: some View {
        let now = Date()
        let green = bright ? Color(red: 0.02, green: 0.57, blue: 0.46) :
                             Color(red: 0.24, green: 0.85, blue: 0.72)
        let blue = bright ? Color(red: 0.18, green: 0.43, blue: 0.92) :
                            Color(red: 0.41, green: 0.65, blue: 1)
        HStack(spacing: 8) {
            segment("5h", meter.quota.short?.remaining(at: now), green)
            Rectangle().fill(.primary.opacity(0.16)).frame(width: 1, height: 12)
            segment("周", meter.quota.week?.remaining(at: now), blue)
        }
        .frame(width: StripLayout.size.width, height: StripLayout.size.height)
        .background(Capsule().fill(Color(white: bright ? 0.986 : 0.18).opacity(0.97)))
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.65) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meter.tooltip)
    }
}

/// Anchor to the bottom so resizing the window does not change the offset from
/// the composer. Store horizontal placement as a fraction for different widths.
struct StripLayout {
    static let size = NSSize(width: 165, height: 25)
    let fraction: CGFloat?
    let bottom: CGFloat

    func frame(in host: CGRect) -> CGRect {
        let inset: CGFloat = 4
        let width = max(0, host.width - Self.size.width - 2 * inset)
        let start = host.minX + inset
        let center = host.midX + (host.width >= 910 ? 112 : 0)
        let x = fraction.map { start + width * $0 } ?? center - Self.size.width / 2
        let y = host.minY + bottom
        return CGRect(x: min(start + width, max(start, x)).rounded(),
                      y: min(host.maxY - inset - Self.size.height, max(host.minY + inset, y)).rounded(),
                      width: Self.size.width, height: Self.size.height)
    }

    static func forDrag(origin: NSPoint, in host: CGRect) -> StripLayout {
        let fraction = (origin.x - host.minX - 4) / max(1, host.width - size.width - 8)
        return StripLayout(fraction: min(1, max(0, fraction)),
                           bottom: min(host.height - size.height - 4, max(4, origin.y - host.minY)))
    }
    static let initial = StripLayout(fraction: nil, bottom: 6)
}

extension StripLayout {
    static let detailsSize = NSSize(width: 242, height: 123)
    static func detailsFrame(for anchor: CGRect, inside host: CGRect) -> CGRect {
        let size = detailsSize
        let x = min(host.maxX - size.width - 4, max(host.minX + 4, anchor.midX - size.width / 2))
        let above = anchor.maxY + 5
        let y = above + size.height <= host.maxY - 4 ? above : anchor.minY - size.height - 5
        return CGRect(origin: NSPoint(x: x.rounded(), y: max(host.minY + 4, y).rounded()), size: size)
    }
}

/// The four-point threshold prevents small hand movements from cancelling a click.
struct StripGesture {
    let down: NSPoint
    let origin: NSPoint
    private(set) var moved: NSPoint?

    init(down: NSPoint, origin: NSPoint) {
        self.down = down
        self.origin = origin
    }

    mutating func step(_ location: NSPoint) -> NSPoint? {
        let dx = location.x - down.x
        let dy = location.y - down.y
        if moved == nil && dx*dx + dy*dy < 16 { return nil }
        let newOrigin = NSPoint(x: origin.x + dx, y: origin.y + dy)
        moved = newOrigin
        return newOrigin
    }
}

struct ResetDetails: View {
    @ObservedObject var meter: Meter
    let close: () -> Void
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder
    private func row(_ name: String, _ icon: String, _ value: UsageWindow?, _ color: Color, now: Date) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 19)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(name).font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 3)
                    if let date = value?.resetDate, date > now {
                        Text(LocalTime.countdown(to: date, now: now))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                if let date = value?.resetDate, date > now {
                    let cal = Calendar.autoupdatingCurrent
                    let d = "\(cal.component(.month, from: date)) 月 \(cal.component(.day, from: date)) 日"
                    Text("\(d)  \(LocalTime.clock(date, seconds: true))")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                } else {
                    Text(meter.refreshing || meter.switching ? "正在读取…" : "暂无重置时间")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit().lineLimit(1)
        .frame(height: 39)
    }
    var body: some View {
        let bright = scheme == .light
        Button(action: close) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 9) {
                    row("5 小时重置", "clock", meter.quota.short, bright ? .teal : .mint, now: context.date)
                    Divider()
                    row("每周重置", "calendar", meter.quota.week, bright ? .blue : .cyan, now: context.date)
                }
                .padding(.horizontal, 15)
                .frame(width: StripLayout.detailsSize.width, height: StripLayout.detailsSize.height)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(white: bright ? 0.986 : 0.18).opacity(0.99)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.7))
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("单击收起重置时间")
    }
}
