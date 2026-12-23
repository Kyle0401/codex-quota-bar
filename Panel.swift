import SwiftUI

private struct RingMark: View {
    let outer: Color
    let inner: Color
    let values: [Int?]
    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                let tint = i == 0 ? outer : inner
                let ring = Circle().inset(by: i == 0 ? 1.8 : 6.4)
                ring.stroke(tint.opacity(0.18), lineWidth: 2.9)
                ring.trim(from: 0, to: CGFloat(values[i] ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

private struct PanelButton: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovered ? Color.primary : Color.secondary)
            .frame(width: 27, height: 27)
            .contentShape(Circle())
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.15 : hovered ? 0.08 : 0)))
            .onHover { hovered = $0 }
    }
}

private struct LimitRow: View {
    let title: String
    let symbol: String
    let window: UsageWindow?
    let accent: Color
    let now: Date
    let loading: Bool
    let disabled: Bool

    @ViewBuilder var resetLine: some View {
        if let date = window?.resetDate, date > now {
            Text("\(LocalTime.reset(date, now: now)) 重置")
            Spacer(minLength: 5)
            Text(LocalTime.countdown(to: date, now: now))
        } else if window?.resetDate != nil {
            Text("已到重置时间，等待新额度")
        } else if window?.usedPercent != nil {
            Text("暂无重置时间")
        } else {
            Text(loading ? "正在读取…" : "暂无数据")
        }
    }

    var body: some View {
        let value = window?.remaining(at: now)
        let tint = disabled ? Color.secondary : (value ?? 100) <= 10 ? Color.red : (value ?? 100) <= 20 ? Color.orange : accent
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 17).foregroundStyle(tint)
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(value.map { "\($0)%" } ?? "—")
                    .font(.system(size: 23, weight: .semibold, design: .rounded))
                    .foregroundStyle((value ?? 100) <= 20 ? tint : .primary)
                    .monospacedDigit()
            }
            .frame(height: 25)
            GeometryReader { proxy in
                Capsule().fill(Color.primary.opacity(0.09))
                if let value, value > 0 {
                    Capsule().fill(tint)
                        .frame(width: max(2, proxy.size.width * CGFloat(value) / 100))
                }
            }
            .frame(height: 7)
            HStack(spacing: 0) { resetLine }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .monospacedDigit().lineLimit(1)
                .frame(height: 17)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MeterPanel: View {
    @ObservedObject var meter: Meter
    let onSettings: () -> Void
    let onUsage: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var now = Date()
    @State private var hoverLink = false

    var body: some View {
        let mint = scheme == .dark ? Color(red: 0.25, green: 0.83, blue: 0.71)
                                   : Color(red: 0.02, green: 0.58, blue: 0.48)
        let blue = scheme == .dark ? Color(red: 0.43, green: 0.67, blue: 1)
                                   : Color(red: 0.19, green: 0.46, blue: 0.9)
        let loading = meter.refreshing || meter.switching
        let dimmed = meter.problem != nil
        let active = meter.quota
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RingMark(outer: dimmed ? .secondary : mint, inner: dimmed ? .secondary : blue,
                         values: [active.short?.remaining(at: now), active.week?.remaining(at: now)])
                Text("Codex 剩余额度")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button { meter.refresh(forceReconnect: true) } label: {
                    if loading {
                        ProgressView().controlSize(.small).frame(width: 15, height: 15)
                    } else {
                        Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .medium))
                    }
                }
                .buttonStyle(PanelButton()).disabled(loading)
                .keyboardShortcut("r", modifiers: .command)
                .help("立即刷新并重新读取当前登录").accessibilityLabel("立即刷新")
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
                }
                .buttonStyle(PanelButton())
                .help("显示、刷新与登录设置").accessibilityLabel("设置")
            }
            .frame(height: 30)
            .padding(.bottom, 13)
            Divider()
            VStack(spacing: 21) {
                LimitRow(title: "5 小时", symbol: "clock", window: active.short,
                         accent: mint, now: now, loading: loading, disabled: dimmed)
                LimitRow(title: "每周", symbol: "calendar", window: active.week,
                         accent: blue, now: now, loading: loading, disabled: dimmed)
            }
            .padding(.vertical, 17)
            .opacity(dimmed && meter.updated != nil ? 0.68 : 1)
            Divider()
            HStack(spacing: 6) {
                if let problem = meter.problem {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(problem.label).minimumScaleFactor(0.86)
                        if let date = meter.updated {
                            Text("上次更新 " + LocalTime.clock(date, seconds: true))
                                .font(.system(size: 10)).monospacedDigit()
                        }
                    }
                } else {
                    Circle().fill(loading ? Color.secondary : mint).frame(width: 6, height: 6)
                    if meter.switching { Text("正在切换账号…") }
                    else if loading { Text("正在更新…") }
                    else if let date = meter.updated {
                        Text("更新于 " + LocalTime.clock(date, seconds: true)).monospacedDigit()
                    } else { Text("等待读取") }
                }
                Spacer(minLength: 2)
                Button(action: onUsage) {
                    HStack(spacing: 3) {
                        Text("用量详情")
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }
                    .contentShape(Rectangle())
                    .foregroundStyle(hoverLink ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("在浏览器中打开 Codex 用量页，显示浏览器当前账号")
                .onHover { hoverLink = $0 }
            }
            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            .frame(height: 30).padding(.top, 6)
        }
        .padding(.horizontal, 19).padding(.top, 15).padding(.bottom, 9)
        .frame(width: 322)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { now = Date() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                now = Date()
            }
        }
    }
}
