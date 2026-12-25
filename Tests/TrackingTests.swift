import Foundation
import CoreGraphics

@main
struct TrackingTests {
    static func main() {
        let main = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let external = CGRect(x: 1470, y: 136, width: 1180, height: 820)
        let screens = [main, external]
        let normal = CGRect(x: 0, y: 0, width: 1470, height: 923)
        let windowA = StripTracking.Host(number: 1, frame: normal)
        let windowB = StripTracking.Host(number: 2, frame: normal)
        let point = CGRect(x: 1301, y: 9, width: 165, height: 25)
        let displaced = StripTracking.cocoaFrame(CGRect(x: 7428, y: 922, width: 165, height: 25),
                                                 screenTop: main.maxY)
        precondition(displaced.minY == 9 && screens.allSatisfy { !$0.intersects(displaced) })
        var state = StripTracking()
        func sample(_ t: Double, _ host: StripTracking.Host, _ actual: CGRect?,
                    ordered: Bool = true, inSpace: Bool = true) -> StripTracking.Action {
            state.decide(host: host, target: point, actual: actual, ordered: ordered,
                         onActiveSpace: inSpace, appKitFrame: point, now: t)
        }
        precondition(sample(0,windowA,nil,ordered:false) == .show)
        precondition(sample(0.8,windowA,point) == .follow)
        // Same geometry but a different Space and window identity.
        state.changedSpace(at: 1)
        precondition(sample(1.05,windowB,displaced) == .wait)
        precondition(sample(1.3,windowB,point) == .wait)
        precondition(sample(1.5,windowB,point) == .replace)
        precondition(sample(2,windowB,point) == .follow)
        precondition(sample(3,windowA,point) == .wait)
        precondition(sample(3.2,windowA,point) == .replace)
        precondition(sample(3.8,windowA,point) == .follow)
        print("PASS  switch away and back between equal-sized windows")

        // AppKit still reports a visible strip at the correct position.
        precondition(sample(4,windowA,displaced) == .wait)
        precondition(sample(4.2,windowA,point) == .follow)
        precondition(sample(5,windowA,displaced) == .wait)
        precondition(sample(5.4,windowA,displaced) == .reattach)
        precondition(sample(6,windowA,displaced) == .follow)
        precondition(sample(7,windowA,displaced) == .replace)
        precondition(sample(7.4,windowA,point) == .follow)
        precondition(sample(8,windowA,nil) == .wait)
        precondition(sample(8.4,windowA,nil) == .reattach)
        precondition(sample(9,windowA,point) == .follow)
        precondition(sample(10,windowA,point,inSpace:false) == .wait)
        precondition(sample(10.5,windowA,point,inSpace:false) == .reattach)
        print("PASS  transient slide ignored, persistent offscreen and lost panel recovered")

        let jump = CGRect(x: 2481, y: 145, width: 165, height: 25)
        let sliding = StripTracking.Host(number: 1, frame: external)
        func sampleJump(_ t: Double) -> StripTracking.Action {
            state.decide(host: sliding, target: jump, actual: point, ordered: true,
                         onActiveSpace: true, appKitFrame: point, now: t)
        }
        precondition(sampleJump(11) == .wait)
        precondition(sample(11.2,windowA,point) == .follow)
        precondition(sampleJump(12) == .wait)
        precondition(sampleJump(12.2) == .follow)
        precondition(sampleJump(12.6) == .wait)
        precondition(sampleJump(13) == .reattach)
        print("PASS  transient monitor jump ignored, stable move followed, stuck frame retried")

        let off = CGRect(x: 3800, y: 0, width: 1470, height: 923)
        precondition(StripTracking.bestRegion(off, screens: screens) == nil)
        precondition(StripTracking.bestRegion(external, screens: screens) == external)
        let host = CGRect(x: 1400, y: 140, width: 1150, height: 780)
        let region = StripTracking.bestRegion(host, screens:screens)!
        precondition(external.contains(region) && region.width == 1080)
        print("PASS  offscreen host rejected and second display selected")
    }
}
