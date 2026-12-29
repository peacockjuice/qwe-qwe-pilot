import Foundation
import AppKit
import Combine

func tokens(_ n: Int) -> String {
    if n == 1_048_576 { return "1M" }
    return n % 1024 == 0 ? "\(n / 1024)K" : grouped(n)
}
/// Three digits a group and a plain space, whatever the system language. The
/// screen has no picture for the other spaces.
func grouped(_ n: Int) -> String {
    let digits = String(n)
    return digits.enumerated().map { $0 > 0 && (digits.count-$0)%3 == 0 ? " \($1)" : "\($1)" }.joined()
}
func engineName(_ id: String) -> String { id == "omlx" ? "oMLX" : "Splash" }
func levelName(_ level: String) -> String { level == "xhigh" ? "XHigh" : level.capitalized }

enum Preset: String, CaseIterable {
    case speed = "Speed", balance = "Balance", quality = "Quality"

    var limits: (context:Int, response:Int) {
        switch self {
        case .speed: return (65536, 8192)
        case .balance: return (131072, 16384)
        case .quality: return (131072, 24576)
        }
    }
}

struct Profile: Codable, Equatable {
    var effort: String
    var context, response, keep, reserve: Int
    static let balance = Profile(effort:"high", context:131072, response:16384, keep:16384, reserve:24576)
    // A preset changes the token budget only. Reasoning belongs to the chat.
    func applying(_ preset: Preset) -> Profile {
        var p = self
        (p.context, p.response) = preset.limits
        return p.automatic
    }
    var preset: Preset? {
        Preset.allCases.first { self == applying($0) }
    }
    var automatic: Profile {
        var p = self
        p.reserve = response + (context < 65536 ? 4096 : 8192)
        p.keep = max(4096, min(context / 8, 16384, context - p.reserve - 8192))
        return p
    }
    var issue: String? {
        if response + 4096 > reserve { return "Reserve must beat Response by 4K." }
        if keep + reserve + 8192 > context { return "These limits do not fit the context." }
        return nil
    }
}
struct Snapshot: Codable {
    var engine: String
    var preferred: String
    var profile: Profile
    var previous: Profile?
    var previousEngine: String?
    var phase: String
    var busy: Bool
    var drift: Bool
    var reloadPending: Bool = false
    var actual: Int?
    var speed: Double?
    var memory: Double?
    var pressure: String?
    var prompt: Int?
    var processed: Int?
    var generated: Int?
    /// nil when the saved selection could not be read.
    var version: String?
    var runningVersion: String?
    var previousVersion: String?
    var versionError: String?
    var available: [String] = ["original"]
    var online: Bool { engine == "splash" || engine == "omlx" }
    var canSwitchVersion: Bool { available.contains("uncensored") }
    /// A running server whose model folder belongs to neither version.
    var versionUnknown: Bool { online && runningVersion == nil }
    /// What the server actually serves, not what the file says.
    var versionMismatch: Bool {
        guard online, let running = runningVersion, let version else { return false }
        return running != version
    }
    /// The weights the server really loaded, not the ones in the file.
    var weights: String { runningVersion.map(versionName) ?? "Unknown" }
    /// The goose has its beak open.
    var honks: Bool { online && runningVersion == "uncensored" }
}
struct Chats: Decodable {
    let available: Bool
    let levels: [String:String]
    let busy: Bool
}
struct Change: Encodable {
    let action: String
    let engine: String
    let expectedEngine: String
    let expected: Profile
    let profile: Profile
    let expectedLevels: [String:String]?
    let version: String
    let expectedVersion: String?
}

func versionName(_ id: String) -> String { id == "uncensored" ? "Uncensored" : "Original" }
struct ResultNote: Decodable { let warning: String }
private struct Response<T:Decodable>: Decodable {
    let ok: Bool
    let error: String?
    let data: T?
}
struct PilotError: Error {
    let message: String
    init(_ string: String) { message = string }
}

/// Everything the panel does outside its window. A test puts its own closures
/// here, so it never starts the helper and never touches the saved settings.
struct Bridge {
    var snapshot: () async throws -> Snapshot = { try await Bridge.call("snapshot") }
    var chats: () async throws -> Chats = { try await Bridge.call("bb") }
    var change: (Change) async throws -> ResultNote = { try await Bridge.call("change",data:JSONEncoder().encode($0)) }
    var open: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
    var copy: @MainActor (String) -> Void = {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString($0,forType:.string)
    }
    /// VoiceOver says it.
    var announce: @MainActor (String) -> Void = {
        NSAccessibility.post(element:NSApp as Any,notification:.announcementRequested,
                             userInfo:[.announcement:$0,.priority:NSAccessibilityPriorityLevel.high.rawValue])
    }
    var warn: @MainActor (_ title: String, _ text: String) -> Void = {
        let alert = NSAlert()
        (alert.messageText,alert.informativeText) = ($0,$1)
        alert.runModal()
    }
    /// The memory of this Mac in GiB.
    var capacity = Double(ProcessInfo.processInfo.physicalMemory)/1_073_741_824
    /// Automatic or manual sizing: the files do not tell, so the panel keeps it.
    var sizing: () -> Bool = { UserDefaults.standard.object(forKey:"automaticSizing") as? Bool ?? true }
    var saveSizing: (Bool) -> Void = { UserDefaults.standard.set($0,forKey:"automaticSizing") }

    static func call<T:Decodable>(_ command: String, data: Data? = nil) async throws -> T {
        try await Task.detached(priority: .utility) {
            guard let helper = Bundle.main.url(forResource:"pilot", withExtension:"py") else {
                throw PilotError("The app is missing its local helper.")
            }
            let p = Process(), output = Pipe(), input = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.arguments = ["-I", "-B", helper.path, command]
            p.standardOutput = output
            p.standardError = FileHandle.nullDevice
            p.standardInput = input
            try p.run()
            if let data { try input.fileHandleForWriting.write(contentsOf: data) }
            try input.fileHandleForWriting.close()
            let body = output.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let response = try JSONDecoder().decode(Response<T>.self, from:body)
            if let value = response.data, response.ok { return value }
            throw PilotError(response.error ?? "The local helper could not finish.")
        }.value
    }
}

/// The speed of the answer in progress: new tokens between two reads over the
/// time between them. The helper gives no request number, so another prompt or
/// a smaller count means another request. No speed also when the count stands.
struct Pace {
    private(set) var speed: Double?
    private var last: (prompt: Int?, generated: Int, at: Date)?
    mutating func read(_ s: Snapshot, at now: Date) {
        guard s.phase == "generating", let generated = s.generated else { self = Pace(); return }
        speed = nil
        if let last, last.prompt == s.prompt, generated > last.generated, now > last.at {
            speed = Double(generated-last.generated)/now.timeIntervalSince(last.at)
        }
        last = (s.prompt,generated,now)
    }
}

/// Something to settle: the step that does it, three short lines about it, and
/// the whole story. No step when Reset is the only way out.
struct Matter {
    /// The name of the key. `Switch`, `Load` and `Restart` stop a running
    /// server, `Apply`, `Sync`, `Repair` and `Reload` leave it alone.
    enum Step: String {
        case start = "Start", stop = "Stop", swap = "Switch", load = "Load", restart = "Restart"
        case apply = "Apply", sync = "Sync", repair = "Repair", reload = "Reload"
    }
    let step: Step?
    let brief: String
    var full: String? = nil
}

@MainActor
final class Controller: ObservableObject {
    @Published var state: Snapshot?
    @Published var bb: Chats?
    @Published var draft = Profile.balance
    @Published var chosen = "splash"
    @Published var version = "original"
    @Published var auto = true
    /// A change is on its way.
    @Published private(set) var working = false
    @Published var issue: String?
    @Published var warning: String?
    @Published var lastError: String?
    @Published var conflict = false
    /// A read the owner asked for is on its way.
    @Published private(set) var retrying = false
    let bridge: Bridge
    private var pace = Pace()
    private var nextBB = Date.distantPast
    private var reading = false
    private var checkingBB = false
    private var serial = 0
    private var first = true
    init(bridge: Bridge = Bridge()) { self.bridge = bridge }
    private func savedSizing(_ profile: Profile) -> Bool {
        bridge.sizing() && profile == profile.automatic
    }
    /// Automatic or manual, as saved.
    var savedAuto: Bool { state.map { savedSizing($0.profile) } ?? auto }
    /// The version in force. With a damaged file it is the one that runs, as in
    /// `change` of pilot.py.
    var savedVersion: String { state?.version ?? state?.runningVersion ?? "original" }
    var editing: Bool {
        guard let state else { return false }
        return state.profile != draft || state.preferred != chosen || version != savedVersion || auto != savedAuto
    }
    var pending: Bool { editing || state?.drift == true || state?.versionError != nil }
    var retryReload: Bool { state?.reloadPending == true && bb?.available == true }
    /// Qwen is busy: settings can be edited but not applied.
    var held: Bool { state?.busy == true || bb?.busy == true }
    var blocked: Bool { state == nil || issue != nil || working || held }
    /// Whether applying stops the server: the conditions of `change` in pilot.py.
    /// A damaged version file alone is no reason.
    var restarts: Bool {
        guard let state, state.online else { return false }
        return chosen != state.engine || loadsWeights || (chosen == "splash" && draft.context != state.actual)
    }
    private var loadsWeights: Bool { version != savedVersion || version != state?.runningVersion }
    var status: String {
        switch state?.phase {
        case "sleeping": return "Standby"
        case "reading": return "Reading"
        case "stopped": return "Offline"
        case "standby": return "Stopped"
        case "error": return "Error"
        case .some(let phase): return phase.capitalized
        case nil: return "Checking"
        }
    }
    /// The one thing the home screen talks about.
    var matter: Matter? {
        guard let state else { return nil }
        if editing {
            if conflict {
                if draft.issue != nil { return Matter(step:nil,brief:"Settings changed\nelsewhere. Reset\nto see them.") }
                return Matter(step:question.step,brief:restarts ? "Changed elsewhere.\nUse your edits?\nServer restarts."
                                                              : "Settings changed\nelsewhere. Use\nyour edits?")
            }
            if let issue = draft.issue { return Matter(step:nil,brief:issue) }
            return question
        }
        // A broken server says so even when it also counts as busy.
        return held && state.phase != "error" ? nil : trouble
    }
    /// What applying the edits does.
    private var question: Matter {
        guard let state, state.online else { return Matter(step:.start,brief:"Start with these\nsettings? Cmd-S\nonly saves them.") }
        if chosen != state.engine {
            return Matter(step:.swap,brief:"Switch to \(engineName(chosen))?\nAbout 15 s.\nChats are kept.")
        }
        if loadsWeights {
            return Matter(step:.swap,brief:version == "uncensored" ? "Load Uncensored?\nFewer refusals.\nServer restarts."
                                                                     : "Back to Original?\nServer restarts.\nChats are kept.")
        }
        if restarts { return Matter(step:.restart,brief:"Restart with new\nlimits?\nChats are kept.") }
        if draft.preset == .quality && state.profile.preset != .quality {
            return Matter(step:.apply,brief:"Experimental:\nreplies up to 24K.")
        }
        if draft.effort != state.profile.effort { return Matter(step:.apply,brief:"New Pi default?\nChats keep theirs.") }
        return Matter(step:.apply,brief:"Apply new limits?\nNo restart.")
    }
    /// What needs the owner when nothing is edited. A fault comes first: with a
    /// broken server the rest cannot be settled.
    private var trouble: Matter? {
        guard let state else { return nil }
        let online = state.online, name = versionName(version)
        if state.phase == "error" {
            return Matter(step:.stop,brief:"The server\nreports a fault.",
                          full:"The server reports a fault. Restart it from the menu, or read the logs.")
        }
        if let problem = state.versionError {
            let step: Matter.Step = !online ? .start : !restarts ? .repair : loadsWeights ? .load : .restart
            return Matter(step:step,brief:"The version file\nis damaged.\n"+(!online ? "Start repairs it." : restarts ? "Server restarts." : "No restart."),
                          full:"\(problem) \(step.rawValue) writes \(name) to the file"+(restarts ? " and restarts the server." : "."))
        }
        if state.versionMismatch, let running = state.runningVersion {
            return Matter(step:.load,brief:"\(versionName(running)) runs,\n\(name) is set.\nLoad restarts it.",
                          full:"The server is running \(versionName(running)). Load \(name) to match your settings.")
        }
        if state.versionUnknown {
            return Matter(step:.load,brief:"Unknown weights\non the server.\nLoad restarts it.",
                          full:"The server loaded a model folder this app does not know. Load \(name) to replace it.")
        }
        if state.drift {
            let brief = "Server and Pi\nlimits differ.\n", full = "The server and Pi limits differ. "
            if !online { return Matter(step:.start,brief:brief+"Start applies it.",full:full+"Start puts the saved limits on both.") }
            return restarts ? Matter(step:.restart,brief:brief+"Server restarts.",full:full+"Restart loads the saved limits.")
                            : Matter(step:.sync,brief:brief+"No restart.",full:full+"Sync puts the saved limits on both.")
        }
        if retryReload {
            let full = "bb still uses the old limits. "
            return online ? Matter(step:.reload,brief:"bb needs the\nnew limits.",
                                   full:full+"Reload sends the new ones, chats take them on the next turn.")
                          : Matter(step:.start,brief:"bb needs the\nnew limits.\nStart sends them.",
                                   full:full+"Start sends the new ones, chats take them on the next turn.")
        }
        return nil
    }
    /// Tokens per second for the screen, nil when there is nothing to show: the
    /// answer in progress, otherwise the average of the server.
    var speed: Double? {
        guard let state, state.online, !["reading","loading","sleeping"].contains(state.phase) else { return nil }
        return pace.speed ?? state.speed
    }
    /// The speed is that of the answer in progress, not the average.
    var live: Bool { pace.speed != nil }
    var capacity: Double { bridge.capacity }
    /// Engine memory in GiB.
    var memory: Double? { state?.online == true ? state?.memory.map { $0/1_073_741_824 } : nil }
    var memoryLow: Bool { state?.online == true && state?.pressure.map { $0.lowercased() != "normal" } == true }
    var canSave: Bool { state?.online == false && !blocked && pending && draft.issue == nil }
    /// Only when it would change something.
    var canRestore: Bool {
        guard let state, issue == nil, let previous = state.previous else { return false }
        return previous != state.profile || (state.previousEngine ?? state.preferred) != state.preferred
            || (state.previousVersion ?? savedVersion) != savedVersion
    }
    /// The Pi default as bb names it.
    var chatLevel: String { draft.effort == "off" ? "none" : draft.effort }
    var canCopy: Bool {
        guard let bb, bb.available, !pending, !blocked else { return false }
        return bb.levels.values.contains { $0 != chatLevel }
    }
    func openLogs() {
        let folder = state?.preferred == "omlx" ? ".omlx/logs" : "Library/Application Support/Qwen Switch/logs"
        bridge.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(folder))
    }
    func clearFeedback() { lastError=nil; warning=nil }
    func preset(_ value: Preset) {
        draft = draft.applying(value)
        auto = true
        clearFeedback()
    }
    func reset() {
        if let state {
            draft = state.profile; auto = savedAuto; chosen = state.preferred
            version = savedVersion
        }
        clearFeedback()
        conflict = false
    }
    func restore() {
        guard let p = state?.previous else { return }
        clearFeedback()
        draft = p
        auto = p == p.automatic
        chosen = state?.previousEngine ?? chosen
        // A restore point written before versions existed keeps the current one.
        version = state?.previousVersion ?? version
    }
    func refreshBB(force: Bool=false) async {
        guard !checkingBB, !working, force || Date() >= nextBB else { return }
        let id = serial
        checkingBB = true
        let snapshot = try? await bridge.chats()
        checkingBB = false
        if serial == id {
            bb = snapshot ?? Chats(available:false,levels:[:],busy:false)
            nextBB = Date().addingTimeInterval(25)
        } else if !working { await refreshBB(force:true) }
    }
    func refresh(force: Bool=false) async {
        guard !working, !reading || force else { return }
        await read(force:force)
        Task { await refreshBB(force:force) }
    }
    /// `refresh` for a key: the key waits, so a second press starts nothing.
    func retry() {
        guard !retrying else { return }
        retrying = true
        Task {
            await refresh(force:true)
            retrying = false
        }
    }
    private func read(force: Bool) async {
        if force { serial += 1 }
        let id = serial
        reading = true
        defer { if serial == id { reading = false } }
        do {
            let report = try await bridge.snapshot()
            if id == serial { receive(report) }
        } catch {
            if id == serial { issue = (error as? PilotError)?.message ?? "Cannot read the local settings. Refresh to retry." }
        }
    }
    /// Takes a report of the helper. The time it came gives the live speed.
    func receive(_ report: Snapshot, at now: Date = Date()) {
        let retain = editing && !first
        if retain && (state?.profile != report.profile || state?.preferred != report.preferred
                      || state?.version != report.version) {
            conflict = true
        }
        pace.read(report,at:now)
        state=report
        issue=nil
        if !retain {
            conflict = false
            draft = report.profile
            chosen = report.preferred
            version = savedVersion
            auto = savedAuto
        }
        first=false
    }
    func run(_ action: String, expectedLevels: [String:String]? = nil) {
        guard let state, !blocked else { return }
        if action == "copyReasoning" && (pending || expectedLevels?.isEmpty != false) { return }
        if (action=="apply" || action=="start") && draft.issue != nil { return }
        if version != savedVersion && !state.available.contains(version) {
            lastError = "The files of \(versionName(version)) are missing on this Mac."
            return
        }
        let request = Change(action:action, engine:chosen, expectedEngine:state.engine, expected:state.profile,
                             profile:draft, expectedLevels:expectedLevels,
                             version:version, expectedVersion:state.version)
        clearFeedback()
        serial += 1
        reading = false
        working = true
        Task {
            do {
                let result = try await bridge.change(request)
                if !result.warning.isEmpty { warning=result.warning }
                conflict = false
                first = action == "apply" || action == "start"
                if first { bridge.saveSizing(auto) }
            } catch {
                lastError=(error as? PilotError)?.message ?? "No confirmation from the local helper. Refresh before retrying."
            }
            // Still busy until the result is read: the old state would offer the same change again.
            await read(force:true)
            working = false
            await refreshBB(force:true)
        }
    }
}
