import AppKit

/// Says that it is on the screen. It never is, so a test disturbs nobody.
final class Stand: NSWindow {
    var shown = true, front = true, covered = false
    private(set) var drags = 0
    override var isVisible: Bool { shown }
    override var isKeyWindow: Bool { front }
    override var occlusionState: NSWindow.OcclusionState { shown && !covered ? .visible : [] }
    override func performDrag(with event: NSEvent) { drags += 1 }
}

/// Keeps the parts of the picture that were to be drawn again: macOS never
/// draws a window that is not shown. What macOS asks for has no end.
final class Spy: Glass {
    var dirty = [NSRect]()
    override func setNeedsDisplay(_ rect: NSRect) { if rect.width < 1000 { dirty.append(rect) } }
}

/// The real app around such a window, with `Desk` for the outside and a clock
/// that stands until the test moves it.
@MainActor final class Booth {
    let desk = Desk(), window = Stand(), pilot: Pilot, rig: Rig
    var now: TimeInterval = 1000
    /// The view under the last press. The release goes there too.
    private var grabbed: NSView?
    /// Beats in the last `play`, and how many of them drew something.
    private(set) var beats = 0, frames = 0
    let glass: Spy

    init(_ situation: Situation, calm: Bool = true, pauses: (front: TimeInterval, behind: TimeInterval) = (3600,3600)) {
        glass = Spy(Screens(Controller(bridge:desk.bridge)))
        pilot = Pilot(glass,in:window,pauses:pauses)
        rig = Rig(situation,desk,pilot.screens,calm:calm)
        glass.clock = { [weak self] in self?.now ?? 0 }
        glass.beat()
    }
    /// Lets the picture follow a report: it waits for the next turn of the loop.
    func turn() { for _ in 0..<3 { RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.002)) } }
    /// What the helper says now, drawn at once.
    func report(_ report: Snapshot, at time: TimeInterval = 0) {
        rig.c.receive(report.settled,at:Date(timeIntervalSinceReferenceDate:time))
        glass.beat()
    }
    /// Whether something was drawn since the last question.
    func drew() -> Bool { defer { glass.dirty = [] }; return !glass.dirty.isEmpty }

    /// Moves the clock from beat to beat, as the alarm would.
    func play(_ seconds: TimeInterval) {
        let end = now+seconds
        (beats,frames) = (0,0)
        glass.dirty = []
        while let next = glass.alarm?.at, next < end {
            now = next
            glass.alarm?.timer.fire()
            beats += 1
            if drew() { frames += 1 }
        }
        now = end
    }

    // MARK: Events

    /// macOS drops the mouse events of a window that is not shown, so the test
    /// finds the view itself.
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, count: Int = 1) {
        let at = NSPoint(x:x,y:Panel.size.height-y)
        let event = NSEvent.mouseEvent(with:type,location:at,modifierFlags:[],timestamp:now,windowNumber:window.windowNumber,context:nil,
                                       eventNumber:0,clickCount:count,pressure:1)!
        switch type {
        case .leftMouseDown:
            grabbed = window.contentView!.hitTest(at)
            grabbed?.mouseDown(with:event)
        case .leftMouseUp: grabbed?.mouseUp(with:event)
        default: window.contentView!.hitTest(at)?.mouseMoved(with:event)
        }
    }
    /// The middle of a part of the picture, in points of the window.
    func middle(_ zone: Screens.Zone) -> (x: CGFloat, y: CGFloat) {
        (glass.frame.minX+(CGFloat(zone.x)+CGFloat(zone.width)/2)*4,glass.frame.minY+(CGFloat(zone.y)+CGFloat(zone.height)/2)*4)
    }
    func click(_ zone: Screens.Zone, count: Int = 1) {
        let (x,y) = middle(zone)
        mouse(.leftMouseDown,x,y,count:count)
        mouse(.leftMouseUp,x,y,count:count)
    }
    func move(_ zone: Screens.Zone, by: CGFloat = 0) { let (x,y) = middle(zone); mouse(.mouseMoved,x+by,y) }
    /// Points of a trackpad, or notches of a wheel. Down is negative.
    func scroll(_ delta: Int32, notches: Bool = false, momentum: Bool = false) {
        let event = CGEvent(scrollWheelEvent2Source:nil,units:notches ? .line : .pixel,wheelCount:1,wheel1:delta,wheel2:0,wheel3:0)!
        now += 1
        event.timestamp = UInt64(now*1e9)
        if momentum { event.setIntegerValueField(.scrollWheelEventMomentumPhase,value:2) }
        glass.scrollWheel(with:NSEvent(cgEvent:event)!)
    }
    private static let codes: [Screens.Button:(UInt16,String)] = [
        .up:(126,"\u{F700}"),.down:(125,"\u{F701}"),.left:(123,"\u{F702}"),.right:(124,"\u{F703}"),.enter:(36,"\r"),.main:(36,"\r"),.back:(53,"\u{1B}"),
    ]
    func key(_ button: Screens.Button, held: Bool = false) {
        let (code,text) = Self.codes[button]!, command = button == .main, arrow = [.up,.down,.left,.right].contains(button)
        let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:command ? .command : arrow ? [.function,.numericPad] : [],timestamp:now,
                                     windowNumber:window.windowNumber,context:nil,characters:text,charactersIgnoringModifiers:text,
                                     isARepeat:held,keyCode:code)!
        // NSApplication offers a key with Command to the window as a shortcut first.
        if !command || !window.performKeyEquivalent(with:event) { window.sendEvent(event) }
    }

    // MARK: Pictures

    /// The window with its buttons, the same on every display and without one.
    func picture(dark: Bool, scale: Double) -> NSBitmapImageRep {
        window.appearance = NSAppearance(named:dark ? .darkAqua : .aqua)
        return Booth.picture(of:window.contentView!.superview!,scale)
    }
    static func picture(of view: NSView, _ scale: Double) -> NSBitmapImageRep {
        let size = view.bounds.size
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),bitsPerSample:8,
                                   samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size = size
        view.cacheDisplay(in:view.bounds,to:rep)
        return rep
    }
}
