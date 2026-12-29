import Foundation
import AppKit
import SwiftUI

func tokens(_ n: Int) -> String {
    if n == 1_048_576 { return "1M" }
    if n % 1024 == 0 { return "\(n / 1024)K" }
    return n.formatted()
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
        if response + 4096 > reserve { return "Reserve at least 4K more than the response limit." }
        if keep + reserve + 8192 > context { return "Increase the context or reduce the response, history or reserve." }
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

enum Bridge {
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

@MainActor
final class Controller: ObservableObject {
    @Published var state: Snapshot?
    @Published var bb: Chats?
    @Published var draft = Profile.balance
    @Published var chosen = "splash"
    @Published var version = "original"
    @Published var auto = true
    @Published var operation = ""
    @Published var issue: String?
    @Published var notice: String?
    @Published var warning: String?
    @Published var lastError: String?
    @Published var conflict = false
    @AppStorage("automaticSizing") private var savedAuto = true
    private var nextBB = Date.distantPast
    private var reading = false
    private var checkingBB = false
    private var serial = 0
    private var first = true
    private func savedSizing(_ profile: Profile) -> Bool {
        savedAuto && profile == profile.automatic
    }
    var editing: Bool {
        guard let state else { return false }
        return state.profile != draft || state.preferred != chosen || version != (state.version ?? version)
            || auto != savedSizing(state.profile)
    }
    var pending: Bool { editing || state?.drift == true || state?.versionError != nil }
    var versionChange: Bool {
        guard let state else { return false }
        if state.versionError != nil { return true }
        return version != state.version || (state.online && state.runningVersion != version)
    }
    /// The header tag: the version the server really loaded, with a warning
    /// whenever that is not the selected one or cannot be named at all.
    var versionTag: (name: String, alert: Bool) {
        guard let state else { return (versionName(version), false) }
        if state.versionUnknown { return ("Unknown", true) }
        if let running = state.runningVersion {
            return (versionName(running), state.versionMismatch || state.versionError != nil)
        }
        return (versionName(state.version ?? version), state.versionError != nil)
    }
    var retryReload: Bool { state?.reloadPending == true && bb?.available == true }
    var working: Bool { !operation.isEmpty }
    var blocked: Bool {
        state == nil || issue != nil || working || state?.busy == true || bb?.busy == true
    }
    var reloadRequired: Bool {
        state?.online == true && (chosen != state?.engine || versionChange ||
            (chosen == "splash" && draft.context != state?.actual))
    }
    var mainTitle: String {
        if state?.online != true { return pending ? "Save & Start" : "Start Server" }
        if chosen != state?.engine { return "Switch Engine" }
        if versionChange { return "Switch Version" }
        if reloadRequired { return "Apply & Restart" }
        return "Apply Changes"
    }
    var status: String {
        if working { return operation }
        if issue != nil { return "Error" }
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
    var bbCaption: String {
        guard let bb else { return "Checking bb…" }
        if !bb.available { return "bb unavailable" }
        if bb.busy { return "Qwen is busy in bb" }
        if retryReload { return "bb needs to reload the limits" }
        if bb.levels.isEmpty { return "bb connected" }
        return bb.levels.count == 1 ? "bb connected, 1 Qwen chat" : "bb connected, \(bb.levels.count) Qwen chats"
    }
    var helper: String? {
        if let issue { return issue }
        if working { return "Please wait before sending another request." }
        if conflict { return "Settings changed elsewhere. Reset or apply your edits." }
        if let lastError { return lastError }
        if let err = draft.issue { return err }
        if let warning { return warning }
        if state?.busy == true {
            if let count = state?.processed, let total = state?.prompt, state?.phase=="reading" {
                return "Reading \(count.formatted()) of \(total.formatted()) tokens."
            }
            if let count = state?.generated { return "Generating, \(count.formatted()) tokens so far." }
            return "Server busy. Changes unlock when it finishes."
        }
        if bb?.busy == true { return "Wait for Qwen to finish its current task in bb." }
        if let problem = state?.versionError {
            return "\(problem) Apply \(versionName(version)) to repair the file."
        }
        if state?.versionMismatch == true, let running = state?.runningVersion {
            return "The server is running \(versionName(running)). Apply to load \(versionName(version))."
        }
        if state?.versionUnknown == true {
            return "The server loaded a model folder Pilot does not know. Apply to load \(versionName(version))."
        }
        if state?.canSwitchVersion == false && version == "original" {
            return "Uncensored is unavailable: its model files are missing."
        }
        if versionChange && version == "uncensored" {
            return "Uncensored answers without the usual refusals. The engine reloads other weights."
        }
        if state?.drift == true { return "The server and Pi limits differ. Apply to sync." }
        if reloadRequired { return "The server will reload. Your chats will be preserved." }
        if editing && state?.online == false { return "Use Save Only in the menu to keep the server off." }
        if editing && state?.profile.effort != draft.effort {
            return "Pi default will change to \(levelName(draft.effort)). bb keeps each chat’s settings."
        }
        if editing && draft.preset == .quality { return "Experimental: allows longer responses of up to 24K tokens." }
        if editing { return "These changes keep each bb chat’s settings." }
        return notice
    }
    func clearFeedback() { lastError=nil; notice=nil; warning=nil }
    func preset(_ value: Preset) {
        draft = draft.applying(value)
        auto = true
        clearFeedback()
    }
    func reset() {
        if let state {
            draft = state.profile; auto = savedSizing(state.profile); chosen = state.preferred
            version = state.version ?? version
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
        notice = "Previous settings loaded. Apply to confirm."
    }
    func refreshBB(force: Bool=false) async {
        guard !checkingBB, !working, force || Date() >= nextBB else { return }
        let id = serial
        checkingBB = true
        let snapshot: Chats? = try? await Bridge.call("bb")
        checkingBB = false
        if serial == id {
            bb = snapshot ?? Chats(available:false,levels:[:],busy:false)
            nextBB = Date().addingTimeInterval(25)
        } else if !working { await refreshBB(force:true) }
    }
    func refresh(force: Bool=false) async {
        guard !working, !reading || force else { return }
        if force { serial += 1 }
        let id = serial
        reading = true
        defer { if serial == id { reading = false } }
        do {
            let report: Snapshot = try await Bridge.call("snapshot")
            guard id == serial else { return }
            let retain = editing && !first
            if retain && (state?.profile != report.profile || state?.preferred != report.preferred
                          || state?.version != report.version) {
                conflict = true
            }
            state=report
            issue=nil
            if !retain {
                draft = report.profile
                chosen = report.preferred
                version = report.version ?? report.runningVersion ?? "original"
                auto = savedSizing(draft)
            }
            first=false
        } catch {
            if id == serial { issue = (error as? PilotError)?.message ?? "Cannot read the local settings. Refresh to retry." }
        }
        Task { await refreshBB(force:force) }
    }
    func run(_ action: String, expectedLevels: [String:String]? = nil) {
        guard let state, !blocked else { return }
        if action == "copyReasoning" && (pending || expectedLevels?.isEmpty != false) { return }
        if (action=="apply" || action=="start") && draft.issue != nil { return }
        if version != (state.version ?? version) && !state.available.contains(version) {
            lastError = "The files of \(versionName(version)) are missing on this Mac."
            return
        }
        let request = Change(action:action, engine:chosen, expectedEngine:state.engine, expected:state.profile,
                             profile:draft, expectedLevels:expectedLevels,
                             version:version, expectedVersion:state.version)
        guard let data = try? JSONEncoder().encode(request) else { return }
        clearFeedback()
        serial += 1
        reading = false
        operation = ["start":"Starting","stop":"Stopping","copyReasoning":"Syncing","reload":"Syncing","restart":"Restarting"][action]
            ?? (versionChange ? "Switching" : reloadRequired ? "Reloading" : "Applying")
        Task {
            var ok = false
            do {
                let result: ResultNote = try await Bridge.call("change", data:data)
                ok = true
                if !result.warning.isEmpty { warning=result.warning }
            } catch {
                lastError=(error as? PilotError)?.message ?? "No confirmation from the local helper. Refresh before retrying."
            }
            operation = ""
            if ok {
                conflict = false
                first = action == "apply" || action == "start"
                if first { savedAuto = auto }
                notice = ["start":"Server ready.","stop":"Server stopped.","restart":"Server restarted.",
                          "copyReasoning":"bb chats updated.","reload":"bb will use the new limits on the next turn."][action] ?? "Settings applied."
            }
            await refresh(force:true)
        }
    }
}
