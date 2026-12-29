import Foundation
import Combine

/// The logic behind the screen, driven by reports, keys and clicks. It never
/// starts the helper: `Desk` answers instead.
@MainActor enum Checks {
    private static var count = 0, problems = [String]()
    static func expect(_ fine: Bool, _ what: @autoclosure () -> String) {
        count += 1
        if !fine { problems.append(what()) }
    }

    static func run() {
        for check in [drawings,settings,messages,situations,functions,repeats,changes,rows,edits,restarts,liveSpeed,scales,blanks,stillness,wandering]+window { check() }
        if problems.isEmpty {
            print("PASS · \(count) checks of the screen in \(Situation.all.count) situations")
            return
        }
        for p in problems.prefix(30) { print("FAIL · \(p)") }
        print("FAIL · \(problems.count) of \(count) checks of the screen")
        exit(1)
    }

    // MARK: What is on the screen

    /// Every character is drawn, nothing leaves the screen, touches a scale or
    /// lies on another text.
    private static func layout(_ lcd: Lcd, _ place: Screens.Place, _ name: @autoclosure () -> String) {
        for (i,l) in lcd.lines.enumerated() {
            let right = l.x+l.width, bottom = l.y+l.face.height
            expect(l.text.allSatisfy(l.face.draws),"\(name()): no picture for a character in “\(l.text)”")
            expect(l.x >= 0 && l.y >= 0 && right <= Lcd.width && bottom <= Lcd.height,"\(name()): “\(l.text)” leaves the screen")
            if [.home,.checking].contains(place) && l.y > 8 && l.y < 53 {
                expect(l.x >= 9 && right <= 102,"\(name()): “\(l.text)” touches a scale")
            }
            for other in lcd.lines.dropFirst(i+1) where l.x < other.x+other.width && other.x < right && l.y < other.y+other.face.height && other.y < bottom {
                expect(false,"\(name()): “\(l.text)” lies on “\(other.text)”")
            }
        }
    }
    /// The painted words: title, text above the settings, then the keys. A
    /// solid key is in (), a framed one in [].
    static func words(_ rig: Rig) -> String {
        let lcd = rig.look()
        let keys = lcd.lines.filter { $0.y >= 139 }.map { l -> String in
            if l.face.height != Lcd.Face.key.height { return l.text }
            if lcd[l.x-3,l.y-1] { return "(\(l.text))" }
            return lcd[l.x-4,l.y-2] ? "[\(l.text)]" : l.text
        }
        let limit = [.home,.checking].contains(rig.screens.place) ? 53 : 139
        let text = lcd.lines.dropFirst().filter { $0.y < limit }.map(\.text).joined(separator:" ")
        return "\(lcd.lines[0].text) | \(text) | \(keys.joined(separator:" "))"
    }

    private static func drawings() {
        for code in 33...126 { expect(Lcd.Face.small.draws(Character(UnicodeScalar(code)!)),"the small face has no \(UnicodeScalar(code)!)") }
        for c in "–—’…" { expect(Lcd.Face.small.draws(c),"the small face has no \(c)") }
        var strange = Lcd()
        strange.text("ж",0,0)
        expect(!Lcd.Face.small.draws("ж") && strange.dots.filter { $0 }.count == 18,"an unknown character is not a hollow box")
        for pose in [Lcd.Pose.appIcon,.menuBar] {
            var shut = Lcd(), open = Lcd()
            shut.goose(pose); open.goose(pose,honk:true)
            expect(shut.dots.contains(true) && shut.dots != open.dots,"the goose looks the same with its beak open")
        }
        // The snake stays inside its frame however long the weights load.
        var snake = Snake()
        for i in 0..<3000 {
            snake.step()
            if i%50 > 0 { continue }
            var lcd = Lcd()
            snake.draw(on:&lcd)
            let ink = lcd.dots.enumerated().filter(\.element).map { ($0.offset%Lcd.width,$0.offset/Lcd.width) }
            expect(ink.allSatisfy { (3...106).contains($0.0) && (14...117).contains($0.1) },"the snake leaves its frame")
        }
    }

    // MARK: Messages

    /// The string literals of a Python or Swift file. Neighbors in Python are
    /// joined, and what is computed at run time becomes a long stand-in.
    private static func literals(_ path: String) -> [String] {
        let swift = path.hasSuffix(".swift"), text = Array(try! String(contentsOfFile:path,encoding:.utf8))
        var out = [String](), i = 0, end = -1
        func at(_ k: Int, _ s: String) -> Bool { k+s.count <= text.count && String(text[k..<k+s.count]) == s }
        while i < text.count {
            if at(i,swift ? "//" : "#") { while i < text.count && text[i] != "\n" { i += 1 }; continue }
            if at(i,"\"\"\"") { i += 3; while !at(i,"\"\"\"") { i += 1 }; i += 3; continue }
            guard text[i] == "\"" || !swift && text[i] == "'" else { i += 1; continue }
            let quote = text[i], formatted = !swift && i > 0 && text[i-1] == "f"
            var s = "", k = i+1
            while text[k] != quote {
                if at(k,"\\(") || formatted && text[k] == "{" {
                    if swift { k += 1 }
                    var depth = 0
                    repeat { depth += "({".contains(text[k]) ? 1 : ")}".contains(text[k]) ? -1 : 0; k += 1 } while depth > 0
                    s += swift ? "Uncensored" : "model_settings.json"
                } else if text[k] == "\\" { s += text[k+1] == "n" ? "\n" : String(text[k+1]); k += 2 }
                else { s.append(text[k]); k += 1 }
            }
            let between = end < 0 ? "," : String(text[end..<i]).trimmingCharacters(in:.whitespacesAndNewlines)
            if !swift && (between == "" || between == "f") { out[out.count-1] += s } else { out.append(s) }
            i = k+1; end = i
        }
        return out
    }
    private static func messages() {
        let pilot = literals("Sources/pilot.py"), engine = literals("Sources/engine.py"), panel = literals("Sources/State.swift")
        let restored = " Previous settings restored.", api = "API error "
        expect(pilot.contains(restored) && engine.contains(api) && engine.contains(" on /"),"the endings of the helper messages have changed")
        let model = engine[engine.firstIndex { $0.hasPrefix("Qwen4-") }!]
        let known = ["Leave at least 8K for instructions and tools. Reduce the history or reserve.","oMLX could not load Qwen4.",
                     "Limits saved. Use Reload Limits when bb is idle.","Could not access the local server or its files. Check the engine logs.",
                     "model_settings.json changed elsewhere. Refresh first.","The files of Uncensored are missing on this Mac."]
        // Any text with a space may be a message. A few paths among them do no harm.
        let all = (pilot+engine+panel).map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { $0.contains(" ") }
            + [api+"500 on /v1/models/\(model)/load"]
        for text in known { expect(all.contains(text),"“\(text)” was not found in the sources") }
        expect(all.count > 130,"only \(all.count) texts were found in the sources")
        func shown(_ text: String, _ rig: Rig, _ title: String) {
            let lcd = rig.look(), body = lcd.lines.dropFirst().filter { $0.y < 139 }
            func bare(_ s: String) -> String { s.filter { $0 != " " && $0 != "\n" } }
            layout(lcd,rig.screens.place,text)
            expect(lcd.lines[0].text == title && bare(body.map(\.text).joined()) == bare(text),"not shown in full: \(text)")
            expect(body.allSatisfy { $0.y > 9 && $0.y+9 <= 139 },"runs into the title or the keys: \(text)")
            expect(rig.screens.message.map(bare) == bare(text),"Copy Message gives another text: \(text)")
        }
        for text in all {
            for ending in ["",restored] {
                let rig = Rig(.named("edit"))
                rig.desk.refusal = text+ending
                shown(text+ending,rig.press(.main).wait(),"Error")
            }
            let rig = Rig(.named("ready"))
            rig.c.issue = text
            shown(text,rig,"Error")
        }
        for text in ["Limits saved. Use Reload Limits when bb is idle.","Some levels were not copied. Review the chats in bb."] {
            let rig = Rig(.named("edit"))
            rig.desk.warning = text
            shown(text,rig.press(.main).wait(),"Check")
        }
        for s in Situation.all where Rig(s).c.matter?.full != nil {
            let rig = Rig(s), title = rig.c.state?.phase == "error" ? "Error" : "Check", text = rig.c.matter!.full!
            rig.screens.click(55,30)
            shown(text,rig,title)
        }
    }

    // MARK: Situations

    /// What each situation shows and offers, as `words` writes it.
    private static let screens = [
        "checking":"Checking | Finding server | One moment",
        "unreadable":"Error | Could not access the local server or its files. Check the engine logs. | Menu (Retry)",
        "unreadable later":"Error | The local server did not respond. Refresh after startup. | Menu (Retry)",
        "ready":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "uncensored":"Ready | 105.7 tok/s 25.2 GiB Uncensored, Splash | Menu Stop",
        "reading":"Reading | – tok/s 25.2 GiB 55% | Menu",
        "generating":"Generating | 105.7 tok/s 25.2 GiB 1 240 tokens | Menu",
        "weights":"Loading | – tok/s 9.6 GiB Loading weights | Menu",
        "sleeping":"Standby | – tok/s 1.2 GiB Loads on demand | Menu Stop",
        "stopped":"Stopped | z Z No model loaded | Menu [Start]",
        "offline":"Offline | z Z No model loaded | Menu [Start]",
        "fault":"Error | The server reports a fault. | Menu Stop",
        "fault and busy":"Error | The server reports a fault. | Menu",
        "fault and another version":"Error | The server reports a fault. | Menu Stop",
        "low":"Ready | 105.7 tok/s 44.1 GiB Memory is low | Menu Stop",
        "low, reading":"Memory is low | – tok/s 44.1 GiB 55% | Menu",
        "low, generating":"Generating | 105.7 tok/s 44.1 GiB Memory is low | Menu",
        "low, edited":"Memory is low | Switch to oMLX? About 15 s. Chats are kept. | [Switch] Reset",
        "low, limits differ":"Memory is low | Server and Pi limits differ. No restart. | Menu [Sync]",
        "drift":"Ready | Server and Pi limits differ. No restart. | Menu [Sync]",
        "drift, restart":"Ready | Server and Pi limits differ. Server restarts. | Menu [Restart]",
        "drift, offline":"Offline | Server and Pi limits differ. Start applies it. | Menu [Start]",
        "drift, oMLX":"Ready | Server and Pi limits differ. No restart. | Menu [Sync]",
        "mismatch":"Ready | Uncensored runs, Original is set. Load restarts it. | Menu [Load]",
        "mismatch, take the running one":"Ready | Load Uncensored? Fewer refusals. Server restarts. | [Switch] Reset",
        "mismatch, edited":"Ready | Back to Original? Server restarts. Chats are kept. | [Switch] Reset",
        "unknown":"Ready | Unknown weights on the server. Load restarts it. | Menu [Load]",
        "unknown, edited":"Ready | Load Uncensored? Fewer refusals. Server restarts. | [Switch] Reset",
        "damaged":"Ready | The version file is damaged. No restart. | Menu [Repair]",
        "damaged, offline":"Offline | The version file is damaged. Start repairs it. | Menu [Start]",
        "damaged, another context":"Ready | The version file is damaged. Server restarts. | Menu [Restart]",
        "damaged, unknown weights":"Ready | The version file is damaged. Server restarts. | Menu [Load]",
        "damaged, edited":"Ready | Load Uncensored? Fewer refusals. Server restarts. | [Switch] Reset",
        "damaged, response":"Ready | Apply new limits? No restart. | [Apply] Reset",
        "reload":"Ready | bb needs the new limits. | Menu [Reload]",
        "reload, offline":"Offline | bb needs the new limits. Start sends them. | Menu [Start]",
        "reload, no bb":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "busy in bb":"Ready | 105.7 tok/s 25.2 GiB Busy in bb | Menu",
        "no bb":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "no chats":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "one chat":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "equal chats":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "no files":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "no files, running":"Ready | 105.7 tok/s 25.2 GiB Uncensored, Splash | Menu Stop",
        "no previous":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "oMLX":"Ready | 77.8 tok/s 21.9 GiB Original, oMLX | Menu Stop",
        "oMLX, nothing measured":"Ready | – tok/s – GiB Original, oMLX | Menu Stop",
        "oMLX, generating":"Generating | 77.8 tok/s 21.9 GiB Original, oMLX | Menu",
        "oMLX, new limits":"Ready | Apply new limits? No restart. | [Apply] Reset",
        "odd limits":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "largest limits":"Ready | 105.7 tok/s 25.2 GiB Original, Splash | Menu Stop",
        "edit":"Ready | Switch to oMLX? About 15 s. Chats are kept. | [Switch] Reset",
        "edit, version":"Ready | Load Uncensored? Fewer refusals. Server restarts. | [Switch] Reset",
        "edit, version back":"Ready | Back to Original? Server restarts. Chats are kept. | [Switch] Reset",
        "edit, limits":"Ready | Restart with new limits? Chats are kept. | [Restart] Reset",
        "edit, quality":"Ready | Experimental: replies up to 24K. | [Apply] Reset",
        "edit, reasoning":"Ready | New Pi default? Chats keep theirs. | [Apply] Reset",
        "edit, history":"Ready | Apply new limits? No restart. | [Apply] Reset",
        "edit, bad reserve":"Ready | Reserve must beat Response by 4K. | Reset",
        "edit, bad context":"Ready | These limits do not fit the context. | Reset",
        "edit, offline":"Offline | Start with these settings? Cmd-S only saves them. | [Start] Reset",
        "edit, stopped":"Stopped | Start with these settings? Cmd-S only saves them. | [Start] Reset",
        "edit, generating":"Generating | Restart with new limits? Chats are kept. | Reset Wait for Qwen",
        "edit, busy in bb":"Ready | Switch to oMLX? About 15 s. Chats are kept. | Reset Wait for Qwen",
        "conflict":"Ready | Changed elsewhere. Use your edits? Server restarts. | [Switch] Reset",
        "conflict, no restart":"Ready | Settings changed elsewhere. Use your edits? | [Apply] Reset",
        "conflict, offline":"Offline | Settings changed elsewhere. Use your edits? | [Start] Reset",
        "conflict, bad reserve":"Ready | Settings changed elsewhere. Reset to see them. | Reset",
        "conflict, generating":"Generating | Changed elsewhere. Use your edits? Server restarts. | Reset Wait for Qwen",
    ]

    private static func situations() {
        for s in Situation.all {
            let rig = Rig(s), seen = words(rig)
            expect(seen == screens[s.name],"\(s.name): \(seen)")
            for path in paths {
                let rig = Rig(s).press(path)
                layout(rig.look(),rig.screens.place,"\(s.name), \(keys(path))")
            }
        }
    }
    static func keys(_ path: [Screens.Button]) -> String { path.map { "\($0)" }.joined(separator:" ") }
    /// The keys that open every screen from the home screen. Where the bottom
    /// keys differ, a path leads elsewhere, and that is as good.
    static let paths: [[Screens.Button]] = {
        let more: [Screens.Button] = [.up,.up,.enter], menu: [Screens.Button] = [.up,.left,.enter]
        func down(_ n: Int) -> [Screens.Button] { Array(repeating:.down,count:n) }
        return [[],more,menu,[.up,.right,.enter]] + (0..<5).map { down($0)+[.enter] } + (0..<4).map { more+down($0)+[.enter] }
            + (0..<4).map { menu+down($0)+[.enter] } + [menu+down(2)+[.enter,.enter]]
    }()

    // MARK: Functions

    /// What the helper gets, by 1.1 rules: the state the owner saw and the edits.
    private static func check(_ change: Change?, _ action: String, _ rig: Rig, _ before: Snapshot, _ name: String,
                              engine: String? = nil, version: String? = nil, profile: Profile? = nil, levels: [String:String]? = nil) {
        guard let change else { expect(false,"\(name): nothing was sent"); return }
        expect(change.action == action,"\(name) sent \(change.action)")
        expect(change.expectedEngine == before.engine && change.expected == before.profile && change.expectedVersion == before.version
               && change.expectedLevels == levels,"\(name) expects another state")
        expect(change.engine == engine ?? before.preferred && change.version == version ?? before.version ?? before.runningVersion ?? "original"
               && change.profile == profile ?? before.profile,"\(name) asks for other settings")
        expect(rig.desk.sent.count == 1,"\(name) sent \(rig.desk.sent.count) changes")
    }
    private static func functions() {
        let menu: [Screens.Button] = [.up,.left,.enter], yes: [Screens.Button] = [.left,.enter]
        /// Plays the keys, compares the change and reads the last screen.
        func play(_ state: String, _ keys: [Screens.Button], _ action: String, then end: String,
                  engine: String? = nil, version: String? = nil, profile: Profile? = nil, levels: [String:String]? = nil) {
            let rig = Rig(.named(state)), before = rig.c.state!, name = "\(state) \(action)"
            rig.press(keys)
            expect(rig.screens.place == .work,"\(name): no sign of the work")
            layout(rig.look(),.work,name)
            rig.wait()
            check(rig.desk.sent.first,action,rig,before,name,engine:engine,version:version,profile:profile,levels:levels)
            let seen = words(rig)
            expect(seen == end,"\(name) ends with: \(seen)")
            layout(rig.look(),rig.screens.place,name)
            // The end is over with one key, and the panel shows the new state without questions.
            rig.press(.enter)
            expect(!rig.c.editing && (rig.screens.place == .home || action == "stop"),"\(name): edits are left")
        }
        let small = Profile.balance.applying(.speed), quality = Profile.balance.applying(.quality)
        play("offline",[.main],"start",then:"Done | Splash is running. | (OK)")
        play("stopped",[.up,.enter],"start",then:"Done | Splash is running. | (OK)")
        play("ready",[.up,.right,.enter]+yes,"stop",then:"Offline | z Z No model loaded | Menu [Start]")
        play("fault",[.up,.right,.enter]+yes,"stop",then:"Offline | z Z No model loaded | Menu [Start]")
        play("drift",menu+[.enter]+yes,"stop",then:"Offline | Server and Pi limits differ. Start applies it. | Menu [Start]")
        play("stopped",menu+[.enter]+yes,"stop",then:"Offline | z Z No model loaded | Menu [Start]")
        play("ready",menu+[.enter]+yes,"restart",then:"Done | Splash is running. | (OK)")
        play("oMLX",menu+[.enter]+yes,"restart",then:"Done | oMLX is running. | (OK)")
        play("ready",[.right,.main],"apply",then:"Done | oMLX is running. | (OK)",engine:"omlx")
        play("ready",[.enter,.down,.enter,.main],"apply",then:"Done | oMLX is running. | (OK)",engine:"omlx")
        play("ready",[.down,.right,.main],"apply",then:"Done | Uncensored is loaded. | (OK)",version:"uncensored")
        play("uncensored",[.down,.left,.main],"apply",then:"Done | Original is loaded. | (OK)",version:"original")
        play("ready",[.down,.down,.left,.main],"apply",then:"Done | New limits are live. | (OK)",profile:small)
        play("ready",[.down,.down,.right,.up,.up,.up,.enter],"apply",then:"Done | Saved. The server kept running. | (OK)",profile:quality)
        play("oMLX, new limits",[.main],"apply",then:"Done | Saved. The server kept running. | (OK)",profile:small)
        play("edit, offline",[.main],"start",then:"Done | Splash is running. | (OK)",profile:small)
        play("drift",[.main],"apply",then:"Done | Splash is running. | (OK)")
        play("drift, restart",[.main],"apply",then:"Done | Splash is running. | (OK)")
        play("drift, offline",[.main],"start",then:"Done | Splash is running. | (OK)")
        play("mismatch",[.main],"apply",then:"Done | Splash is running. | (OK)")
        play("unknown",[.main],"apply",then:"Done | Splash is running. | (OK)")
        play("damaged",[.main],"apply",then:"Done | Splash is running. | (OK)")
        play("reload",[.main],"reload",then:"Done | bb takes the limits on the next turn. | (OK)")
        play("ready",menu+[.down,.enter,.main],"apply",then:"Done | New limits are live. | (OK)",profile:small)
        play("ready",menu+[.down,.down,.enter,.enter]+yes,"copyReasoning",then:"Done | bb chats updated. | (OK)",levels:["a":"high","b":"low"])

        // Something is left of an engine, and it may be of either.
        for engine in ["splash","omlx"] {
            let left = Rig(Situation(name:"",report:{ $0.turnOff("standby"); $0.preferred = engine }))
            left.desk.stuck = true
            for (keys,want) in [(menu,"Menu | Stop Quit the engine | Select Back"),([.enter],"Stop | Quit the engine? No model is loaded. Chats are kept. | Stop (Back)"),
                                (yes,"Stopping | Quitting the engine | Please wait")] {
                left.press(keys)
                expect(words(left) == want,"stopped, \(engine): \(words(left))")
            }
        }

        // Command-S keeps the edits and leaves the server off.
        for name in ["edit, offline","edit, stopped","drift, offline","ready","edit","edit, bad reserve"] {
            let rig = Rig(.named(name)), before = rig.c.state!, off = !before.online
            rig.screens.save()
            rig.wait()
            if off { check(rig.desk.sent.first,"apply",rig,before,"save, \(name)",engine:rig.c.chosen,profile:rig.c.draft) }
            expect(rig.desk.sent.count == (off ? 1 : 0) && (!off || words(rig) == "Done | Saved. The server stays off. | (OK)"),"save, \(name): \(words(rig))")
        }
        for (state,folder) in [("ready","Library/Application Support/Qwen Switch/logs"),("oMLX",".omlx/logs")] {
            let rig = Rig(.named(state)).press(menu+[.up,.enter])
            expect(rig.desk.opened.count == 1 && rig.desk.opened[0].path.hasSuffix(folder),"Logs opened \(rig.desk.opened)")
        }
        // Nothing to restore, no item. Busy or not, restoring is only an edit.
        func items(_ rig: Rig) -> [String] {
            rig.press(menu)
            var out = [String]()
            while true {
                let item = rig.look().lines[1].text
                if out.contains(item) { return out }
                out.append(item)
                rig.press(.down)
            }
        }
        for (state,want) in [("ready","Restart Restore Chats Logs"),("no previous","Restart Chats Logs"),("generating","Restore Chats Logs"),
                             ("fault","Restart Restore Chats Logs"),("drift","Stop Restore Chats Logs"),("offline","Restore Chats Logs"),("stopped","Stop Restore Chats Logs")] {
            let seen = items(Rig(.named(state))).joined(separator:" ")
            expect(seen == want,"the menu in \(state): \(seen)")
        }
        let failed = Rig(.named("unreadable")).press(.left,.enter)
        expect(failed.screens.place == .menu,"no way from an error to the menu")
        // Retry reads once, however often it is pressed, and shows what it found.
        let retry = Rig(.named("unreadable"))
        retry.press(.enter,.enter,.enter).wait()
        expect(retry.desk.reads == 1 && words(retry).hasPrefix("Ready"),"Retry: \(retry.desk.reads) reads, \(words(retry))")
        let again = Rig(.named("ready"))
        again.desk.unreadable = "The local server did not respond. Refresh after startup."
        again.press(.right,.main).wait().press(.enter)
        expect(words(again) == "Error | The local server did not respond. Refresh after startup. | Menu (Retry)","after a failed read: \(words(again))")
        // While it reads there is no key to press.
        let reading = Rig(.named("unreadable later")).press(.up,.enter)
        expect(words(reading).hasSuffix("| One moment"),"a read in progress shows \(words(reading))")
        reading.press(.enter,.down,.enter).wait()
        expect(reading.screens.place == .home,"keys during a read lead to \(reading.screens.place)")
        // Chats asks bb again, and the answer replaces the text on the screen.
        let chats = Rig(.named("no bb"))
        chats.desk.bb = Situation.named("ready").bb
        chats.press(menu+[.down,.down,.enter]).wait()
        expect(chats.desk.looks == 1 && words(chats) == "Chats | 2 Qwen chats in bb, 1 is not on High. | (Copy) Back","Chats: \(words(chats))")
        for (state,want) in [("one chat","1 Qwen chat in bb, it is not on High. | (Copy) Back"),("equal chats","2 Qwen chats in bb, all are on High. | (OK)"),
                             ("no chats","No Qwen chats are open in bb. | (OK)"),("drift","2 Qwen chats in bb, 1 is not on High. | (OK)")] {
            let rig = Rig(.named(state)).press(menu+[.down,.down,.enter]).wait()
            expect(words(rig) == "Chats | "+want,"Chats in \(state): \(words(rig))")
        }
        // An edit undone by hand is no conflict any more.
        let calm = Rig(.named("conflict"))
        calm.press(.left)
        calm.c.receive(calm.desk.report,at:Date(timeIntervalSinceReferenceDate:5))
        expect(!calm.c.editing && !calm.c.conflict,"a conflict without edits stays")
        // A version chosen with a damaged file survives the next read.
        let damaged = Rig(.named("damaged, edited"))
        damaged.c.receive(damaged.desk.report.settled,at:Date(timeIntervalSinceReferenceDate:5))
        expect(damaged.c.editing && damaged.c.version == "uncensored","the next read undid the choice of a version")
        // The wheel walks a list one step at a time and stops at its ends.
        let wheel = Rig(.named("ready")).press(menu)
        for (i,delta) in [30.0,30,-10,-10,-10].enumerated() { wheel.screens.wheel(delta,at:Double(i)) }
        expect(wheel.look().lines[1].text == "Restore","two notches down and one up show \(wheel.look().lines[1].text)")
        for i in 10..<20 { wheel.screens.wheel(30,at:Double(i)) }
        expect(wheel.look().lines[1].text == "Logs","the wheel does not stop at the last item")
        wheel.screens.wheel(-30,at:20); wheel.screens.wheel(-30,at:20.05)
        expect(wheel.look().lines[1].text == "Chats","one flick of the wheel is more than one step")
    }

    // MARK: Repeated input

    /// The state in which each screen is tried. Home is tried in all of them.
    static let busyPaths = ["ready","offline","stopped","drift","damaged","edit","edit, offline","conflict","unreadable","busy in bb"]

    /// Clicks and Return in every place. A repeat may move the cursor, but it
    /// must not send more than one press does.
    private static func repeats() {
        for s in Situation.all {
            for path in busyPaths.contains(s.name) ? paths : [[]] {
                let first = Rig(s).press(path)
                for (i,zone) in first.targets.enumerated() { for quick in [true,false] {
                    let rig = quick || i > 0 ? Rig(s).press(path) : first
                    if rig.screens.place != first.screens.place { continue }
                    let past = rig.desk.sent.count
                    rig.click(zone)
                    let once = rig.desk.sent.count-past+(rig.c.working ? 1 : 0)
                    for n in 2...3 {
                        if !quick { rig.wait() }
                        rig.click(zone,count:n)
                    }
                    rig.wait()
                    expect(rig.desk.sent.count-past <= once,"\(s.name), \(keys(path)): a triple click on \(zone.name) \(zone.act!) sent \(rig.desk.sent.map(\.action))")
                } }
                for button in [Screens.Button.enter,.main] { for quick in [true,false] { for held in [true,false] {
                    let rig = Rig(s).press(path), past = rig.desk.sent.count
                    rig.press(button)
                    let once = rig.desk.sent.count-past+(rig.c.working ? 1 : 0), place = rig.screens.place
                    for _ in 0..<(held ? 30 : 2) {
                        if !quick { rig.wait() }
                        rig.press([button],held:held)
                    }
                    expect(!held || !quick || rig.screens.place == place,"\(s.name), \(keys(path)): \(button) kept down leaves \(place)")
                    rig.wait()
                    expect(rig.desk.sent.count-past <= once,"\(s.name), \(keys(path)): \(button) again sent \(rig.desk.sent.map(\.action))")
                } } }
            }
            // The same with the cursor on each of the two keys.
            for side in [Screens.Button.left,.right] {
                let rig = Rig(s).press(.up,side)
                rig.press(.enter)
                let once = rig.c.working ? 1 : 0
                rig.press(.enter,.enter).wait()
                expect(rig.desk.sent.count <= once,"\(s.name): Return three times on the \(side) key sent \(rig.desk.sent.map(\.action))")
            }
        }
        // What takes the place of a key is not pressed by the rest of a double click.
        for name in ["edit, offline","edit"] {
            let rig = Rig(.named(name)), reset = rig.targets.last!
            for n in 1...3 { rig.click(reset,count:n) }
            expect(rig.screens.place == .home && !rig.c.editing && !rig.c.working,"\(name): a triple click on Reset goes on to \(rig.screens.place)")
        }
        let old = Rig(.named("edit, offline")), key = old.targets.last!
        old.c.reset()
        old.screens.click(key.x+1,key.y+1)
        expect(!old.c.working,"a click meant for Reset pressed Start")
    }

    /// A report can come right before a key is pressed. The key then does what
    /// it was painted with, or nothing.
    private static func changes() {
        typealias Side = Screens.Side
        func name(_ side: Side, _ rig: Rig) -> String? {
            for case .key(side,let name) in rig.screens.zones.map(\.act) { return name }
            return nil
        }
        /// The solid or framed key.
        func main(_ rig: Rig) -> String? {
            words(rig).split(separator:"|").last!.split { "([".contains($0) }.dropFirst().last.map { String($0.prefix { !")]".contains($0) }) }
        }
        let known = Situation.all.filter { !$0.silent }, reports = known.map { (name:$0.name,rig:Rig($0)) }
        for a in known { for b in reports {
            func report(to rig: Rig) {
                rig.c.receive(b.rig.desk.report.settled,at:Date(timeIntervalSinceReferenceDate:9))
                (rig.c.bb,rig.c.issue) = (b.rig.c.bb,b.rig.c.issue)
            }
            let title = "\(a.name), then \(b.name)", old = Rig(a), new = Rig(a)
            report(to:new)
            new.look()
            for side in [Side.left,.right] {
                guard let was = name(side,old), was != name(side,new) else { continue }
                let rig = Rig(a), key = rig.targets.last { $0.act == .key(side,was) }!
                rig.hover(key.x,key.y)
                report(to:rig)
                let place = rig.screens.place
                rig.screens.press(.enter)
                expect(rig.screens.place == place,"\(title): Return meant for \(was) leads to \(rig.screens.place)")
                // Painted anew, the cursor is off the key, and Return is harmless.
                rig.look()
                if place != .home { continue }
                expect(!words(rig).contains("("),"\(title): the cursor meant for \(was) is on a key: \(words(rig))")
                rig.press(.enter)
                expect([.list,.note,.advanced].contains(rig.screens.place),"\(title): Return leads to \(rig.screens.place)")
            }
            if main(old) != main(new) {
                let rig = Rig(a)
                report(to:rig)
                rig.screens.press(.main)
                expect(rig.screens.place != .work,"\(title): Command-Return pressed \(main(new) ?? "nothing") instead of \(main(old) ?? "nothing")")
            }
        } }
        // The same for an option that a report takes out of an open list.
        let odd = Rig(Situation(name:"",report:{ $0.profile.context = 100_000 })).press(.down,.down,.down,.enter)
        expect(words(odd).contains("100 000"),"no custom size in the list: \(words(odd))")
        odd.c.receive(Desk.ready,at:Date(timeIntervalSinceReferenceDate:9))
        odd.screens.press(.enter)
        expect(odd.screens.place == .list && odd.c.draft == .balance,"Return chose \(odd.c.draft.context) instead of 100000")
    }

    /// Return on a row opens it and never sends anything. Row 6 and on are in Advanced.
    private static func rows() {
        for s in Situation.all where Rig(s).screens.place == .home {
            for i in 0..<Setting.home.count+Setting.more.count {
                let rig = Rig(s), more = i-Setting.home.count
                rig.hover(20,59+14*min(i,Setting.home.count-1))
                if more >= 0 { rig.press(.enter); rig.hover(20,19+14*more) }
                rig.press(.enter)
                expect([.list,.note,.advanced].contains(rig.screens.place),"\(s.name): Return on row \(i) leads to \(rig.screens.place)")
                rig.press(.enter,.right,.left).wait()
                expect(rig.desk.sent.isEmpty,"\(s.name): Return on row \(i) sent \(rig.desk.sent.map(\.action))")
            }
        }
        // Solid is what Return presses: it does the same as a click on that key.
        for s in Situation.all { for path in paths {
            let rig = Rig(s).press(path), solid = words(rig).split(separator:"(").dropFirst().last.map { $0.prefix { $0 != ")" } }
            guard let solid else { continue }
            let other = Rig(s).press(path)
            rig.press(.enter); other.click(String(solid))
            expect(words(rig) == words(other),"\(s.name), \(keys(path)): (\(solid)) is solid, but Return leads to \(words(rig))")
        } }
    }

    /// Esc closes every screen and keeps every edit. Only Reset drops them.
    private static func edits() {
        func now(_ rig: Rig) -> String { "\(rig.c.draft) \(rig.c.chosen) \(rig.c.version) \(rig.c.auto)" }
        for s in Situation.all { for path in paths {
            let rig = Rig(s).press(path)
            if rig.c.working { continue }
            let before = now(rig)
            rig.press(.back,.back,.back)
            expect(now(rig) == before && rig.desk.sent.isEmpty,"\(s.name), \(keys(path)): Esc lost edits")
            expect([.home,.failed,.checking].contains(rig.screens.place),"\(s.name), \(keys(path)): Esc leads to \(rig.screens.place)")
        } }
        for (i,row) in Setting.more.enumerated() {
            for mouse in [false,true] {
                let rig = Rig(.named("ready")).press(.up,.up,.enter)
                rig.press(Array(repeating:.down,count:i)+[.right])
                let edited = now(rig)
                expect(words(rig).hasSuffix("| Back"),"the keys of Advanced: \(words(rig))")
                if mouse { rig.click("Back") } else { rig.press(.back) }
                expect(rig.c.editing && now(rig) == edited && rig.screens.place == .home,"leaving Advanced lost the edit of \(row)")
                rig.click("Reset")
                expect(!rig.c.editing,"Reset kept the edit of \(row)")
            }
        }
        // A choice in Advanced that does not fit is explained on the home screen.
        let bad = Rig(.named("ready")).press(.up,.up,.enter,.down,.down,.left,.left,.back)
        expect(words(bad) == "Ready | Reserve must beat Response by 4K. | Reset","a bad reserve ends with: \(words(bad))")
    }

    // MARK: Settings

    /// Presets, limits and versions.
    private static func settings() {
        let modes: [(Preset,Int,Int,Int,Int)] = [(.speed,64,8,8,16),(.balance,128,16,16,24),(.quality,128,24,16,32)]
        let chats = Chats(available:true,levels:["a":"low","b":"none","c":"high","d":"xhigh"],busy:false)
        for level in ["off","low","high","xhigh"] {
            let rig = Rig(Situation(name:"",report:{ $0.profile.effort = level },bb:chats))
            for (preset,context,response,keep,reserve) in modes {
                rig.c.preset(preset)
                let p = rig.c.draft
                expect(p.effort == level && p.preset == preset && p.issue == nil,"\(preset) with \(level) is \(p)")
                expect([p.context,p.response,p.keep,p.reserve] == [context,response,keep,reserve].map { $0*1024 },"\(preset) has the limits \(p)")
            }
            rig.c.preset(.balance)
            let seen = words(rig.press(.up,.left,.enter,.down,.down,.enter).wait())
            expect(seen == "Chats | 4 Qwen chats in bb, 3 are not on \(levelName(level)). | (Copy) Back","chats with \(level): \(seen)")
        }

        let rig = Rig(.named("ready")), c = rig.c
        func report(_ change: (inout Snapshot) -> Void) {
            change(&rig.desk.report)
            c.receive(rig.desk.report.settled,at:Date(timeIntervalSinceReferenceDate:9))
            rig.look()
        }
        c.draft.keep = 12288
        expect(c.draft.preset == nil,"own limits still have a preset")
        c.reset()
        expect(!c.editing && c.draft == .balance,"Reset left \(c.draft)")
        report { $0.reloadPending = true }
        expect(c.retryReload,"no reload is offered")
        report { $0.reloadPending = false }

        // Uncensored is off until it is turned on, and turning it on is an edit
        // that restarts the engine.
        expect(c.version == "original" && !c.editing && !c.restarts && c.matter == nil,"a panel without edits asks: \(words(rig))")
        c.set(.version,to:"On")
        expect(c.editing && c.restarts && c.matter?.step == .swap && c.matter!.brief.contains("Fewer refusals"),"Uncensored: \(words(rig))")
        c.set(.engine,to:"oMLX")
        expect(c.matter?.step == .swap && c.matter!.brief.hasPrefix("Switch to oMLX?"),"another engine: \(words(rig))")
        c.reset()
        expect(c.version == "original" && !c.editing && c.matter == nil,"after Reset: \(words(rig))")

        // What the server actually runs is shown, even when the file disagrees.
        report { $0.runningVersion = "uncensored" }
        expect(c.state!.versionMismatch && c.restarts && c.matter?.step == .load && c.matter!.full!.contains("running Uncensored"),"a mismatch: \(words(rig))")
        // A running server whose folder belongs to neither version is named
        // Unknown, never the selected one.
        report { $0.runningVersion = nil }
        expect(c.state!.versionUnknown && !c.state!.versionMismatch && c.state!.weights == "Unknown","unknown weights are \(c.state!.weights)")
        expect(c.restarts && c.matter?.step == .load && c.matter!.full!.contains("does not know"),"unknown weights: \(words(rig))")
        // A restore point from before versions existed keeps the current one.
        report { ($0.runningVersion,$0.previousVersion) = ("original",nil) }
        expect(c.state!.weights == "Original" && c.matter == nil,"the same weights again: \(words(rig))")
        c.restore()
        expect(c.version == "original" && c.draft == rig.desk.report.previous,"Restore without a version chose \(c.version)")
        c.reset()
        report { $0.previousVersion = "uncensored" }
        c.restore()
        expect(c.version == "uncensored" && c.restarts,"Restore chose \(c.version)")
        c.reset()

        // Without the files Uncensored cannot be turned on and explains itself.
        // Restoring it says so too.
        report { $0.available = ["original"] }
        rig.press(.down,.enter)
        expect(words(rig) == "Uncensored | Uncensored is unavailable: its model files are missing. | (OK)","no files: \(words(rig))")
        rig.press(.enter)
        c.restore()
        rig.look()
        rig.press(.main)
        expect(words(rig) == "Error | The files of Uncensored are missing on this Mac. | (OK)" && rig.desk.sent.isEmpty,"restored without files: \(words(rig))")
        rig.press(.enter)
        c.reset()
        expect(c.version == "original" && c.lastError == nil,"an error stays after Reset")

        // A version file the bridge could not read leaves the panel usable and
        // offers the repair instead of an empty value.
        report { ($0.available,$0.version,$0.versionError) = (["original","uncensored"],nil,"Could not read the selected model version.") }
        expect(!c.blocked && !c.editing && c.pending && !c.restarts,"a damaged file blocks the panel or restarts the server")
        expect(c.matter?.step == .repair && c.matter!.full!.contains("Repair writes Original to the file"),"a damaged file: \(words(rig))")
        report { ($0.version,$0.versionError) = ("original",nil) }
        expect(!c.pending && c.matter == nil,"after the repair: \(words(rig))")
    }

    // MARK: Restarts

    /// The rule of `change` and `commit` in pilot.py.
    private static func stops(_ change: Change, _ state: Snapshot) -> Bool {
        let old = state.online ? state.engine : "off"
        let effective = state.version ?? state.runningVersion ?? "original"
        let target = change.action == "start" || old != "off" ? change.engine : "off"
        let versionChange = change.version != effective || old != "off" && state.runningVersion != change.version
        let restart = target != "off" && versionChange || old == target && target == "splash" && state.actual != change.profile.context
        return old != "off" && (restart || target != old)
    }
    private static func restarts() {
        let source = try! String(contentsOfFile:"Sources/pilot.py",encoding:.utf8).split(whereSeparator:\.isWhitespace).joined(separator:" ")
        for line in ["effective_old = old_version or state.get(\"runningVersion\") or \"original\"",
                     "version_change = version != effective_old or (old in ENGINES and state.get(\"runningVersion\") != version)",
                     "(old == target == \"splash\" and state.get(\"actual\") != limits(wanted)[\"max_context_window\"]))",
                     "if old != \"off\" and (restart or target != old): stopping = True"] {
            expect(source.contains(line),"pilot.py restarts by another rule now: \(line)")
        }
        var seen = Set<String>()
        for engine in ["splash","omlx","off"] { for file in ["original","uncensored",nil] { for running in ["original","uncensored",nil] { for actual in [65536,131072] {
            for chosen in ["Splash","oMLX"] { for version in ["Off","On"] { for preset in [Preset.speed,.balance,.quality] { for conflict in [false,true] {
                let state = Situation(name:"",report:{ s in
                    (s.engine,s.version,s.runningVersion,s.actual) = (engine,file,running,actual)
                    s.preferred = engine == "off" ? "splash" : engine
                    if engine == "off" { s.turnOff() }
                    if file == nil { s.versionError = "Unknown model version in version.json. Open qwe-qwe pilot and apply a version." }
                },edit:{ rig in
                    rig.c.set(.engine,to:chosen); rig.c.set(.version,to:version)
                    if preset != .balance { rig.c.preset(preset) }
                    rig.c.conflict = conflict && rig.c.editing
                })
                let rig = Rig(state), before = rig.c.state!, asked = rig.c.matter, words = words(rig)
                rig.press(.main).wait()
                guard let change = rig.desk.sent.first else {
                    expect(asked == nil && before.online,"nothing to press: \(words)")
                    continue
                }
                let stops = stops(change,before), step = asked?.step, text = asked?.brief.lowercased() ?? ""
                let warns = text.contains("restart") && !text.contains("no restart") || text.contains("switch to")
                seen.insert("\(step?.rawValue ?? "") \(stops)")
                expect(before.online ? stops == [.swap,.load,.restart].contains(step) && stops == warns : step == .start || step == nil,
                       "\(stops ? "a restart without a warning" : "a warning without a restart"): \(words)")
            } } } }
        } } } }
        // Every step was tried, so the table is not empty.
        expect(seen == ["Switch true","Load true","Restart true","Apply false","Sync false","Repair false","Start false"," false"],
               "steps seen: \(seen.sorted())")
    }

    // MARK: Numbers and motion

    private static func liveSpeed() {
        func report(_ generated: Int?, prompt: Int? = 9000, phase: String = "generating") -> Snapshot {
            var s = Desk.ready
            (s.phase,s.busy,s.prompt,s.generated) = (phase,phase != "ready",prompt,generated)
            return s
        }
        /// The number on the screen after each read, 2.5 s apart.
        func seen(_ reads: Snapshot...) -> [String] {
            let rig = Rig(.named("ready"))
            return reads.enumerated().map { i,s in
                rig.c.receive(s,at:Date(timeIntervalSinceReferenceDate:Double(i)*2.5))
                return rig.look().lines[1].text
            }
        }
        for (name,got,want) in [
            ("260 tokens in 2.5 s",seen(report(100),report(360)),["105.7","104.0"]),
            ("a new prompt",seen(report(100),report(360),report(900,prompt:50)),["105.7","104.0","105.7"]),
            ("a smaller count",seen(report(100),report(360),report(20),report(145)),["105.7","104.0","105.7","50.0"]),
            ("a count that stands",seen(report(100),report(360),report(360)),["105.7","104.0","105.7"]),
            ("an idle server",seen(report(100),report(360),report(nil,phase:"ready")),["105.7","104.0","105.7"]),
            ("a new answer after a pause",seen(report(100),report(nil,phase:"ready"),report(400)),["105.7","105.7","105.7"]),
            ("reading before the answer",seen(report(0,phase:"reading"),report(300)),["–","105.7"]),
            ("an engine without a count",seen(report(nil),report(nil)),["105.7","105.7"])] {
            expect(got == want,"\(name): \(got) instead of \(want)")
        }
    }

    /// Eleven blocks a scale: speed up to 120, memory up to the 48 GiB of the
    /// test Mac. Any reading lights at least one, no reading none.
    private static func scales() {
        func lit(_ lcd: Lcd, _ x: Int) -> [Bool] { (0..<11).map { lcd[x,44-$0*3] } }
        for (speed,blocks) in [(nil,0),(0,0),(0.1,1),(5,1),(16.3,1),(16.4,2),(60,6),(77.8,7),(105.7,10),(114.5,10),(114.6,11),(120,11),(183,11)] as [(Double?,Int)] {
            let seen = lit(Rig(Situation(name:"",report:{ $0.speed = speed })).look(),2)
            expect(seen == (0..<11).map { $0 < blocks },"\(speed ?? -1) tok/s lights \(seen.filter { $0 }.count) blocks, not \(blocks)")
        }
        for (memory,blocks) in [(nil,0),(0,0),(0.1,1),(1.2,1),(6.5,1),(6.6,2),(21.9,5),(24,6),(25.2,6),(44.1,10),(45.9,11),(48,11),(64,11)] as [(Double?,Int)] {
            let seen = lit(Rig(Situation(name:"",report:{ $0.memory = memory.map(Desk.gib) })).look(),Lcd.width-7)
            expect(seen == (0..<11).map { $0 < blocks },"\(memory ?? -1) GiB lights \(seen.filter { $0 }.count) blocks, not \(blocks)")
        }
    }

    /// No data is a dash and an empty scale, not a zero and not a default.
    private static func blanks() {
        for (name,speed,memory) in [("checking",false,false),("weights",false,true),("sleeping",false,true),("reading",false,true),
                                    ("oMLX, nothing measured",false,false),("offline",false,false),("ready",true,true)] {
            let rig = Rig(.named(name)), lcd = rig.look(), texts = lcd.lines.map(\.text)
            expect(!texts.contains { ["0","0.0","0%","0 tokens"].contains($0) },"\(name) shows a zero")
            // The lowest block of each scale.
            expect(lcd[2,44] == speed && lcd[Lcd.width-7,44] == memory,"\(name): a scale is wrong")
            if !["checking","offline"].contains(name) {
                expect((texts[1] == "–") != speed && (texts[3] == "–") != memory,"\(name) shows \(texts[1]) and \(texts[3])")
            }
        }
        let checking = Rig(.named("checking")).look().lines.map(\.text)
        expect(checking.filter { $0 == "–" }.count == Setting.home.count,"checking shows values: \(checking)")
        expect(!words(Rig(.named("oMLX, generating"))).contains("tokens"),"a count that oMLX does not give")
        let stop = Rig(.named("oMLX, nothing measured")).press(.up,.right,.enter)
        expect(words(stop) == "Stop | Stop the server? Frees the memory. Chats are kept. | Stop (Back)","Stop without a reading: \(words(stop))")
        let half = Situation(name:"",report:{ ($0.phase,$0.busy) = ("reading",true) })
        expect(words(Rig(half)) == "Reading | – tok/s 25.2 GiB – | Menu","reading without counters: \(words(Rig(half)))")
    }

    private static func stillness() {
        let working = Situation(name:"work",edit:{ $0.desk.stuck = true; $0.press(.right,.main) })
        // Reduce Motion: no picture changes on its own, in any state.
        for s in Situation.all+[working] {
            let rig = Rig(s), first = rig.look().dots
            expect(!stride(from:0.0,to:10,by:0.06).contains { rig.screens.tick($0) != nil } && rig.look().dots == first,"\(s.name) moves with Reduce Motion")
            if rig.c.memoryLow {
                expect(words(rig).contains("Memory is low") && rig.look()[Lcd.width-7,17],"\(s.name): low memory is not seen with Reduce Motion")
            }
        }
        /// Ticks when the last tick asked for the next one: how often that was
        /// and how many times the picture changed.
        func play(_ rig: Rig, from start: TimeInterval) -> (ticks: Int, changes: Int) {
            var now = start, last = rig.look().dots, ticks = 0, changes = 0
            while let next = rig.screens.tick(now), next < start+10 {
                expect(next > now,"the next tick is not later")
                (now,ticks) = (next,ticks+1)
                let dots = rig.look().dots
                if dots != last { (last,changes) = (dots,changes+1) }
            }
            return (ticks,changes)
        }
        // With motion the scales arrive, the eye winks and nothing else happens.
        let ready = Rig(.named("ready"),calm:false), first = play(ready,from:1000), later = play(ready,from:2000)
        expect(first.changes > 5 && ready.look().dots == Rig(.named("ready")).look().dots,"the scales do not arrive")
        expect(later.ticks <= 6 && later.changes >= 3,"an idle panel ticks \(later.ticks) times in 10 s and changes \(later.changes) times")
        for name in ["offline","stopped","checking","unreadable","drift","sleeping"] {
            let rig = Rig(.named(name),calm:false)
            _ = play(rig,from:1000)
            expect(rig.screens.tick(2000) == nil,"\(name) is never still")
        }
        for path in paths {
            let rig = Rig(.named("ready"),calm:false).press(path)
            if rig.screens.place != .home { expect(rig.screens.tick(1000) == nil,"\(rig.screens.place) is never still") }
        }
        let low = Rig(.named("low"),calm:false)
        _ = play(low,from:1000)
        let blinks = play(low,from:2000).changes
        expect(blinks > 15 && blinks < 30,"low memory blinks \(blinks) times in 10 s")
        let work = play(Rig(working,calm:false),from:1000)
        expect(work.ticks > 80 && work.changes > 60,"the snake makes \(work.changes) steps in 10 s")
    }

    // MARK: At random

    /// Long walks of keys, clicks, wheel steps and reports. Only a key on the
    /// bottom line may start a change.
    private static func wandering() {
        var seed: UInt64 = 7
        func random(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 33)%n
        }
        let buttons: [Screens.Button] = [.up,.down,.left,.right,.back,.enter,.enter,.main]
        for s in Situation.all { for _ in 0..<3 {
            let rig = Rig(s,calm:random(2) == 0)
            var steps = [String](), published = 0
            let watch = rig.c.objectWillChange.sink { published += 1 }
            defer { watch.cancel() }
            for t in 1...50 {
                let zones = rig.targets, idle = !rig.c.working, solid = words(rig).contains("(")
                var starts = false, step: String
                switch random(12) {
                case 0...5:
                    let b = buttons[random(buttons.count)], held = random(5) == 0
                    rig.screens.press(b,held:held)
                    (step,starts) = ("\(b)\(held ? " held" : "")",!held && (b == .main || b == .enter && solid))
                case 6...8 where !zones.isEmpty:
                    let z = zones[random(zones.count)], n = 1+random(3)
                    rig.screens.click(z.x+random(z.width),z.y+random(z.height),count:n)
                    step = "click \(n) in \(z.act!)"
                    starts = zones.contains { if case .key = $0.act { return true } else { return false } }
                case 9: rig.screens.hover(random(Lcd.width),random(Lcd.height)); step = "hover"
                case 10: rig.screens.wheel(Double(random(80)-40),at:Double(t)); step = "wheel"
                case 11 where idle:
                    let other = Situation.all[random(Situation.all.count)]
                    if other.silent { step = "nothing"; break }
                    var report = Desk.ready
                    other.report(&report)
                    rig.desk.report = report
                    rig.c.receive(report.settled,at:Date(timeIntervalSinceReferenceDate:Double(t)))
                    step = "report “\(other.name)”"
                default: _ = rig.screens.tick(Double(t)); step = "tick"
                }
                steps.append(step)
                expect(!idle || !rig.c.working || starts,"\(s.name): a change starts after \(steps.suffix(6))")
                if rig.c.working && random(2) == 0 { rig.wait() }
                layout(rig.look(),rig.screens.place,"\(s.name) \(steps.suffix(6))")
                // A picture that changes the controller would ask for the next one.
                let before = published
                _ = rig.screens.draw()
                expect(published == before,"\(s.name): drawing changes the controller after \(steps.suffix(6))")
            }
            rig.wait()
        } }
    }
}
