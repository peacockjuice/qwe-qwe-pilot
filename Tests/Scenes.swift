import Foundation

/// Stands in for the helper, bb, Finder and the saved settings. It keeps what
/// was asked and answers the way pilot.py does.
@MainActor final class Desk {
    var report = Desk.ready
    var bb = Chats(available:true,levels:["a":"high","b":"low"],busy:false)
    var automatic = true
    /// The text of the error, if the next change or the next read fails.
    var refusal, unreadable: String?
    var warning = ""
    /// The helper never answers.
    var stuck = false
    private(set) var sent = [Change](), opened = [URL](), copied = [String](), said = [String](), warned = [String](), reads = 0, looks = 0

    static let ready = Snapshot(engine:"splash",preferred:"splash",profile:.balance,previous:Profile.balance.applying(.speed),
        previousEngine:"splash",phase:"ready",busy:false,drift:false,actual:131072,speed:105.7,memory:gib(25.2),pressure:"normal",
        version:"original",runningVersion:"original",previousVersion:"original",available:["original","uncensored"])
    static func gib(_ n: Double) -> Double { n*1_073_741_824 }

    var bridge: Bridge {
        var b = Bridge()
        b.snapshot = { [self] in try read() }
        b.chats = { [self] in look() }
        b.change = { [self] in try await take($0) }
        b.open = { [self] in opened.append($0) }
        b.copy = { [self] in copied.append($0) }
        b.announce = { [self] in said.append($0) }
        b.warn = { [self] title,_ in warned.append(title) }
        b.capacity = 48
        b.sizing = { [self] in MainActor.assumeIsolated { automatic } }
        b.saveSizing = { [self] on in MainActor.assumeIsolated { automatic = on } }
        return b
    }
    private func read() throws -> Snapshot {
        reads += 1
        if let unreadable { throw PilotError(unreadable) }
        return report.settled
    }
    private func look() -> Chats { looks += 1; return bb }
    private func take(_ change: Change) async throws -> ResultNote {
        sent.append(change)
        if stuck { try await Task.sleep(nanoseconds:3_600_000_000_000) }
        if let refusal { throw PilotError(refusal) }
        switch change.action {
        case "stop": report.turnOff()
        case "reload": report.reloadPending = false
        case "copyReasoning":
            bb = Chats(available:true,levels:bb.levels.mapValues { _ in report.profile.effort == "off" ? "none" : report.profile.effort },busy:false)
        case "restart": break
        default:
            let online = report.online || change.action == "start"
            report.profile = change.profile
            (report.preferred,report.version,report.versionError) = (change.engine,change.version,nil)
            (report.drift,report.reloadPending) = (false,false)
            if online {
                (report.engine,report.phase,report.runningVersion,report.actual) = (change.engine,"ready",change.version,change.profile.context)
            }
        }
        return ResultNote(warning:warning)
    }
}

extension Snapshot {
    /// pilot.py also reports a drift when the server runs another version or another context.
    var settled: Snapshot {
        var s = self
        if online && (runningVersion != version || actual != profile.context) { s.drift = true }
        return s
    }
    mutating func turnOff(_ engine: String = "off") {
        (self.engine,phase,busy) = (engine,engine == "off" ? "stopped" : engine,false)
        (actual,speed,memory,pressure,runningVersion) = (nil,nil,nil,nil,nil)
        (prompt,processed,generated) = (nil,nil,nil)
    }
}

/// The panel in one state, driven only by reports, keys and clicks.
@MainActor struct Rig {
    let desk: Desk, c: Controller, screens: Screens

    init(_ state: Situation, calm: Bool = true) {
        let desk = Desk()
        self.init(state,desk,Screens(Controller(bridge:desk.bridge)),calm:calm)
    }
    init(_ state: Situation, _ desk: Desk, _ screens: Screens, calm: Bool) {
        (self.desk,self.screens,c) = (desk,screens,screens.c)
        state.report(&desk.report)
        desk.bb = state.bb
        screens.calm = calm
        if !state.silent { c.receive(desk.report.settled,at:Date(timeIntervalSinceReferenceDate:0)); c.bb = desk.bb }
        look()
        state.edit(self)
        look()
    }
    /// The next picture, as the window makes it after every key and report.
    @discardableResult func look() -> Lcd {
        screens.settle()
        return screens.draw()
    }
    @discardableResult func press(_ buttons: Screens.Button...) -> Rig { press(buttons) }
    @discardableResult func press(_ buttons: [Screens.Button], held: Bool = false) -> Rig {
        for b in buttons { screens.press(b,held:held); look() }
        return self
    }
    func hover(_ x: Int, _ y: Int) { screens.hover(x,y); look() }
    func click(_ zone: Screens.Zone, count: Int = 1) {
        screens.click(zone.x+zone.width/2,zone.y+zone.height/2,count:count)
        look()
    }
    func click(_ key: String) { if let zone = targets.first(where:{ $0.role == .key && $0.name == key }) { click(zone) } }
    /// What the mouse can press.
    var targets: [Screens.Zone] { screens.zones.filter { $0.act != nil && $0.height > 0 } }
    /// Lets the change and the reads after it finish.
    @discardableResult func wait() -> Rig {
        func turn() { RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.002)) }
        // Retry and Chats start a read that is not a change.
        if [.failed,.chats].contains(screens.place) { turn() }
        while c.working || c.retrying { turn() }
        look()
        return self
    }
}

/// What the helper reports and what the owner has edited.
@MainActor struct Situation {
    let name: String
    var report: (inout Snapshot) -> Void = { _ in }
    var bb = Chats(available:true,levels:["a":"high","b":"low"],busy:false)
    /// No report has come yet.
    var silent = false
    var edit: (Rig) -> Void = { _ in }

    /// What the helper reports in a situation.
    static func report(_ name: String) -> Snapshot {
        var s = Desk.ready
        named(name).report(&s)
        return s.settled
    }
    static func named(_ name: String) -> Situation { all.first { $0.name == name }! }
    private static let damage = "Could not read the selected model version. Open qwe-qwe pilot and apply a version."
    private static func omlx(_ s: inout Snapshot) { (s.engine,s.preferred,s.speed,s.memory) = ("omlx","omlx",77.8,Desk.gib(21.9)) }
    private static func generating(_ s: inout Snapshot) { (s.phase,s.busy,s.prompt,s.processed,s.generated) = ("generating",true,9000,9000,1240) }
    private static func reading(_ s: inout Snapshot) { (s.phase,s.busy,s.prompt,s.processed,s.generated) = ("reading",true,96_000,52_800,0) }
    private static func low(_ s: inout Snapshot) { (s.memory,s.pressure) = (Desk.gib(44.1),"warning") }
    private static func mismatch(_ s: inout Snapshot) { s.runningVersion = "uncensored" }
    private static func damaged(_ s: inout Snapshot) { (s.version,s.versionError) = (nil,damage) }
    private static func off(_ s: inout Snapshot) { s.turnOff() }
    private static func speedProfile(_ s: Rig) { s.c.preset(.speed) }
    private static func otherEngine(_ s: Rig) { s.c.set(.engine,to:"oMLX") }
    private static func badReserve(_ s: Rig) { s.c.set(.reserve,to:"16K") }
    /// The Pi default goes to High in the panel and, before that is applied,
    /// also outside it. The other edits stay.
    private static func changedOutside(_ s: Rig) {
        s.c.set(.reasoning,to:"High")
        s.desk.report.profile.effort = "high"
        s.c.receive(s.desk.report.settled,at:Date(timeIntervalSinceReferenceDate:2.5))
    }
    private static func lowEffort(_ s: inout Snapshot) { s.profile.effort = "low" }
    private static let busyChats = Chats(available:true,levels:["a":"high","b":"low"],busy:true)

    static let all: [Situation] = [
        Situation(name:"checking",silent:true),
        Situation(name:"unreadable",silent:true,edit:{ $0.c.issue = "Could not access the local server or its files. Check the engine logs." }),
        Situation(name:"unreadable later",edit:{ $0.c.issue = "The local server did not respond. Refresh after startup." }),
        Situation(name:"ready"),
        Situation(name:"uncensored",report:{ ($0.version,$0.runningVersion) = ("uncensored","uncensored") }),
        Situation(name:"reading",report:reading),
        Situation(name:"generating",report:generating),
        Situation(name:"weights",report:{ ($0.phase,$0.busy,$0.memory) = ("loading",true,Desk.gib(9.6)) }),
        Situation(name:"sleeping",report:{ ($0.phase,$0.memory) = ("sleeping",Desk.gib(1.2)) }),
        Situation(name:"stopped",report:{ $0.turnOff("standby") }),
        Situation(name:"offline",report:off),
        Situation(name:"fault",report:{ $0.phase = "error" }),
        Situation(name:"fault and busy",report:{ ($0.phase,$0.busy) = ("error",true) }),
        Situation(name:"fault and another version",report:{ $0.phase = "error"; mismatch(&$0) }),
        Situation(name:"low",report:low),
        Situation(name:"low, reading",report:{ reading(&$0); low(&$0) }),
        Situation(name:"low, generating",report:{ generating(&$0); low(&$0) }),
        Situation(name:"low, edited",report:low,edit:otherEngine),
        Situation(name:"low, limits differ",report:{ low(&$0); $0.drift = true }),
        Situation(name:"drift",report:{ $0.drift = true }),
        Situation(name:"drift, restart",report:{ $0.actual = 65536 }),
        Situation(name:"drift, offline",report:{ off(&$0); $0.drift = true }),
        Situation(name:"drift, oMLX",report:{ omlx(&$0); $0.actual = 65536 }),
        Situation(name:"mismatch",report:mismatch),
        Situation(name:"mismatch, take the running one",report:mismatch,edit:{ $0.c.set(.version,to:"On") }),
        Situation(name:"mismatch, edited",report:mismatch,edit:speedProfile),
        Situation(name:"unknown",report:{ $0.runningVersion = nil }),
        Situation(name:"unknown, edited",report:{ $0.runningVersion = nil },edit:{ $0.c.set(.version,to:"On") }),
        Situation(name:"damaged",report:damaged),
        Situation(name:"damaged, offline",report:{ off(&$0); damaged(&$0) }),
        Situation(name:"damaged, another context",report:{ damaged(&$0); $0.actual = 65536 }),
        Situation(name:"damaged, unknown weights",report:{ damaged(&$0); $0.runningVersion = nil }),
        Situation(name:"damaged, edited",report:damaged,edit:{ $0.c.set(.version,to:"On") }),
        Situation(name:"damaged, response",report:damaged,edit:{ $0.c.set(.response,to:"8K") }),
        Situation(name:"reload",report:{ $0.reloadPending = true }),
        Situation(name:"reload, offline",report:{ off(&$0); $0.reloadPending = true }),
        Situation(name:"reload, no bb",report:{ $0.reloadPending = true },bb:Chats(available:false,levels:[:],busy:false)),
        Situation(name:"busy in bb",bb:busyChats),
        Situation(name:"no bb",bb:Chats(available:false,levels:[:],busy:false)),
        Situation(name:"no chats",bb:Chats(available:true,levels:[:],busy:false)),
        Situation(name:"one chat",bb:Chats(available:true,levels:["a":"none"],busy:false)),
        Situation(name:"equal chats",bb:Chats(available:true,levels:["a":"high","b":"high"],busy:false)),
        Situation(name:"no files",report:{ $0.available = ["original"] },edit:{ $0.press(.down) }),
        Situation(name:"no files, running",report:{ ($0.version,$0.runningVersion,$0.available) = ("uncensored","uncensored",["original"]) }),
        Situation(name:"no previous",report:{ ($0.previous,$0.previousEngine,$0.previousVersion) = (nil,nil,nil) }),
        Situation(name:"oMLX",report:omlx),
        Situation(name:"oMLX, nothing measured",report:{ omlx(&$0); ($0.speed,$0.memory,$0.pressure) = (nil,nil,nil) }),
        Situation(name:"oMLX, generating",report:{ omlx(&$0); ($0.phase,$0.busy) = ("generating",true) }),
        Situation(name:"oMLX, new limits",report:omlx,edit:speedProfile),
        Situation(name:"odd limits",report:{ ($0.profile.keep,$0.profile.effort) = (20_000,"medium") }),
        Situation(name:"largest limits",report:{
            $0.profile.context = 1_048_576; $0.profile.response = 131_072
            $0.profile = $0.profile.automatic; $0.actual = 1_048_576
        }),
        Situation(name:"edit",edit:otherEngine),
        Situation(name:"edit, version",edit:{ $0.c.set(.version,to:"On") }),
        Situation(name:"edit, version back",report:{ ($0.version,$0.runningVersion) = ("uncensored","uncensored") },edit:{ $0.c.set(.version,to:"Off") }),
        Situation(name:"edit, limits",edit:speedProfile),
        Situation(name:"edit, quality",edit:{ $0.c.preset(.quality) }),
        Situation(name:"edit, reasoning",edit:{ $0.c.set(.reasoning,to:"XHigh") }),
        Situation(name:"edit, history",edit:{ $0.c.set(.history,to:"8K") }),
        Situation(name:"edit, bad reserve",edit:badReserve),
        Situation(name:"edit, bad context",edit:{ $0.c.set(.sizing,to:"Manual"); $0.c.set(.context,to:"32K") }),
        Situation(name:"edit, offline",report:off,edit:speedProfile),
        Situation(name:"edit, stopped",report:{ $0.turnOff("standby") },edit:otherEngine),
        Situation(name:"edit, generating",report:generating,edit:speedProfile),
        Situation(name:"edit, busy in bb",bb:busyChats,edit:otherEngine),
        Situation(name:"conflict",report:lowEffort,edit:{ otherEngine($0); changedOutside($0) }),
        Situation(name:"conflict, no restart",report:lowEffort,edit:{ $0.c.set(.response,to:"8K"); changedOutside($0) }),
        Situation(name:"conflict, offline",report:{ off(&$0); lowEffort(&$0) },edit:{ otherEngine($0); changedOutside($0) }),
        Situation(name:"conflict, bad reserve",report:lowEffort,edit:{ badReserve($0); changedOutside($0) }),
        Situation(name:"conflict, generating",report:{ generating(&$0); lowEffort(&$0) },edit:{ otherEngine($0); changedOutside($0) }),
    ]
}

/// The 42 reference screens as text, 154 rows of 110 characters. Each is a
/// state of the helper and the keys that lead to the screen.
@MainActor enum Shots {
    private static let menu: [Screens.Button] = [.up,.left,.enter], chats = menu+[.down,.down,.enter]
    private static let all: [(name: String, state: String, play: (Rig) -> Void)] = [
        ("ready","ready",{ _ in }), ("uncensored","uncensored",{ _ in }), ("reading","reading",{ _ in }),
        ("generating","generating",{ _ in }), ("low","low",{ _ in }), ("offline","offline",{ _ in }), ("edit","edit",{ _ in }),
        ("list-profile","ready",{ $0.press(.down,.down,.enter) }),
        ("list-context","ready",{ $0.press(.down,.down,.down,.enter) }),
        ("advanced","ready",{ $0.press(.down,.down,.down,.down,.down,.enter) }),
        ("menu","ready",{ $0.press(menu) }),
        ("ask-stop","ready",{ $0.press(.up,.right,.enter) }),
        ("loading","edit",{ $0.desk.stuck = true; $0.press(.main) }),
        ("done","edit",{ $0.press(.main).wait() }),
        ("failed","edit",{ $0.desk.refusal = "oMLX did not start. Splash and your old limits are back."; $0.press(.main).wait() }),
        ("ask-restart","ready",{ $0.press(menu+[.enter]) }),
        ("chats","ready",{ $0.press(chats) }),
        ("ask-copy","ready",{ $0.press(chats+[.enter]) }),
        ("checking","checking",{ _ in }), ("sleeping","sleeping",{ _ in }), ("weights","weights",{ _ in }),
        ("stopped","stopped",{ _ in }), ("nofiles","no files",{ _ in }), ("bbbusy","busy in bb",{ _ in }),
        ("held","edit, generating",{ _ in }), ("conflict","conflict",{ _ in }), ("drift","drift",{ _ in }),
        ("mismatch","mismatch",{ _ in }), ("unknown","unknown",{ _ in }), ("damaged","damaged",{ _ in }),
        ("reload","reload",{ _ in }), ("fault","fault",{ _ in }), ("unreadable","unreadable",{ _ in }),
        ("details","damaged",{ $0.screens.click(55,30) }),
        ("menu-stop","drift",{ $0.press(menu) }),
        ("issue","edit, bad reserve",{ _ in }),
        ("drift-restart","drift, restart",{ _ in }),
        ("offline-edit","edit, offline",{ _ in }), ("offline-drift","drift, offline",{ _ in }),
        ("stopping","ready",{ $0.desk.stuck = true; $0.press(.up,.right,.enter,.left,.enter) }),
        ("no-bb","no bb",{ $0.press(chats) }),
        ("key-focus","edit",{ $0.press(.up) }),
    ]
    static func write(to folder: String) {
        try! FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
        for shot in all {
            let scene = Rig(.named(shot.state))
            shot.play(scene)
            let dots = scene.look().dots
            let rows = (0..<Lcd.height).map { y in String(dots[y*Lcd.width..<(y+1)*Lcd.width].map { $0 ? "#" : "." })+"\n" }
            try! rows.joined().write(toFile:folder+"/"+shot.name+".txt",atomically:false,encoding:.utf8)
        }
        print("Wrote \(all.count) screens to \(folder)")
    }
}
