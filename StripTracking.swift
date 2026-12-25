import Foundation
import CoreGraphics

/// AppKit and Window Server disagree while a Space is sliding. Do not use
/// a transient position for the strip, or carry the old Space's panel across
/// a switch between two different windows with the same frame.
struct StripTracking {
    struct Host: Equatable {
        let number: Int
        let frame: CGRect
    }
    enum Action: Equatable { case show, follow, wait, reattach, replace }
    private var attached: Int?
    private var candidate: Host?
    private var lastTarget: CGRect?
    private var repairDelay: TimeInterval = 1.5
    private var firstMismatch: TimeInterval?
    private var lastRepair: TimeInterval?
    private var settleUntil: TimeInterval = 0

    mutating func changedSpace(at now: TimeInterval) {
        candidate = nil
        firstMismatch = nil
        lastRepair = nil
        repairDelay = 1.5
        settleUntil = now + 0.25
    }

    mutating func decide(host: Host, target: CGRect, actual: CGRect?, ordered: Bool,
                         onActiveSpace: Bool, appKitFrame: CGRect, now: TimeInterval) -> Action {
        if now < settleUntil { return .wait }

        // Require two matching samples before following a different window
        // or a large jump. During a slide the old host can cross a monitor.
        let switched = attached != nil && attached != host.number
        let jumped = lastTarget.map {
            abs($0.minX - target.minX) > 100 || abs($0.minY - target.minY) > 100
        } ?? false
        if (switched || jumped) && candidate != host {
            candidate = host
            return .wait
        }
        candidate = nil
        let moved = lastTarget != target
        lastTarget = target
        if switched || attached == nil || !ordered || moved {
            attached = host.number
            firstMismatch = nil
            lastRepair = nil
            repairDelay = 1.5
            if switched { return .replace }
            return ordered ? .follow : .show
        }
        if onActiveSpace, let actual, Self.matches(actual, target), Self.matches(appKitFrame, target) {
            firstMismatch = nil
            lastRepair = nil
            repairDelay = 1.5
            return .follow
        }

        // A listed but displaced window is just as invisible as a missing one.
        // Confirm the mismatch on another sample before disturbing the user.
        guard let start = firstMismatch else { firstMismatch = now; return .wait }
        guard now - start >= 0.25 else { return .wait }
        if let lastRepair {
            guard now - lastRepair >= repairDelay else { return .follow }
            repairDelay = min(30, repairDelay * 2)
            self.lastRepair = now
            return .replace
        }
        lastRepair = now
        return .reattach
    }

    static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 &&
        abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    static func cocoaFrame(_ bounds: CGRect, screenTop: CGFloat) -> CGRect {
        CGRect(x: bounds.minX, y: screenTop - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    static func bestRegion(_ window: CGRect, screens: [CGRect]) -> CGRect? {
        screens.map { $0.intersection(window) }
            .filter { !$0.isNull && $0.width >= 220 && $0.height >= 70 }
            .max { $0.width * $0.height < $1.width * $1.height }
    }
}
