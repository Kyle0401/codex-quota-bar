import AppKit

enum MenuImage {
    /// Template drawing lets macOS choose light, dark and selected colors.
    static func render(quota: Quota, style: DisplayStyle, warning: Bool, now: Date = Date()) -> NSImage {
        let compact = style == .compact
        let pairs = [("5h", quota.short), ("周", quota.week)]
        let labelFont = NSFont.systemFont(ofSize: compact ? 9 : 10.5, weight: .semibold)
        let digitFont = NSFont.monospacedDigitSystemFont(ofSize: compact ? 10 : 12.5, weight: .medium)
        func text(_ value: String, label: Bool = false) -> NSAttributedString {
            NSAttributedString(string: value, attributes: [
                .font: label ? labelFont : digitFont,
                .foregroundColor: NSColor.black.withAlphaComponent(label ? 0.8 : 1)
            ])
        }
        let labelWidth = ceil(max(text("5h", label: true).size().width, text("周", label: true).size().width))
        let gap: CGFloat = compact ? 3 : 4
        let values = pairs.map { text($0.1?.percentage(at: now) ?? "—") }
        let indices = style == .week ? [1] : style == .short ? [0] : [0, 1]
        let digitWidth = ceil(max(text("00%").size().width, indices.map { values[$0].size().width }.max() ?? 0))
        let cellWidth = labelWidth + digitWidth + gap
        let spacer: CGFloat = 10
        let origin: CGFloat = 22
        let size = NSSize(width: style == .icon ? 18 : origin + cellWidth + (compact || indices.count == 1 ? 0 : cellWidth + spacer),
                          height: 22)
        let image = NSImage(size: size, flipped: false) { _ in
            func printAt(_ s: NSAttributedString, right: CGFloat, centerY: CGFloat) {
                let extent = s.size()
                let hx = (2 * (right - extent.width)).rounded() * 0.5
                let hy = (2 * (centerY - extent.height / 2)).rounded() * 0.5
                s.draw(at: NSPoint(x: hx, y: hy))
            }
            if warning {
                let icon = NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: nil)
                icon?.draw(in: NSRect(x: 0, y: 3, width: 16, height: 16))
            } else {
                for (i, pair) in pairs.enumerated() {
                    let radius: CGFloat = i == 0 ? 7.5 : 4.2
                    let left = CGFloat(pair.1?.remaining(at: now) ?? 0) / 100
                    for (amount, alpha) in [(CGFloat(1), CGFloat(0.27)), (left, CGFloat(1))] where amount > 0 {
                        let ring = NSBezierPath()
                        ring.lineWidth = 1.95
                        ring.lineCapStyle = .round
                        ring.appendArc(withCenter: NSPoint(x: 8.75, y: 11), radius: radius, startAngle: 90,
                                       endAngle: 90 - 359.99 * amount, clockwise: true)
                        NSColor.black.withAlphaComponent(alpha).setStroke()
                        ring.stroke()
                    }
                }
            }
            if style == .icon { return true }
            for (place, index) in indices.enumerated() {
                let x = origin + (compact ? 0 : CGFloat(place) * (cellWidth + spacer))
                let y: CGFloat = compact ? (place == 0 ? 16.3 : 5.7) : 11
                printAt(text(pairs[index].0, label: true), right: x + labelWidth, centerY: y)
                printAt(values[index], right: x + cellWidth, centerY: y)
                if place == 1 && !compact {
                    NSColor.black.withAlphaComponent(0.32).setFill()
                    NSBezierPath(roundedRect: NSRect(x: x - 5.5, y: 5.5, width: 1, height: 11),
                                 xRadius: 0.5, yRadius: 0.5).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
