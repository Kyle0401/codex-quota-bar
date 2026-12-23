import SwiftUI
@main struct LayoutTests {
    @MainActor static func main() {
        for host in [NSRect(x:0,y:0,width:1470,height:923), NSRect(x:-1060,y:50,width:740,height:700),
                     NSRect(x:50,y:-1050,width:1200,height:1012), NSRect(x:33,y:50,width:350,height:420)] {
            let initial = StripLayout.initial.frame(in:host)
            precondition(host.contains(initial))
            precondition(initial.minY - host.minY == 6)
            for point in [NSPoint(x:12000,y:8), NSPoint(x:-9000,y:-8000), NSPoint(x:190,y:8500),
                          NSPoint(x:640,y:42), initial.origin] {
                let layout = StripLayout.forDrag(origin:point, in:host)
                let anchor = layout.frame(in:host)
                precondition(host.contains(anchor))
                let expanded = StripLayout.detailsFrame(for: anchor, inside: host)
                precondition(host.contains(expanded))
                precondition(!anchor.intersects(expanded))
                let small = CGRect(x:-400,y:70,width:510,height:420)
                precondition(small.contains(layout.frame(in:small)))
                if point == initial.origin { precondition(initial == layout.frame(in:host)) }
            }
        }
        var gesture = StripGesture(down: .init(x:50,y:20), origin: .init(x:10,y:10))
        precondition(gesture.step(.init(x:52,y:21)) == nil && gesture.moved == nil)
        precondition(gesture.step(.init(x:56,y:27)) == NSPoint(x:16,y:17))
        precondition(gesture.step(.init(x:50,y:20)) != nil)
        print("PASS  click threshold, direct dragging and edge-aware reset details")
        precondition(MenuImage.render(quota: Quota(), style: .icon, warning:false).size.width == 18)
        print("PASS  bottom anchors, multi-display coordinates, drag, resize and icon width")
    }
}
