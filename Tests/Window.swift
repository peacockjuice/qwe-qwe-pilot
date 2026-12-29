import AppKit

/// The real window, menus and app around the screen, with real AppKit events.
/// The window is never shown: see `Stand`.
extension Checks {
    static let window = [casing,mouse,hover,wheel,keyboard,rest,partialDrawing,dots,elements,announcements,tooltips,menus,polling,marks]

    // MARK: Case, mouse and keys

    private static func casing() {
        let booth = Booth(.named("ready")), window = booth.window
        expect(window.frame.size == NSSize(width:460,height:668) && window.contentView!.frame.size == window.frame.size,"the window is \(window.frame.size)")
        expect(booth.glass.frame == NSRect(x:10,y:42,width:440,height:616),"the display is at \(booth.glass.frame)")
        expect(!window.styleMask.contains(.resizable) && window.styleMask.isSuperset(of:[.closable,.miniaturizable]),"the window can be resized or not closed")
        for (x,y,moves) in [(100,10,true),(300,20,true),(230,35,true),(230,38,false),(5,300,false),(230,666,false),(230,300,false)] as [(CGFloat,CGFloat,Bool)] {
            let before = window.drags
            booth.mouse(.leftMouseDown,x,y)
            expect((window.drags > before) == moves,"a drag at \(x),\(y) \(moves ? "does not move" : "moves") the window")
        }
    }

    /// Every part of the picture answers a click, and a triple click changes
    /// no more than one.
    private static func mouse() {
        var tried = Set<String>()
        for name in ["ready","drift","edit","offline","unreadable"] { for path in paths {
            let first = Rig(.named(name)).press(path)
            if !tried.insert(words(first)).inserted { continue }
            for (i,zone) in first.targets.enumerated() {
                let booth = Booth(.named(name)), rig = Rig(.named(name)).press(path)
                booth.rig.press(path)
                booth.click(booth.rig.targets[i])
                rig.click(zone)
                expect(words(booth.rig) == words(rig),"\(name), \(keys(path)): a click on \(zone.name) \(zone.act!) leads to \(words(booth.rig)), not \(words(rig))")
                for n in 2...3 { booth.click(zone,count:n) }
                booth.rig.wait()
                rig.wait()
                expect(booth.desk.sent.map(\.action) == rig.desk.sent.map(\.action),"\(name), \(keys(path)): a triple click on \(zone.name) sent \(booth.desk.sent.map(\.action))")
            }
        } }
        // Pressed on one key and let go on another, or on nothing.
        let booth = Booth(.named("ready")), left = booth.rig.targets.first { $0.name == "Menu" }!, right = booth.rig.targets.first { $0.name == "Stop" }!
        for (down,up) in [(booth.middle(left),booth.middle(right)),(booth.middle(right),(230,20)),((230,20),booth.middle(right))] as [((x: CGFloat,y: CGFloat),(x: CGFloat,y: CGFloat))] {
            booth.mouse(.leftMouseDown,down.x,down.y)
            booth.mouse(.leftMouseUp,up.x,up.y)
        }
        expect(booth.rig.screens.place == .home,"a drag between two keys leads to \(booth.rig.screens.place)")
        expect(!booth.glass.acceptsFirstMouse(for:nil),"the click that brings the window to the front also presses a key")
    }

    private static func hover() {
        let booth = Booth(.named("ready")), rows = booth.rig.targets.filter { $0.role == .row }
        booth.move(rows[3])
        expect(booth.rig.screens.aim == .row(.context),"the cursor does not follow the mouse")
        booth.key(.down)
        booth.move(rows[3])
        booth.rig.c.receive(booth.desk.report)
        booth.turn()
        booth.move(rows[3])
        expect(booth.rig.screens.aim == .row(.response),"a resting mouse moves the cursor")
        booth.move(rows[3],by:3)
        expect(booth.rig.screens.aim == .row(.context),"the cursor does not follow the mouse again")
        booth.move(booth.rig.targets.first { $0.name == "Stop" }!)
        expect(booth.rig.screens.aim == .key(.right,"Stop"),"the cursor does not follow the mouse to a key")
    }

    private static func wheel() {
        let booth = Booth(.named("ready"))
        booth.rig.press(.up,.left,.enter)
        func item() -> String { booth.rig.look().lines[1].text }
        for (delta,notches,want) in [(-30,false,"Restore"),(-1,true,"Chats"),(-10,false,"Chats"),(-20,false,"Logs"),(30,false,"Chats"),(1,true,"Restore"),
                                     (90,false,"Restart"),(90,false,"Restart")] as [(Int32,Bool,String)] {
            booth.scroll(delta,notches:notches)
            expect(item() == want,"the wheel by \(delta) leads to \(item()), not \(want)")
        }
        booth.scroll(-30)
        booth.scroll(-30,momentum:true)
        expect(item() == "Chats","a flick stops with the finger, at \(item())")
        booth.rig.press(.back,.down,.down,.down,.enter)
        let aim = booth.rig.screens.aim
        booth.scroll(-30,momentum:true)
        expect(booth.rig.screens.aim == aim,"the rest of a flick moves a new list")
        booth.scroll(-30)
        expect(booth.rig.screens.aim != aim,"a new flick does not move the list")
    }

    private static func keyboard() {
        for name in busyPaths { for path in paths+[[.main],[.right,.main],[.up,.up,.enter,.down,.right,.back]] {
            let booth = Booth(.named(name)), rig = Rig(.named(name)).press(path)
            for button in path { booth.key(button) }
            expect(words(booth.rig) == words(rig),"\(name), \(keys(path)): the keyboard leads to \(words(booth.rig)), not \(words(rig))")
        } }
        let booth = Booth(.named("ready"))
        for button in [Screens.Button.up,.left] { booth.key(button) }
        for _ in 0..<5 { booth.key(.enter,held:true) }
        expect(booth.rig.screens.place == .home,"Return kept down opens the menu")
        booth.key(.enter)
        for _ in 0..<5 { booth.key(.enter,held:true); booth.key(.back,held:true) }
        expect(booth.rig.screens.place == .menu,"a key kept down leaves the menu")
        expect(booth.window.firstResponder === booth.glass,"the keys do not go to the display")
    }

    // MARK: Drawing

    private static func rest() {
        let working = Situation(name:"work",edit:{ $0.desk.stuck = true; $0.press(.right,.main) })
        // Still means no alarm, so nothing can wake the panel but a report or the owner.
        for name in ["offline","stopped","drift","sleeping","edit"] {
            let booth = Booth(.named(name),calm:false)
            booth.play(20)
            expect(booth.glass.alarm == nil && booth.glass.level.allSatisfy { $0 == 0 || $0 == 1 },"\(name) is not still after 20 s")
            // The same report again is no new picture.
            booth.rig.c.receive(booth.desk.report.settled)
            booth.turn()
            expect(booth.glass.alarm == nil && !booth.drew(),"\(name): the same report draws a frame")
        }
        let ready = Booth(.named("ready"),calm:false)
        ready.play(20)
        ready.play(46)
        // Ten winks: the eye shuts and opens, and each takes a few frames to fade.
        expect(ready.frames > 40 && ready.frames <= 120 && ready.beats <= 140,"an idle panel draws \(ready.frames) frames in 46 s, \(ready.beats) beats")
        let work = Booth(working,calm:false)
        work.play(10)
        expect(work.frames > 100,"the snake draws only \(work.frames) frames in 10 s")

        // Nobody can see it: no alarm and no frame, whatever is reported.
        for situation in [Situation.named("ready"),.named("low"),working] {
            for hide in [{ $0.covered = true },{ $0.shown = false }] as [(Stand) -> Void] {
                let booth = Booth(situation,calm:false)
                booth.play(3)
                hide(booth.window)
                booth.pilot.windowDidChangeOcclusionState(Notification(name:NSWindow.didChangeOcclusionStateNotification))
                expect(booth.glass.alarm == nil,"\(situation.name): a hidden window has an alarm")
                booth.rig.c.receive(Situation.report("offline"))
                booth.turn()
                booth.play(20)
                expect(booth.glass.alarm == nil && booth.beats == 0 && !booth.drew(),"\(situation.name): a hidden window draws")
                (booth.window.covered,booth.window.shown) = (false,true)
                booth.pilot.windowDidChangeOcclusionState(Notification(name:NSWindow.didChangeOcclusionStateNotification))
                expect(booth.drew(),"\(situation.name): the window comes back with an old picture")
            }
        }

        // Reduce Motion: one frame for a change and no fading.
        let calm = Booth(.named("low"))
        _ = calm.drew()
        calm.key(.down)
        expect(calm.glass.alarm == nil && calm.glass.dirty.count == 1 && calm.glass.level.allSatisfy { $0 == 0 || $0 == 1 },"a dot fades with Reduce Motion")
        let still = Booth(working)
        expect(still.glass.alarm == nil,"the snake moves with Reduce Motion")

        // The same with the real clock and the real timers.
        let real = Booth(.named("offline"),calm:false)
        real.glass.clock = { ProcessInfo.processInfo.systemUptime }
        real.key(.down)
        expect(real.glass.alarm != nil,"a new picture does not fade")
        RunLoop.main.run(until:Date().addingTimeInterval(0.4))
        expect(real.glass.alarm == nil && real.glass.level.allSatisfy { $0 == 0 || $0 == 1 },"the fade does not end in 0.4 s")
        expect((5...7).contains(real.glass.dirty.count),"a fade takes \(real.glass.dirty.count) frames")
        real.glass.dirty = []
        RunLoop.main.run(until:Date().addingTimeInterval(0.4))
        expect(real.glass.alarm == nil && !real.drew(),"a still panel draws")
    }

    /// Only what has changed is drawn. No trace of the old picture may stay.
    private static func partialDrawing() {
        let booth = Booth(.named("low"),calm:false), spy = booth.glass
        booth.window.appearance = NSAppearance(named:.aqua)
        func canvas() -> CGContext {
            let g = CGContext(data:nil,width:880,height:1232,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.translateBy(x:0,y:1232)
            g.scaleBy(x:2,y:-2)
            return g
        }
        func draw(_ rect: NSRect, on g: CGContext) {
            g.saveGState()
            g.clip(to:rect)
            g.clear(rect)
            NSGraphicsContext.current = NSGraphicsContext(cgContext:g,flipped:true)
            spy.draw(rect)
            g.restoreGState()
        }
        /// CoreGraphics dithers the paper by a level or two. An unlit dot makes seven.
        func same(_ a: CGContext, _ b: CGContext) -> Bool {
            let size = a.bytesPerRow*a.height
            let p = UnsafeRawBufferPointer(start:a.data,count:size), q = UnsafeRawBufferPointer(start:b.data,count:size)
            return !(0..<size).contains { abs(Int(p[$0])-Int(q[$0])) > 3 }
        }
        let g = canvas()
        draw(spy.bounds,on:g)
        var parts = 0
        for button in [Screens.Button.down,.down,.right,.up,.up,.enter,.down,.back,.up,.left,.enter,.down,.back,.main] {
            booth.key(button)
            for _ in 0..<12 {
                for rect in spy.dirty {
                    draw(rect,on:g)
                    if rect.width*rect.height < 200_000 { parts += 1 }
                }
                spy.dirty = []
                let whole = canvas()
                draw(spy.bounds,on:whole)
                if !same(g,whole) { expect(false,"after \(button): a partial drawing leaves traces"); return }
                guard let next = spy.alarm?.at else { break }
                booth.now = next
                spy.alarm?.timer.fire()
            }
        }
        booth.rig.wait()
        expect(parts > 30,"only \(parts) partial drawings")
    }

    /// All dots are the same on both kinds of displays, and the dark theme only
    /// swaps the colors.
    private static func dots() {
        var ink = [Bool:[Int]](), paper = [Bool:[Int]]()
        for scale in [1,2] { for dark in [false,true] {
            let booth = Booth(.named("ready")), level = booth.glass.level
            _ = booth.picture(dark:dark,scale:scale)
            expect(booth.glass.level == level,"another theme changes the dots")
            let rep = Booth.picture(of:booth.glass,scale), name = "\(dark ? "dark" : "light"), \(scale)x"
            func color(_ x: Int, _ y: Int) -> [Int] {
                let p = rep.bitmapData!+y*rep.bytesPerRow+x*4
                return (0..<3).map { Int(p[$0]) }
            }
            func far(_ a: [Int], _ b: [Int]) -> Int { zip(a,b).map { abs($0-$1) }.max()! }
            let cell = 4*scale, solid = cell-1
            // The Engine row is the longest line of lit dots.
            let first = color(20*cell,55*cell), odd = (0..<Lcd.width*Lcd.height).filter { i in
                if level[i] != 1 { return false }
                let x = i%Lcd.width*cell, y = i/Lcd.width*cell
                // Dots in the round corners are cut.
                if (x < 12*scale || x > 428*scale) && (y < 12*scale || y > 604*scale) { return false }
                return (0..<solid).contains { a in (0..<solid).contains { b in far(color(x+a,y+b),first) > 4 } } || far(color(x+solid,y),first) < 8
            }
            expect(odd.isEmpty,"\(name): \(odd.count) dots have another size, the first at \(odd.first.map { [$0%Lcd.width,$0/Lcd.width] } ?? [])")
            let empty = color(50*cell,100*cell)
            (ink[dark],paper[dark]) = (first,empty)
            // The last pixel of a dot is partly covered: how much gives the size.
            let part = Double(color(20*cell+solid,55*cell)[0]-empty[0])/Double(first[0]-empty[0]), size = (Double(solid)+part)/Double(scale)
            expect(abs(size-(dark ? 3.9 : 3.8)) < 0.05,"\(name): a dot takes \(size) points")
        } }
        func near(_ a: [Int]?, _ b: [Int]?) -> Bool { zip(a!,b!).allSatisfy { abs($0-$1) < 20 } }
        expect(near(ink[true],paper[false]) && near(ink[false],paper[true]),"the themes do not swap the colors: \(ink), \(paper)")
    }

    // MARK: VoiceOver and tooltips

    private static func children(_ booth: Booth) -> [Glass.Element] { booth.glass.accessibilityChildren() as! [Glass.Element] }

    private static func elements() {
        var pressed = Set<String>()
        for name in busyPaths+["checking","generating","low"] { for path in paths {
            let booth = Booth(.named(name)), title = "\(name), \(keys(path))"
            booth.rig.press(path)
            booth.glass.beat()
            let all = children(booth), bounds = NSAccessibility.screenRect(fromView:booth.glass,rect:booth.glass.bounds)
            let place = booth.rig.screens.place
            func count(_ role: Screens.Zone.Role) -> Int { all.filter { $0.zone.role == role }.count }
            expect(count(.title) == 1 && Set(all.map { "\($0.zone.role) \($0.zone.name)" }).count == all.count,"\(title): two elements with one name")
            expect(count(.row) == (place == .home ? 6 : place == .advanced ? 4 : 0) && count(.scale) == (["home","checking"].contains("\(place)") ? 2 : 0),"\(title): an element is missing")
            // The title and the keys are not the whole screen.
            expect(count(.message) > 0 || [.list,.menu].contains(place),"\(title): the message is missing")
            for e in all {
                let zone = e.zone, value = e.accessibilityValue() as? String ?? "", what = "\(title): \(zone.role) “\(zone.name)”"
                expect(e.accessibilityLabel()?.isEmpty == false && e.accessibilityRole() != nil && e.accessibilityParent() as? Glass === booth.glass,"\(what) has no name")
                expect(!value.isEmpty || [.title,.key].contains(zone.role),"\(what) has no value")
                expect(zone.act != nil || [.title,.message,.scale].contains(zone.role),"\(what) has no action")
                expect(!zone.help.isEmpty || ![.row,.scale,.key].contains(zone.role),"\(what) has no help")
                expect(bounds.insetBy(dx:-0.01,dy:-0.01).contains(e.accessibilityFrame()),"\(what) is outside the display")
            }
            // The action does the same as a click, also for what is not in the
            // picture. Many ways lead to the same screen: it is tried once.
            if !pressed.insert(words(booth.rig)).inserted { continue }
            for (i,e) in all.enumerated() where e.zone.act != nil {
                let other = Booth(.named(name)), rig = Rig(.named(name)).press(path)
                other.rig.press(path)
                other.glass.beat()
                expect(children(other)[i].accessibilityPerformPress(),"\(title): “\(e.zone.name)” does nothing")
                if e.zone.height > 0 { rig.click(e.zone) } else { rig.screens.perform(e.zone.act!); rig.look() }
                expect(words(other.rig) == words(rig),"\(title): “\(e.zone.name)” leads to \(words(other.rig)), not \(words(rig))")
            }
        } }
        // Every option of a long list, and the one that is pressed.
        let list = Booth(.named("ready"))
        list.rig.press(.down,.down,.down,.enter)
        list.glass.beat()
        expect(children(list).filter { $0.zone.role == .option }.map(\.zone.name) == list.rig.c.options(.context),"VoiceOver does not reach every option")
        _ = children(list).first { $0.zone.name == "1M" }?.accessibilityPerformPress()
        expect(list.rig.c.draft.context == 1_048_576,"the last option set \(list.rig.c.draft.context)")

        // An element stays the same object as long as it means the same.
        let booth = Booth(.named("ready")), before = children(booth)
        booth.rig.c.receive(Situation.report("low"))
        booth.turn()
        expect(zip(before,children(booth)).allSatisfy { $0 === $1 },"a new report moves VoiceOver to another element")
        expect(children(booth)[2].accessibilityValue() as? String == "44.1 of 48 gibibytes","the memory reads \(children(booth)[2].accessibilityValue() ?? "nothing")")
        booth.rig.c.receive(Situation.report("drift"))
        booth.turn()
        expect(children(booth).last!.zone.name == "Sync" && !before.contains { $0 === children(booth).last! },"Sync took the place of Stop under VoiceOver")
        // The VoiceOver cursor follows the keys.
        func focus() -> String { (booth.glass.accessibilityFocusedUIElement as? Glass.Element)?.zone.name ?? "nothing" }
        for (button,want) in [(.down,"Uncensored"),(.up,"Engine"),(.up,"Sync"),(.left,"Menu"),(.enter,"Stop"),(.down,"Restore"),(.back,"Engine")] as [(Screens.Button,String)] {
            booth.key(button)
            expect(focus() == want,"after \(button) the focus is on \(focus()), not \(want)")
        }
    }

    /// A new screen is announced once. A cursor, a value or a report is not.
    private static func announcements() {
        let booth = Booth(.named("ready"))
        func said(_ want: String...) {
            let new = Array(booth.desk.said.dropFirst(heard))
            heard = booth.desk.said.count
            expect(new == want,"VoiceOver says \(new), not \(want)")
        }
        var heard = 0
        for button in [Screens.Button.down,.right,.right,.up,.up] { booth.key(button) }
        booth.rig.c.receive(Situation.report("low"))
        booth.turn()
        said()
        booth.key(.left); booth.key(.enter)
        said("Menu")
        booth.key(.down)
        said()
        booth.key(.back); booth.key(.up); booth.key(.right); booth.key(.enter)
        said("Ready. Memory is low","Stop. Stop the server? Frees 44.1 GiB. Chats are kept.")
        booth.key(.left); booth.key(.enter)
        said("Stopping. Freeing the memory. Please wait")
        while booth.rig.c.working { booth.turn() }
        booth.turn()
        said("Offline. No model loaded")
        booth.key(.main)
        while booth.rig.c.working { booth.turn() }
        booth.turn()
        said("Starting. Splash, Original. Please wait","Done. Splash is running.")
    }

    private static func tooltips() {
        func tip(_ booth: Booth, _ name: String) -> String {
            guard let zone = booth.rig.screens.zones.last(where:{ $0.name == name && $0.height > 0 }) else { return "no \(name)" }
            let at = NSPoint(x:(CGFloat(zone.x)+CGFloat(zone.width)/2)*4,y:(CGFloat(zone.y)+CGFloat(zone.height)/2)*4)
            return booth.glass.view(booth.glass,stringForToolTip:0,point:at,userData:nil)
        }
        for name in busyPaths { for path in paths {
            let booth = Booth(.named(name))
            booth.rig.press(path)
            booth.glass.beat()
            for zone in booth.rig.screens.zones where [.row,.scale,.key].contains(zone.role) {
                expect(tip(booth,zone.name) == zone.help && zone.help.hasSuffix("."),"\(name), \(keys(path)): the tooltip of \(zone.name) is “\(tip(booth,zone.name))”")
            }
        } }
        let booth = Booth(.named("generating"))
        expect(tip(booth,"Speed") == "The average of the server.","before the second reading: \(tip(booth,"Speed"))")
        var next = booth.desk.report
        next.generated! += 260
        booth.rig.c.receive(next,at:Date(timeIntervalSinceReferenceDate:2.5))
        booth.turn()
        expect(tip(booth,"Speed") == "Live: the answer in progress.","after the second reading: \(tip(booth,"Speed"))")
        expect(tip(booth,"Status") == "Qwen4-35B-A3B in oQ4e, 128K of context on the server","the model: \(tip(booth,"Status"))")
        expect(tip(Booth(.named("low")),"Memory") == "Memory of the engine. Memory pressure on this Mac: warning.","the memory: \(tip(Booth(.named("low")),"Memory"))")
    }

    // MARK: Menus and the app

    private static func menus() {
        func list(_ menu: NSMenu) -> String {
            menu.items.map { item in
                if let sub = item.submenu { return "\(item.title) [\(list(sub))]" }
                let key = item.keyEquivalent.isEmpty ? "" : " \(item.keyEquivalentModifierMask.contains(.option) ? "⌥" : "")⌘\(item.keyEquivalent.uppercased())"
                return item.isSeparatorItem ? "-" : item.title+key
            }.joined(separator:", ")
        }
        let pilot = Booth(.named("ready")).pilot
        expect(list(pilot.mainMenu()) == "qwe-qwe pilot [About qwe-qwe pilot, -, Hide qwe-qwe pilot ⌘H, Hide Others ⌥⌘H, Show All, -, Quit qwe-qwe pilot ⌘Q], "
               + "File [Show qwe-qwe pilot ⌘1, Refresh ⌘R, Save Only ⌘S, -, Close ⌘W], Edit [Copy Message ⌘C], Window [Minimize ⌘M]","the menus: \(list(pilot.mainMenu()))")
        expect(list(pilot.barMenu()) == "Show qwe-qwe pilot ⌘1, -, Quit qwe-qwe pilot ⌘Q","the menu of the goose: \(list(pilot.barMenu()))")

        /// The commands that are not gray, and one of them chosen.
        func enabled(_ booth: Booth) -> String {
            let items = booth.pilot.mainMenu().items.flatMap { $0.submenu!.items }.filter { $0.target === booth.pilot }+[booth.pilot.barMenu().items.last!]
            return items.filter(booth.pilot.validateMenuItem).map { $0.title.split(separator:" ")[0] }.joined(separator:" ")
        }
        func choose(_ title: String, _ booth: Booth) {
            let item = booth.pilot.mainMenu().items.flatMap { $0.submenu!.items }.first { $0.title == title }!
            _ = booth.pilot.perform(item.action!)
        }
        for s in Situation.all {
            let booth = Booth(s), save = booth.rig.c.canSave, copy = booth.rig.screens.message != nil
            expect(enabled(booth) == "Show Refresh \(save ? "Save " : "")\(copy ? "Copy " : "")Quit","\(s.name): the menus offer \(enabled(booth))")
            choose("Copy Message",booth); choose("Save Only",booth)
            booth.rig.wait()
            expect(booth.desk.sent.count == (save ? 1 : 0) && booth.desk.copied.count == (copy ? 1 : 0),"\(s.name): a gray command works, or another does not")
        }
        let copy = Booth(.named("damaged"))
        choose("Copy Message",copy)
        expect(copy.desk.copied == ["Could not read the selected model version. Open qwe-qwe pilot and apply a version. Repair writes Original to the file."],"copied \(copy.desk.copied)")
        let closed = Booth(.named("edit, offline"))
        closed.window.shown = false
        expect(enabled(closed) == "Show Quit","a closed window offers \(enabled(closed))")

        let fresh = Booth(.named("unreadable"))
        choose("Refresh",fresh); choose("Refresh",fresh)
        fresh.rig.wait()
        expect(fresh.desk.reads == 1 && fresh.rig.screens.place == .home,"Refresh reads \(fresh.desk.reads) times")

        // No quitting during a change.
        let busy = Booth(Situation(name:"",edit:{ $0.desk.stuck = true; $0.press(.right,.main) }))
        expect(enabled(busy) == "Show" && busy.pilot.applicationShouldTerminate(NSApp) == .terminateCancel && busy.desk.warned == ["A change is in progress"],"a change can be cut off")
        let idle = Booth(.named("edit"))
        expect(idle.pilot.applicationShouldTerminate(NSApp) == .terminateNow && idle.desk.warned.isEmpty,"an idle panel does not quit")
    }

    /// The rule of 1.1: at once, then often in front, seldom behind and never
    /// when the window is closed.
    private static func polling() {
        let normal = Pilot(Glass(Screens(Controller(bridge:Desk().bridge))),in:Stand())
        expect(normal.pauses == (2.5,10),"the panel reads every \(normal.pauses) s")
        let booth = Booth(.named("ready"),pauses:(0.03,0.4))
        func reads(_ seconds: TimeInterval) -> Int {
            let before = booth.desk.reads
            RunLoop.main.run(until:Date().addingTimeInterval(seconds))
            return booth.desk.reads-before
        }
        let note = Notification(name:NSWindow.didBecomeKeyNotification)
        booth.pilot.windowDidBecomeKey(note)
        let front = reads(0.3)
        expect(front > 3 && front < 12,"in front: \(front) reads in ten pauses")
        booth.window.front = false
        booth.pilot.windowDidResignKey(note)
        let behind = reads(0.3)
        expect(behind == 1,"behind: \(behind) reads before the first pause ends")
        booth.window.shown = false
        let hidden = reads(0.6)
        expect(hidden == 0,"closed: \(hidden) reads")
        booth.pilot.windowDidResignKey(note)
        expect(reads(0.1) == 0,"a closed window reads")
        // Back on the screen, but not in front.
        booth.window.shown = true
        for _ in 0..<2 { booth.pilot.windowDidChangeOcclusionState(note); booth.turn() }
        let back = reads(0.1)
        expect(booth.desk.reads == 1+front+behind && back == 0,"a window that comes back has \(booth.desk.reads) reads, not \(1+front+behind)")
    }

    private static func marks() {
        var pictures = [[Bool]]()
        for honk in [false,true] {
            let image = Mark.menuBar(honk:honk), rep = NSBitmapImageRep(cgImage:image.cgImage(forProposedRect:nil,context:nil,hints:nil)!)
            expect(image.isTemplate && image.size == NSSize(width:23,height:17) && rep.pixelsWide == 46 && rep.pixelsHigh == 34,"the goose in the menu bar is \(image.size)")
            var lcd = Lcd()
            lcd.goose(.menuBar,honk:honk)
            let seen = (0..<34*46).map { rep.colorAt(x:$0%46,y:$0/46)!.alphaComponent }
            expect(seen.allSatisfy { $0 == 0 || $0 == 1 } && seen.map { $0 == 1 } == (0..<34*46).map { lcd[$0%46,$0/46] },"a dot of the goose in the menu bar is not one pixel")
            pictures.append(seen.map { $0 == 1 })
        }
        expect(pictures[0] != pictures[1],"the goose in the menu bar does not open its beak")
        let icon = NSBitmapImageRep(cgImage:Mark.icon(512))
        func color(_ x: Int, _ y: Int) -> CGFloat { let c = icon.colorAt(x:x,y:y)!; return c.alphaComponent == 0 ? -1 : c.brightnessComponent }
        expect(color(5,5) == -1 && color(256,60) > 0.8 && color(256,88) < 0.3 && color(150,130) > 0.7,"the icon is not a silver case with a light screen")
    }
}
