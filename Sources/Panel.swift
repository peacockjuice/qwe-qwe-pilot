import AppKit
import Combine

/// The silver case around the display. The window has no other content and
/// moves by the top strip.
final class Panel: NSView {
    static let size = NSSize(width:460,height:668)
    private static let strip: CGFloat = 36, corner: CGFloat = 22
    let glass: Glass

    init(_ glass: Glass) {
        self.glass = glass
        super.init(frame:NSRect(origin:.zero,size:Self.size))
        glass.setFrameOrigin(NSPoint(x:10,y:42))
        addSubview(glass)
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        if convert(event.locationInWindow,from:nil).y < Self.strip { window?.performDrag(with:event) }
    }

    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let theme = Theme.of(effectiveAppearance)
        func round(_ r: CGRect, _ corner: CGFloat) -> CGPath { CGPath(roundedRect:r,cornerWidth:corner,cornerHeight:corner,transform:nil) }
        func down(_ colors: [CGColor], _ stops: [CGFloat], _ r: CGRect) {
            g.drawLinearGradient(gradient(colors,stops),start:CGPoint(x:0,y:r.minY),end:CGPoint(x:0,y:r.maxY),options:[])
        }
        g.addPath(round(bounds,Self.corner)); g.clip()
        let silver = Theme.silver
        down([silver[0],silver[1],silver[1],silver[2]],[0,0.3,0.7,1],bounds)
        // A dark line around the case and the light on its upper edge.
        g.setStrokeColor(paint(0,theme.edge))
        g.addPath(round(bounds.insetBy(dx:0.5,dy:0.5),Self.corner-0.5)); g.strokePath()
        g.setFillColor(paint(0xFFFFFF,theme.shine))
        g.addRect(bounds); g.addPath(round(bounds.offsetBy(dx:0,dy:1),Self.corner)); g.fillPath(using:.evenOdd)
        g.setFillColor(theme.shade)
        g.fill(bounds)

        // The slots of the speaker, in two arched rows.
        g.setStrokeColor(paint(0x0B0E10,0.72))
        g.setLineWidth(3.4)
        g.setLineCap(.round)
        for (x,y,w,h) in [(4,5.6,12,-2),(24,2.8,12,0),(44,3.6,12,2),(7,14.2,10,-1.7),(25,11.9,10,0),(43,12.5,10,1.7)] as [(CGFloat,CGFloat,CGFloat,CGFloat)] {
            g.move(to:CGPoint(x:200+x,y:8.8+y)); g.addLine(to:CGPoint(x:200+x+w,y:8.8+y+h))
        }
        g.strokePath()

        let rim = glass.frame.insetBy(dx:-6,dy:-6)
        g.setFillColor(paint(0xFFFFFF,theme.lip))
        g.addPath(round(rim.offsetBy(dx:0,dy:1),18)); g.fillPath()
        g.addPath(round(rim,18)); g.clip()
        down(theme.bezel,[0,0.6,1],rim)
        // The inner shadow, 2 points down. Drawn as lines, because CGShadow
        // counts in pixels and would differ between displays.
        g.setLineWidth(1)
        for i in -3..<6 {
            let far = CGFloat(i)+0.5
            g.setStrokeColor(paint(0,theme.depth*erfc(far/2.5/2.squareRoot())/2))
            g.addPath(round(rim.offsetBy(dx:0,dy:2).insetBy(dx:far,dy:far),18-far)); g.strokePath()
        }
    }
}

/// The display. A dot is 4 points and changes slowly, as liquid crystal does.
/// There is no running clock: every beat sets the time of the next one, and
/// when all is still or nobody can see the window, there is no next one.
class Glass: NSView {
    private static let dot: CGFloat = 4
    let screens: Screens
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// The next beat, if one is due.
    private(set) var alarm: (at: TimeInterval, timer: Timer)?
    /// How dark each dot is now, from 0 to 1.
    private(set) var level = [Double](repeating:0,count:Lcd.width*Lcd.height)
    private var faded = -TimeInterval.infinity
    private var watch: AnyCancellable?
    private var stale = false
    private var pressed: Screens.Act?
    private var resting: NSPoint?
    private var scrolled: Screens.Place?

    init(_ screens: Screens) {
        self.screens = screens
        super.init(frame:NSRect(x:0,y:0,width:CGFloat(Lcd.width)*Self.dot,height:CGFloat(Lcd.height)*Self.dot))
        // Published before the change, so the picture waits for the next turn.
        watch = screens.c.objectWillChange.sink { [weak self] in MainActor.assumeIsolated { self?.soon() } }
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.mouseMoved,.activeInKeyWindow,.inVisibleRect],owner:self))
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(motion),
            name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        motion()
    }
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    @objc private func motion() {
        screens.calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        beat()
    }

    // MARK: Time

    private func soon() {
        if stale { return }
        stale = true
        DispatchQueue.main.async { [weak self] in
            self?.stale = false
            self?.beat()
        }
    }
    /// Draws what has changed. Every key, click and report leads here, and so
    /// does the alarm.
    func beat() {
        alarm?.timer.invalidate()
        alarm = nil
        guard window?.occlusionState.contains(.visible) == true else { return }
        let now = clock()
        screens.settle()
        var next = screens.tick(now)
        if fade(to:screens.draw().dots,now) { next = min(next ?? .infinity,faded+1/60) }
        describe()
        guard let next else { return }
        let timer = Timer(timeInterval:next-now,repeats:false) { [weak self] _ in MainActor.assumeIsolated { self?.beat() } }
        // Common modes: a menu or a drag of the window does not stop it.
        RunLoop.main.add(timer,forMode:.common)
        alarm = (next,timer)
    }
    /// A dot covers 55% of what is left in a sixtieth of a second. True while
    /// some have not arrived.
    private func fade(to dots: [Bool], _ now: TimeInterval) -> Bool {
        let step = now >= faded+1/60
        var moving = false, left = Lcd.width, top = Lcd.height, right = -1, bottom = -1
        for i in dots.indices {
            let goal = dots[i] ? 1.0 : 0, far = goal-level[i]
            if far == 0 { continue }
            if !step && !screens.calm { return true }
            level[i] = screens.calm || abs(far) < 0.08 ? goal : level[i]+far*0.55
            moving = moving || level[i] != goal
            let x = i%Lcd.width, y = i/Lcd.width
            (left,top,right,bottom) = (min(left,x),min(top,y),max(right,x),max(bottom,y))
        }
        if right >= 0 {
            faded = now
            // A shadow reaches 2 points into the next dot.
            setNeedsDisplay(NSRect(x:CGFloat(left)*Self.dot,y:CGFloat(top)*Self.dot,
                                   width:CGFloat(right-left+1)*Self.dot+2,height:CGFloat(bottom-top+1)*Self.dot+2))
        }
        return moving
    }

    // MARK: Drawing

    override func draw(_ dirty: NSRect) {
        // macOS may ask for more than the view has.
        let dirty = dirty.intersection(bounds)
        guard let g = NSGraphicsContext.current?.cgContext, !dirty.isEmpty else { return }
        let theme = Theme.of(effectiveAppearance), dot = Self.dot
        g.addPath(CGPath(roundedRect:bounds,cornerWidth:12,cornerHeight:12,transform:nil)); g.clip()
        g.drawLinearGradient(gradient(theme.paper,[0,1]),start:.zero,end:CGPoint(x:0,y:bounds.maxY),options:[])
        var unlit = [CGRect](), lit = [Double:[CGRect]]()
        for y in max(0,Int(dirty.minY/dot)-1)..<min(Lcd.height,Int(dirty.maxY/dot)+1) {
            for x in max(0,Int(dirty.minX/dot)-1)..<min(Lcd.width,Int(dirty.maxX/dot)+1) {
                let v = level[y*Lcd.width+x], at = CGPoint(x:CGFloat(x)*dot,y:CGFloat(y)*dot)
                if v > 0.03 { lit[v,default:[]].append(CGRect(origin:at,size:CGSize(width:theme.dot,height:theme.dot))) }
                else { unlit.append(CGRect(origin:at,size:CGSize(width:3.5,height:3.5))) }
            }
        }
        g.setFillColor(theme.ink.copy(alpha:theme.unlit)!)
        g.fill(unlit)
        if theme.shadow > 0 {
            for (v,dots) in lit {
                g.setFillColor(theme.ink.copy(alpha:v*theme.shadow)!)
                g.fill(dots.map { CGRect(x:$0.minX+1.5,y:$0.minY+2,width:3.75,height:3.75) })
            }
        }
        for (v,dots) in lit {
            g.setFillColor(theme.ink.copy(alpha:v*0.97)!)
            g.fill(dots)
        }
    }

    // MARK: Mouse and keys

    private func act(_ event: NSEvent) -> (x: Int, y: Int, act: Screens.Act?) {
        let p = convert(event.locationInWindow,from:nil), x = Int((p.x/Self.dot).rounded(.down)), y = Int((p.y/Self.dot).rounded(.down))
        return (x,y,screens.act(x,y))
    }
    override func mouseDown(with event: NSEvent) { pressed = act(event).act }
    /// A click begins and ends on the same thing.
    override func mouseUp(with event: NSEvent) {
        let (x,y,act) = act(event)
        if let act, act == pressed {
            screens.click(x,y,count:event.clickCount)
            beat()
        }
        pressed = nil
    }
    override func mouseMoved(with event: NSEvent) {
        // Only a mouse that moves: AppKit can repeat the last place on its own.
        if event.locationInWindow == resting { return }
        resting = event.locationInWindow
        let (x,y,_) = act(event)
        screens.hover(x,y)
        beat()
    }
    override func scrollWheel(with event: NSEvent) {
        // The rest of a flick must not move the list that it has opened.
        if event.momentumPhase.isEmpty { scrolled = screens.place }
        guard scrolled == screens.place else { return }
        let up = event.scrollingDeltaY
        // Up is positive here. A wheel reports fractions, but a notch is a notch.
        screens.wheel(event.hasPreciseScrollingDeltas ? -up : up > 0 ? -24 : up < 0 ? 24 : 0,at:event.timestamp)
        beat()
    }
    override func keyDown(with event: NSEvent) { if !press(event) { super.keyDown(with:event) } }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        event.modifierFlags.contains(.command) && press(event) || super.performKeyEquivalent(with:event)
    }
    private func press(_ event: NSEvent) -> Bool {
        let button: Screens.Button
        switch (event.modifierFlags.intersection([.command,.control,.option,.shift]),event.keyCode) {
        case ([],126): button = .up
        case ([],125): button = .down
        case ([],123): button = .left
        case ([],124): button = .right
        case ([],36), ([],76): button = .enter
        case (.command,36), (.command,76): button = .main
        case ([],53): button = .back
        default: return false
        }
        screens.press(button,held:event.isARepeat)
        beat()
        return true
    }

    // MARK: What the picture says

    private var zones = [Screens.Zone]()
    private var elements = [Element]()
    private var cursor: Element?
    private var place: Screens.Place?
    /// Where a tooltip can show, and where the pointer is a hand.
    private var tips = [NSRect](), hands = [NSRect]()

    private func frame(_ zone: Screens.Zone) -> NSRect {
        NSRect(x:CGFloat(zone.x)*Self.dot,y:CGFloat(zone.y)*Self.dot,width:CGFloat(zone.width)*Self.dot,height:CGFloat(zone.height)*Self.dot)
    }
    /// Tells the tooltips, the pointer and VoiceOver about the new picture.
    private func describe() {
        if zones != screens.zones {
            zones = screens.zones
            let seen = zones.filter { $0.height > 0 }
            let tips = seen.filter { !$0.help.isEmpty }.map(frame), hands = seen.filter { $0.act != nil }.map(frame)
            // Only when they move: a tooltip on the screen would go away.
            if tips != self.tips {
                removeAllToolTips()
                for tip in tips { addToolTip(tip,owner:self,userData:nil) }
            }
            if hands != self.hands { window?.invalidateCursorRects(for:self) }
            (self.tips,self.hands) = (tips,hands)
            // An element that stays is the same object, so VoiceOver stays on it.
            elements = zones.filter { $0.role != .arrow }.map { zone in
                let element = elements.first { $0.zone.isSame(as:zone) } ?? Element(self)
                if element.zone.value != zone.value { NSAccessibility.post(element:element,notification:.valueChanged) }
                element.zone = zone
                return element
            }
        }
        if place != screens.place {
            // Nothing to say about the first screen: VoiceOver reads the new window.
            if place != nil { screens.c.bridge.announce(elements.filter { [.title,.message].contains($0.zone.role) }.map(\.text).joined(separator:". ")) }
            place = screens.place
            NSAccessibility.post(element:self,notification:.layoutChanged)
        }
        let now = accessibilityFocusedUIElement as? Element
        if let now, now !== cursor { NSAccessibility.post(element:now,notification:.focusedUIElementChanged) }
        cursor = now
    }
    override func resetCursorRects() { for hand in hands { addCursorRect(hand,cursor:.pointingHand) } }
    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        let x = Int(point.x/Self.dot), y = Int(point.y/Self.dot)
        return zones.last { $0.holds(x,y) && !$0.help.isEmpty }?.help ?? ""
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "Display" }
    override func accessibilityChildren() -> [Any]? { elements }
    override var accessibilityFocusedUIElement: Any? { elements.first { $0.zone.act != nil && $0.zone.act == screens.aim } }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { elements.last { $0.accessibilityFrame().contains(point) } ?? self }

    /// A part of the picture for VoiceOver.
    final class Element: NSAccessibilityElement {
        private weak var glass: Glass?
        fileprivate(set) var zone = Screens.Zone(role:.title,x:0,y:0,width:0,height:0)
        fileprivate init(_ glass: Glass) { self.glass = glass; super.init() }

        /// What to say about a title or a message.
        fileprivate var text: String { zone.value.isEmpty ? zone.name : zone.value }

        override func accessibilityParent() -> Any? { glass }
        override func accessibilityFrame() -> NSRect { glass.map { NSAccessibility.screenRect(fromView:$0,rect:$0.frame(zone)) } ?? .zero }
        override func accessibilityRole() -> NSAccessibility.Role? {
            switch zone.role {
            case .title, .message: return .staticText
            case .scale: return .levelIndicator
            case .row: return .popUpButton
            case .option: return .radioButton
            case .item, .key, .arrow: return .button
            }
        }
        override func accessibilityLabel() -> String? { zone.name }
        override func accessibilityValue() -> Any? { zone.value.isEmpty ? nil : zone.value }
        override func accessibilityHelp() -> String? { zone.help.isEmpty ? nil : zone.help }
        override func isAccessibilityEnabled() -> Bool { true }
        override func accessibilityPerformPress() -> Bool {
            MainActor.assumeIsolated {
                guard let glass, let act = zone.act else { return false }
                glass.screens.perform(act)
                glass.beat()
                return true
            }
        }
    }
}
