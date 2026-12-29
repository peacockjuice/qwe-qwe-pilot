import Foundation

/// A line of settings: on the home screen or in Advanced.
enum Setting {
    case engine, version, profile, context, response, advanced, sizing, history, reserve, reasoning
    static let home: [Setting] = [.engine,.version,.profile,.context,.response,.advanced]
    static let more: [Setting] = [.sizing,.history,.reserve,.reasoning]
    var title: String { self == .version ? "Uncensored" : "\(self)".capitalized }
}

private func size(_ n: Int) -> String { n%1024 == 0 ? tokens(n) : grouped(n) }

extension Controller {
    private static let engines = ["splash","omlx"], versions = ["original","uncensored"], levels = ["off","low","high","xhigh"]

    private func numbers(_ s: Setting) -> [Int] {
        let (known,now): ([Int],Int)
        switch s {
        case .context: (known,now) = ([32,48,64,80,96,128,160,192,256,384,512,1024],draft.context)
        case .response: (known,now) = ([2,4,8,12,16,24,32,48,64,96,128],draft.response)
        case .history: (known,now) = ([2,4,8,12,16,20,24,32,48,64,96,128],draft.keep)
        case .reserve: (known,now) = ([8,12,16,20,24,28,32,40,48,64,80,96,128,160],draft.reserve)
        default: return []
        }
        return Set(known.map { $0*1024 }+[now]).sorted()
    }
    func value(_ s: Setting) -> String {
        switch s {
        case .engine: return engineName(chosen)
        case .version: return missing(s) ? "No files" : version == "uncensored" ? "On" : "Off"
        case .profile: return draft.preset?.rawValue ?? "Custom"
        case .context: return size(draft.context)
        case .response: return size(draft.response)
        case .advanced, .sizing: return auto ? "Auto" : "Manual"
        case .history: return size(draft.keep)
        case .reserve: return size(draft.reserve)
        case .reasoning: return levelName(draft.effort)
        }
    }
    func options(_ s: Setting) -> [String] {
        switch s {
        case .engine: return Self.engines.map(engineName)
        case .version: return ["Off","On"]
        case .profile: return Preset.allCases.map(\.rawValue)
        case .sizing: return ["Auto","Manual"]
        case .reasoning: return Self.levels.map(levelName)
        default: return numbers(s).map(size)
        }
    }
    func set(_ s: Setting, to option: String) {
        guard let i = options(s).firstIndex(of:option) else { return }
        clearFeedback()
        switch s {
        case .engine: chosen = Self.engines[i]
        case .version: version = Self.versions[i]
        case .profile: preset(Preset.allCases[i])
        case .context: draft.context = numbers(s)[i]
        case .response: draft.response = numbers(s)[i]
        case .sizing: auto = i == 0
        // A size of one's own ends the automatic ones.
        case .history: draft.keep = numbers(s)[i]; auto = false
        case .reserve: draft.reserve = numbers(s)[i]; auto = false
        case .reasoning: draft.effort = Self.levels[i]
        case .advanced: break
        }
        if auto { draft = draft.automatic }
    }
    func edited(_ s: Setting) -> Bool {
        guard let state else { return false }
        let saved = state.profile
        switch s {
        case .engine: return chosen != state.preferred
        case .version: return version != savedVersion
        case .profile: return draft.preset != saved.preset
        case .context: return draft.context != saved.context
        case .response: return draft.response != saved.response
        case .sizing: return auto != savedAuto
        case .history: return draft.keep != saved.keep
        case .reserve: return draft.reserve != saved.reserve
        case .reasoning: return draft.effort != saved.effort
        case .advanced:
            return edited(.sizing) || edited(.reasoning) || !auto && (edited(.history) || edited(.reserve))
        }
    }
    /// Nothing to turn on. Turning Uncensored off never needs its files.
    func missing(_ s: Setting) -> Bool { s == .version && version == "original" && state?.canSwitchVersion == false }
}

/// The panel without its window: which screen is open, where the cursor is and
/// what every key, click and wheel step does. Time and Reduce Motion come from
/// outside. The picture is a function of this and the controller.
@MainActor
final class Screens {
    enum Place { case checking, failed, home, advanced, list, menu, chats, ask, note, work }
    enum Side { case left, right }
    enum Button { case up, down, left, right, enter, main, back }
    enum Act: Equatable {
        case row(Setting), step(Setting,Int), pick(String), select(Item), scroll(Int), details
        /// A key acts only under the name it was painted with.
        case key(Side,String)
    }
    struct Zone {
        let x, y, width, height: Int
        let act: Act
        func holds(_ px: Int, _ py: Int) -> Bool { px >= x && px < x+width && py >= y && py < y+height }
    }
    enum Item: String { case restart = "Restart", stop = "Stop", restore = "Restore", chats = "Chats", logs = "Logs" }

    private enum Consent { case stop, restart, copy([String:String]) }
    private struct Note { let title: String; let icon: Lcd.Icon?; let text: String }
    /// `done` is the text after success. Without it the home screen opens.
    private struct Job { let title, text, time: String; let done: String? }
    private enum Page { case home, advanced, list(Setting,String), menu(Item), chats, ask(Consent), note(Note), work(Job) }
    private struct Key { let name: String; let press: () -> Void }
    private struct Keys { var left: Key?; var right: Key?; var main: Side?; var hint: String? }

    let c: Controller
    var calm = false
    private(set) var zones = [Zone]()
    private let capacity: Double
    private var page = Page.home
    private var row = 0
    /// The key the cursor was put on, by its name.
    private var foot: (side: Side, name: String)?
    /// What Return and Command-Return do on the last picture.
    private var painted: (enter: Act?, main: Act?)
    private var clicked: (place: Place, act: Act)?
    private var snake = Snake()
    private var clock: TimeInterval?
    private var shown = (speed:0.0,memory:0.0)
    private var blink = false, wink = false
    private var rolled = (sum:0.0,at:-TimeInterval.infinity)

    /// `capacity` is the memory of this Mac in GiB, the top of the right scale.
    init(_ c: Controller, capacity: Double = Double(ProcessInfo.processInfo.physicalMemory)/1_073_741_824) {
        self.c = c
        self.capacity = capacity
    }

    var place: Place {
        switch page {
        case .home: return c.issue != nil ? .failed : c.state == nil ? .checking : .home
        case .advanced: return .advanced
        case .list: return .list
        case .menu: return .menu
        case .chats: return .chats
        case .ask: return .ask
        case .note: return .note
        case .work: return .work
        }
    }
    /// The message on the screen in full, for Copy Message.
    var message: String? {
        var text: String?
        switch page {
        case .home: text = c.issue ?? c.matter.map { $0.full ?? $0.brief }
        case .chats: text = chats
        case .ask(let consent): text = question(consent)
        case .note(let note): text = note.text
        default: break
        }
        return text?.replacingOccurrences(of:"\n",with:" ")
    }

    // MARK: Moving around

    private func go(_ page: Page) { self.page = page; foot = nil }
    private func home() { go(.home); row = 0 }
    private func tell(_ title: String, _ icon: Lcd.Icon?, _ text: String) { go(.note(Note(title:title,icon:icon,text:text))) }
    /// Back to the row a list was opened from.
    private func show(_ s: Setting) {
        if let i = Setting.home.firstIndex(of:s) { go(.home); row = i }
        else if let i = Setting.more.firstIndex(of:s) { go(.advanced); row = i }
    }
    private func open(_ s: Setting) {
        if c.missing(s) { tell("Uncensored",.warning,"Uncensored is unavailable: its model files are missing.") }
        else if s == .advanced { go(.advanced); row = 0 }
        else { go(.list(s,c.value(s))) }
    }
    /// Where an option stands. If a report took it away, the current value.
    private func index(_ option: String, _ s: Setting) -> Int {
        let options = c.options(s)
        return options.firstIndex(of:option) ?? options.firstIndex(of:c.value(s)) ?? 0
    }
    private func step(_ s: Setting, _ n: Int) {
        if c.missing(s) { return }
        if s == .advanced { if n > 0 { open(s) }; return }
        let options = c.options(s), now = options.firstIndex(of:c.value(s))
        let next = now.map { options.count == 2 ? 1-$0 : max(0,min(options.count-1,$0+n)) } ?? 0
        if next != now { c.set(s,to:options[next]) }
    }
    /// Closes the screen. Edits stay: only Reset drops them.
    private func back() {
        switch page {
        case .home, .work: break
        case .list(let s,_): show(s)
        case .advanced: show(.advanced)
        default: home()
        }
    }
    private func move(_ n: Int) {
        func turn(_ i: Int, _ count: Int) -> Int { (i+n+count)%count }
        switch page {
        case .home:
            guard place == .home else { return }
            // The keys are one more stop after the last row.
            let rows = Setting.home.count, next = turn(aimed == nil ? row : rows,rows+1)
            if next == rows { rest(on:keys.main ?? (keys.left == nil ? .right : .left)) } else { row = next; foot = nil }
        case .advanced: row = turn(row,Setting.more.count)
        case .list(let s,let option):
            let options = c.options(s)
            page = .list(s,options[turn(index(option,s),options.count)])
        case .menu: page = .menu(items[turn(items.firstIndex(of:item)!,items.count)])
        default: break
        }
    }

    // MARK: Changes

    /// Everything that reaches the server or bb starts here. If the controller
    /// refuses, the home screen shows what is in the way.
    private func launch(_ action: String, _ title: String, text: String? = nil, done: String?, levels: [String:String]? = nil) {
        let moves = action == "apply" && c.state?.online == true && c.chosen != c.state?.engine
        let job = Job(title:title,text:text ?? "\(engineName(c.chosen)), \(versionName(c.version))",
                      time:moves ? "About 15 s" : "Please wait",done:done)
        c.run(action,expectedLevels:levels)
        if c.working { snake = Snake(); go(.work(job)); return }
        if let error = c.lastError { tell("Error",.warning,error) } else { home() }
        c.clearFeedback()
    }
    private func take(_ step: Matter.Step) {
        let running = "\(engineName(c.chosen)) is running.", name = step.rawValue
        switch step {
        case .stop: go(.ask(.stop))
        case .start: launch("start","Starting",done:running)
        case .reload: launch("reload","Reloading",text:"Updating bb chats",done:"bb takes the limits\non the next turn.")
        case .apply: launch("apply","Applying",done:"Saved. The server kept running.")
        case .swap: launch("apply","Switching",done:c.chosen == c.state?.engine ? "\(versionName(c.version)) is loaded." : running)
        case .restart: launch("apply","Restarting",done:c.editing ? "New limits are live." : running)
        case .load, .sync, .repair: launch("apply",name+"ing",done:running)
        }
    }
    private func agree(_ consent: Consent) {
        switch consent {
        case .stop: launch("stop","Stopping",text:standby ? "Quitting the engine" : "Freeing the memory",done:nil)
        case .restart: launch("restart","Restarting",done:"\(engineName(c.chosen)) is running.")
        case .copy(let levels):
            guard c.canCopy else { home(); return }
            launch("copyReasoning","Copying",text:"Updating bb chats",done:"bb chats updated.",levels:levels)
        }
    }
    /// Command-S: keeps the edits and leaves the server off.
    func save() {
        if c.canSave { launch("apply","Saving",done:"Saved. The server stays off.") }
    }
    /// Shows how a change ended. It belongs right before a new picture, because
    /// a key pressed earlier was meant for the old one. `draw` does not call it:
    /// this changes the controller.
    func settle() {
        guard case .work(let job) = page, !c.working else { return }
        if let error = c.lastError { tell("Error",.warning,error) }
        else if let warning = c.warning { tell("Check",.warning,warning) }
        else if let done = job.done { tell("Done",nil,done) }
        else { home() }
        c.clearFeedback()
    }

    // MARK: Menu, questions and chats

    /// The server is off, but the menu app of oMLX or the Splash service is not.
    private var standby: Bool { c.state?.engine == "standby" }
    private var items: [Item] {
        let online = c.state?.online == true, step = c.matter?.step
        var out = [Item]()
        if !c.blocked && online && (step == nil || step == .stop) { out.append(.restart) }
        // Stop is the right key unless something else took its place.
        if !c.blocked && (standby || online && step != nil && step != .stop) { out.append(.stop) }
        if c.canRestore { out.append(.restore) }
        return out+[.chats,.logs]
    }
    /// The open item, or the first one if the server took it away.
    private var item: Item {
        if case .menu(let item) = page, items.contains(item) { return item }
        return items[0]
    }
    private func describe(_ item: Item) -> (icon: Lcd.Icon, text: String) {
        switch item {
        case .restart: return (.restart,"Same settings")
        case .stop: return (.stop,standby ? "Quit the engine" : "Free the memory")
        case .restore: return (.restore,"Previous settings")
        case .chats:
            guard let bb = c.bb else { return (.chats,"Checking bb") }
            return (.chats,!bb.available ? "bb unavailable" : bb.busy ? "bb is busy" : "\(bb.levels.count) open in bb")
        case .logs: return (.logs,"Open in Finder")
        }
    }
    private func select(_ item: Item) {
        switch item {
        case .restart: go(.ask(.restart))
        case .stop: go(.ask(.stop))
        case .restore: home(); c.restore()
        case .chats:
            go(.chats)
            Task { await c.refreshBB(force:true) }
        case .logs:
            c.openLogs()
            tell("Logs",.logs,"The log folder opens in Finder.")
        }
    }
    private func question(_ consent: Consent) -> String {
        switch consent {
        case .stop where standby: return "Quit the engine?\nNo model is loaded.\nChats are kept."
        case .stop:
            let frees = c.memory.map { String(format:"Frees %.1f GiB.",$0) } ?? "Frees the memory."
            return "Stop the server?\n\(frees)\nChats are kept."
        case .restart: return "Restart the server?\nReplies will pause.\nChats are kept."
        case .copy(let levels):
            let one = levels.count == 1
            return "Set \(levelName(c.draft.effort)) in \(levels.count) \(one ? "chat" : "chats")?"
                + "\nThis replaces\n\(one ? "its own level." : "their own levels.")"
        }
    }
    private var chats: String {
        guard let bb = c.bb else { return "Looking for bb." }
        if !bb.available { return "bb is unavailable.\nStart it and look\nhere again." }
        let all = bb.levels.count, one = all == 1, level = levelName(c.draft.effort)
        if all == 0 { return "No Qwen chats\nare open in bb." }
        let head = "\(all) Qwen \(one ? "chat" : "chats") in bb,\n"
        if bb.busy { return head+"Qwen is busy." }
        let other = bb.levels.values.filter { $0 != c.chatLevel }.count
        if other == 0 { return head+(one ? "it is" : "all are")+" on \(level)." }
        return head+(one ? "it is" : other == 1 ? "1 is" : "\(other) are")+" not on \(level)."
    }

    // MARK: Keys

    /// The two keys on the bottom line. `main` is the one Command-Return presses.
    private var keys: Keys {
        let back = Key(name:"Back") { self.back() }
        let menu = Key(name:"Menu") { self.go(.menu(self.items[0])) }
        switch page {
        case .home:
            if place == .checking || place == .failed && c.retrying { return Keys(hint:"One moment") }
            if place == .failed { return Keys(left:menu,right:Key(name:"Retry") { self.c.retry() },main:.right) }
            let step = c.matter?.step
            let next = step.map { step in Key(name:step.rawValue) { self.take(step) } }
            if c.editing {
                let reset = Key(name:"Reset") { self.c.reset(); self.home() }
                if c.held { return Keys(right:reset,hint:"Wait for Qwen") }
                return Keys(left:next,right:reset,main:next == nil ? nil : .left)
            }
            if c.held { return Keys(left:menu) }
            let usual: Matter.Step = c.state?.online == true ? .stop : .start
            return Keys(left:menu,right:next ?? Key(name:usual.rawValue) { self.take(usual) },main:(step ?? usual) == .stop ? nil : .right)
        case .advanced: return Keys(right:back)
        case .list, .menu: return Keys(left:Key(name:"Select") { self.enter() },right:back)
        case .chats:
            guard c.canCopy, let levels = c.bb?.levels else { return Keys(left:Key(name:"OK") { self.home() },main:.left) }
            return Keys(left:Key(name:"Copy") { self.go(.ask(.copy(levels))) },right:back,main:.left)
        case .ask(let consent):
            let name: String
            switch consent {
            case .stop: name = "Stop"
            case .restart: name = "Restart"
            case .copy: name = "Copy"
            }
            return Keys(left:Key(name:name) { self.agree(consent) },right:back)
        case .note: return Keys(left:Key(name:"OK") { self.home() },main:.left)
        case .work(let job): return Keys(hint:job.time)
        }
    }
    private func key(_ side: Side) -> Key? { side == .left ? keys.left : keys.right }
    private func rest(on side: Side) { if let key = key(side) { foot = (side,key.name) } }
    /// The key Return presses, painted solid. The cursor stays on a key only
    /// under the name it was put on: if a report turns Stop into Load, it is back
    /// where the screen starts. That is a row, Back in a question, else the main key.
    private var aimed: Side? {
        if let foot, key(foot.side)?.name == foot.name { return foot.side }
        switch place {
        case .failed, .chats, .note: return keys.main
        case .ask: return .right
        default: return nil
        }
    }
    /// What Return acts on.
    private var aim: Act? {
        if let aimed { return named(aimed) }
        switch page {
        case .home: return place == .home ? .row(Setting.home[row]) : nil
        case .advanced: return .row(Setting.more[row])
        case .list(let s,let option): return .pick(c.options(s)[index(option,s)])
        case .menu: return .select(item)
        default: return nil
        }
    }
    private func named(_ side: Side) -> Act? { key(side).map { .key(side,$0.name) } }

    /// `held` is the repeat of a key kept down: it moves the cursor, but it
    /// never confirms or closes anything. Return does only what the last picture
    /// showed: a report can change a key just before it is pressed.
    func press(_ button: Button, held: Bool = false) {
        switch button {
        case .up: move(-1)
        case .down: move(1)
        case .left: sideways(-1)
        case .right: sideways(1)
        case _ where held: break
        case .back: back()
        case .main: if case .home = page, let main = keys.main.flatMap(named), main == painted.main { perform(main) }
        case .enter: enter()
        }
    }
    private func enter() {
        guard let aim, aim == painted.enter else { return }
        if case .row(let s) = aim { open(s) } else { perform(aim) }
    }
    private func sideways(_ n: Int) {
        if aimed != nil { rest(on:n < 0 ? .left : .right) }
        else if place == .home { step(Setting.home[row],n) }
        else if place == .advanced { step(Setting.more[row],n) }
    }

    // MARK: Mouse

    /// `count` is the number of the click in a double or triple click. The rest
    /// of it acts only on what took the first one, never on a new screen.
    func click(_ x: Int, _ y: Int, count: Int = 1) {
        let act = zones.last { $0.holds(x,y) }?.act
        if count > 1 && (act != clicked?.act || place != clicked?.place) { return }
        clicked = act.map { (place,$0) }
        if let act { perform(act) }
    }
    private func perform(_ act: Act) {
        switch act {
        case .row(let s):
            stand(on:s)
            if c.missing(s) || s == .advanced || c.options(s).count != 2 { open(s) } else { step(s,1) }
        case .step(let s,let n): stand(on:s); step(s,n)
        case .pick(let option):
            guard case .list(let s,_) = page, c.options(s).contains(option) else { break }
            c.set(s,to:option)
            show(s)
        case .select(let item): if items.contains(item) { select(item) }
        case .scroll(let n): move(n)
        case .key(let side,let name): if let key = key(side), key.name == name { key.press() }
        case .details: if let matter = c.matter { tell(matter.step == .stop ? "Error" : "Check",.warning,matter.full ?? matter.brief) }
        }
    }
    private func stand(on s: Setting) {
        if let i = (place == .home ? Setting.home : Setting.more).firstIndex(of:s) { row = i; foot = nil }
    }
    /// The cursor follows the mouse, except to a key that Return would not press.
    func hover(_ x: Int, _ y: Int) {
        switch zones.last(where:{ $0.holds(x,y) })?.act {
        case .row(let s), .step(let s,_): stand(on:s)
        case .pick(let option): if case .list(let s,_) = page { page = .list(s,option) }
        case .key(let side,let name): if aimed != nil || place == .home { foot = (side,name) }
        default: break
        }
    }
    /// One notch is one step. The wheel stops at the ends of a list.
    func wheel(_ delta: Double, at now: TimeInterval) {
        let i, count: Int
        switch page {
        case .list(let s,let option): (i,count) = (index(option,s),c.options(s).count)
        case .menu: (i,count) = (items.firstIndex(of:item)!,items.count)
        default: return
        }
        rolled.sum += delta
        if abs(rolled.sum) < 24 || now-rolled.at < 0.13 { return }
        let n = rolled.sum > 0 ? 1 : -1
        rolled = (0,now)
        if (0..<count).contains(i+n) { move(n) }
    }

    // MARK: Time

    private var readings: (speed: Double, memory: Double) { (c.speed ?? 0,c.memory ?? 0) }

    /// Moves what moves on its own: the scales, the eye, the blink of low
    /// memory and the snake. True if the picture changed.
    func tick(_ now: TimeInterval) -> Bool {
        let last = clock ?? now
        clock = now
        if calm { return false }
        if place == .work {
            let step = (now/0.12).rounded(.down) > (last/0.12).rounded(.down)
            if step { snake.step() }
            return step
        }
        // Each 60 ms the scale covers 16% of the way that is left.
        func glide(_ from: Double, _ to: Double) -> Double {
            let left = (to-from)*pow(0.84,max(0,now-last)/0.06)
            return abs(left) < 0.3 ? to : to-left
        }
        let old = (shown,blink,wink), goal = readings
        shown = (glide(shown.speed,goal.speed),glide(shown.memory,goal.memory))
        blink = c.memoryLow && now.truncatingRemainder(dividingBy:1.1) > 0.65
        wink = c.state?.online == true && now.truncatingRemainder(dividingBy:4.6) < 0.16
        return place == .home && (old.0 != shown || old.1 != blink || old.2 != wink)
    }

    // MARK: Drawing

    func draw() -> Lcd {
        // Reduce Motion needs no ticks: the readings are shown as they are.
        if calm { (shown,blink,wink) = (readings,false,false) }
        zones = []
        var lcd = Lcd()
        switch page {
        case .home: if let issue = c.issue { lcd.header("Error"); card(.warning,issue,&lcd) } else { drawHome(&lcd) }
        case .advanced:
            lcd.header("Advanced")
            rows(Setting.more,14,&lcd)
            dotted(71,&lcd)
            lcd.paragraph(c.draft.briefIssue ?? "Pi sums up at \(size(c.draft.context-c.draft.reserve)),\nkeeps the last \(size(c.draft.keep)).",82)
        case .list(let s,let option): drawList(s,index(option,s),&lcd)
        case .menu:
            let item = self.item, (icon,text) = describe(item), x = Lcd.middle-4
            lcd.header("Menu")
            lcd.text(item.rawValue,x,20,.big,align:.center)
            lcd.icon(icon,x,71)
            lcd.text(text,x,115,align:.center)
            zone(0,12,Lcd.width,126,.select(item))
            scroll(items.firstIndex(of:item)!,items.count,&lcd)
        case .chats: lcd.header("Chats"); card(.chats,chats,&lcd)
        case .ask(let consent):
            let title: String, icon: Lcd.Icon
            switch consent {
            case .stop: (title,icon) = ("Stop",.stop)
            case .restart: (title,icon) = ("Restart",.restart)
            case .copy: (title,icon) = ("Chats",.chats)
            }
            lcd.header(title)
            card(icon,question(consent),&lcd)
        case .note(let note):
            lcd.header(note.title)
            if let icon = note.icon { card(icon,note.text,&lcd) }
            else { lcd.goose(.done,honk:honking); lcd.paragraph(note.text,90) }
        case .work(let job):
            lcd.header(job.title)
            lcd.box(2,13,106,106)
            snake.draw(on:&lcd)
            lcd.text(job.text,Lcd.middle,125,align:.center)
        }
        drawKeys(&lcd)
        painted = (aim,keys.main.flatMap(named))
        return lcd
    }
    private var honking: Bool { c.state?.online == true && c.state?.runningVersion == "uncensored" }
    private func zone(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ act: Act) { zones.append(Zone(x:x,y:y,width:w,height:h,act:act)) }
    private func dotted(_ y: Int, _ lcd: inout Lcd) { for x in stride(from:0,to:Lcd.width,by:2) { lcd.dot(x,y) } }
    /// Three columns that narrow to a point.
    private func arrow(_ x: Int, _ y: Int, _ n: Int, _ on: Bool, _ lcd: inout Lcd) {
        for k in 0..<3 { lcd.fill(x+k*n,y+k,1,5-2*k,on) }
    }

    /// Solid is what Return presses. A frame marks the main key while the
    /// cursor is elsewhere.
    private func drawKeys(_ lcd: inout Lcd) {
        let keys = self.keys, aimed = self.aimed, y = Lcd.height-13
        for side in [Side.left,.right] {
            guard let name = key(side)?.name else { continue }
            let alone = side == .left && keys.right == nil
            let w = Lcd.Face.key.width(name)+8
            let x = side == .right ? Lcd.width-w : alone ? Lcd.nearest(Double(Lcd.middle)-Double(w)/2) : 0
            if aimed == side { lcd.fill(x,y,w,13) } else if keys.main == side { lcd.box(x,y,w,13) }
            lcd.text(name,x+4,y+2,.key,on:aimed != side)
            zone(side == .right ? Lcd.middle : 0,y-2,alone ? Lcd.width : Lcd.middle,15,.key(side,name))
        }
        if let hint = keys.hint {
            if keys.right == nil { lcd.text(hint,Lcd.middle,Lcd.height-11,align:.center) } else { lcd.text(hint,4,Lcd.height-11) }
        }
    }
    /// The text sits above the keys. The picture takes what is left, or gives
    /// way to a long message.
    private func card(_ icon: Lcd.Icon, _ text: String, _ lcd: inout Lcd) {
        let n = Lcd.Face.small.wrap(text,102).count, y = n > 4 ? 137-n*11 : 88
        if y >= 78 { lcd.icon(icon,Lcd.middle,n > 4 ? y/2 : 48) }
        lcd.paragraph(text,y)
    }
    private func rows(_ rows: [Setting], _ top: Int, _ lcd: inout Lcd) {
        let live = place != .checking, resting = live && aimed == nil
        for (i,s) in rows.enumerated() {
            let y = top+i*14, on = resting && i == row, missing = c.missing(s), opens = s == .advanced
            if on { lcd.fill(0,y,Lcd.width,14) }
            lcd.text(s.title+(c.edited(s) ? "*" : ""),4,y+3,on:!on)
            let value = live ? c.value(s) : "–", x = Lcd.width-10-Lcd.Face.small.width(value)
            lcd.text(value,x,y+3,on:!on)
            if opens || on && !missing { arrow(Lcd.width-7,y+4,1,!on,&lcd) }
            if on && !missing && !opens { arrow(x-4,y+4,-1,false,&lcd) }
            guard live else { continue }
            zone(0,y,Lcd.width,14,.row(s))
            if missing || opens { continue }
            zone(Lcd.width-11,y,11,14,.step(s,1))
            if on { zone(x-10,y,10,14,.step(s,-1)) }
        }
    }
    private func scroll(_ i: Int, _ n: Int, _ lcd: inout Lcd) {
        let x = Lcd.width-4, y = 17, h = 112, thumb = 9
        for k in 0..<3 { lcd.fill(x-k,y+k,1+2*k,1); lcd.fill(x-k,y+h-1-k,1+2*k,1) }
        zone(Lcd.width-14,y-4,14,20,.scroll(-1))
        zone(Lcd.width-14,y+h-16,14,20,.scroll(1))
        lcd.fill(x,y+6,1,h-12)
        lcd.fill(x-1,Lcd.nearest(Double(y+6)+Double(h-12-thumb)*(n < 2 ? 0 : Double(i)/Double(n-1))),3,thumb)
    }
    private func drawList(_ s: Setting, _ at: Int, _ lcd: inout Lcd) {
        let options = c.options(s), tall = s == .profile, h = tall ? 28 : 14, fit = tall ? 3 : 8
        let from = max(0,min(at-fit/2,options.count-fit)), long = options.count > fit
        lcd.header(s.title)
        for (k,option) in options.dropFirst(from).prefix(fit).enumerated() {
            let y = 16+k*h, on = from+k == at, mid = y+(tall ? 9 : 6), w = long ? Lcd.width-10 : Lcd.width
            if on { lcd.fill(0,y,w,h) }
            for b in -3...3 { for a in -3...3 {
                let far = hypot(Double(a),Double(b))
                if far <= 3.4 && (far > 2.4 || c.value(s) == option && far < 1.5) { lcd.dot(8+a,mid+b,!on) }
            } }
            lcd.text(option,17,y+(tall ? 5 : 3),tall ? .key : .small,on:!on)
            if tall {
                let limits = Preset.allCases[from+k].limits
                lcd.text("\(tokens(limits.context)), reply \(tokens(limits.response))",17,y+17,on:!on)
            }
            zone(0,y,w,h,.pick(option))
        }
        if long { scroll(at,options.count,&lcd) }
    }
    /// Signal is speed, battery is engine memory. Eleven whole blocks each.
    private func meters(_ lcd: inout Lcd) {
        let n = 11, right = Lcd.width-7
        func lit(_ value: Double, _ top: Double) -> Int { value <= 0 ? 0 : max(1,min(n,Lcd.nearest(value/top*Double(n)))) }
        let speed = lit(shown.speed,120), memory = blink ? 0 : lit(shown.memory,capacity)
        for i in 0..<n {
            let y = 44-i*3
            if i < speed { lcd.fill(1,y,2+(i+1)/2,2) } else { lcd.dot(1,y+1) }
            if i < memory { lcd.fill(right,y,6,2) } else { lcd.dot(right+5,y+1) }
        }
        lcd.fill(3,47,1,5)
        for (x,y) in [(1,47),(2,48),(5,47),(4,48)] { lcd.dot(x,y) }
        lcd.box(right,48,6,4); lcd.fill(right+2,47,2,1)
    }
    private func drawHome(_ lcd: inout Lcd) {
        let phase = c.state?.phase, online = c.state?.online == true, waiting = c.state == nil, matter = c.matter
        // Where the label below has no room, the title says it: a blinking
        // scale is no warning with Reduce Motion.
        lcd.header(c.memoryLow && (matter != nil || phase == "reading") ? "Memory is low" : c.status)
        meters(&lcd)
        if let matter {
            let lines = Lcd.Face.small.wrap(matter.brief,86)
            lcd.paragraph(matter.brief,Lcd.nearest(33-Double(lines.count)*5.5),limit:86)
            if matter.full != nil { zone(10,8,90,44,.details) }
        } else {
            lcd.goose(.home,honk:honking,asleep:wink || !waiting && (!online || phase == "sleeping"))
            if online {
                func number(_ v: Double?) -> String { v.map { String(format:"%.1f",$0) } ?? "–" }
                lcd.text(number(c.speed),11,13,.big)
                lcd.text("tok/s",11,24)
                lcd.text(number(c.memory),Lcd.width-11,13,.big,align:.right)
                lcd.text("GiB",Lcd.width-11,24,align:.right)
            } else if !waiting {
                lcd.text("z",75,20)
                lcd.text("Z",82,13,.big)
            }
            caption(&lcd)
        }
        if row > 0 || aimed != nil || waiting { dotted(53,&lcd) }
        rows(Setting.home,54,&lcd)
    }
    /// The line under the goose.
    private func caption(_ lcd: inout Lcd) {
        let s = c.state
        if s?.phase == "reading" {
            let part = s?.prompt.flatMap { total in s?.processed.map { min(1,Double($0)/Double(max(1,total))) } }
            lcd.box(12,45,62,6)
            if let part { lcd.fill(14,47,Lcd.nearest(58*part),2) }
            lcd.text(part.map { "\(Int($0*20)*5)%" } ?? "–",Lcd.width-12,44,align:.right)
            return
        }
        if c.memoryLow {
            let text = "Memory is low", w = Lcd.Face.small.width(text)+6
            lcd.fill(Lcd.middle-(w+1)/2,43,w,10)
            lcd.text(text,Lcd.middle,44,align:.center,on:false)
            return
        }
        let text: String
        switch s?.phase {
        case nil: text = "Finding server"
        case "generating" where s?.generated != nil: text = "\(grouped(s!.generated!)) tokens"
        case "loading": text = "Loading weights"
        case "sleeping": text = "Loads on demand"
        default:
            text = c.bb?.busy == true ? "Busy in bb" : s!.online ? "\(c.versionTag.name), \(engineName(s!.engine))" : "No model loaded"
        }
        lcd.text(text,Lcd.middle,44,align:.center)
    }
}
