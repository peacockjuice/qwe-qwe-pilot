import SwiftUI
import AppKit

let panelWidth: CGFloat = 460
private let edge: CGFloat = 28

@MainActor
private final class MenuAction: NSObject {
    var selection: Int?
    @objc func select(_ item:NSMenuItem) { selection = item.tag }
}

private struct ValueRow: View {
    let title, value, hint: String
    var values: [String]
    var pick: (Int)->Void
    @State private var hover = false
    var body: some View {
        Button {
            let picker = NSMenu(title:title)
            let action = MenuAction()
            for (index, text) in values.enumerated() {
                let item = NSMenuItem(title:text,action:#selector(MenuAction.select(_:)),keyEquivalent:"")
                item.target=action
                item.tag=index
                item.state = text == value ? .on : .off
                picker.addItem(item)
            }
            var point = NSEvent.mouseLocation
            if let frame = NSApp.keyWindow?.frame {
                point.x = frame.maxX - max(picker.size.width,85) - edge + 10
                if !frame.contains(point) { point.y = frame.midY }
            }
            picker.popUp(positioning:picker.items.first(where: { $0.state == .on }), at:point, in:nil)
            if let i = action.selection { pick(i) }
        } label: {
            Row(title:title) { Value(text:value,symbol:"chevron.up.chevron.down",hover:hover) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint).onHover { hover=$0 }.accessibilityLabel(title).accessibilityValue(value)
    }
}

/// What a row is set to, with the mark of what a click does.
private struct Value: View {
    let text, symbol: String
    var quiet = false
    let hover: Bool
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let t = Theme.of(scheme)
        HStack(spacing:8) {
            Text(text).font(.system(size:13.5,weight:quiet ? .regular : .medium)).monospacedDigit()
                .foregroundStyle(quiet && !hover ? t.quiet : t.text)
            Image(systemName:symbol).font(.system(size:9.5,weight:.semibold))
                .foregroundStyle(hover ? t.text : t.quiet).frame(width:10)
        }
    }
}

private struct Numbers: View {
    let key: WritableKeyPath<Profile,Int>
    let options: [Int]
    let title, hint: String
    @Binding var profile: Profile
    var auto: Bool
    var body: some View {
        let selected = profile[keyPath:key]
        let items = Array(Set(options.map { $0*1024 } + [selected])).sorted()
        ValueRow(title:title,value:tokens(selected),hint:hint,values:items.map(tokens)) { idx in
            var p = profile
            p[keyPath:key] = items[idx]
            profile = auto ? p.automatic : p
        }
    }
}

struct Advanced: View {
    @ObservedObject var c: Controller
    @State var p: Profile
    @State var automatic: Bool
    @State private var confirmCopy = false
    @State private var levelsToConfirm = [String:String]()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    private var canCopy: Bool {
        guard let bb = c.bb, bb.available, !c.pending, p == c.draft, automatic == c.auto else { return false }
        return bb.levels.values.contains { $0 != (p.effort == "off" ? "none" : p.effort) }
    }
    private func note(_ text: String, trouble: Bool = false) -> some View {
        Text(text).font(.system(size:12)).lineSpacing(1.5).padding(.top,10)
            .foregroundStyle(trouble ? Theme.of(scheme).trouble : Theme.of(scheme).quiet)
            .fixedSize(horizontal:false,vertical:true)
    }
    var body: some View {
        let t = Theme.of(scheme)
        VStack(alignment:.leading,spacing:0) {
            Text("Advanced").font(.system(size:19,weight:.semibold)).padding(.bottom,10)
            Row(title:"Automatic compaction settings") {
                Switch(title:"Automatic compaction settings",isOn:automatic) {
                    automatic.toggle()
                    if automatic { p=p.automatic }
                }
            }.help("Choose a reserve based on the response limit and keep recent messages in full.")
            Hairline()
            VStack(spacing:0) {
                Numbers(key:\.keep,options:[2,4,8,12,16,20,24,32,48,64,96,128],
                        title:"Recent history",hint:"Approximate number of tokens kept verbatim during compaction.",
                        profile:$p,auto:false)
                Hairline()
                Numbers(key:\.reserve,options:[8,12,16,20,24,28,32,40,48,64,80,96,128,160],
                        title:"Reserved space",hint:"Pi starts summarizing before this much space remains.",
                        profile:$p,auto:false)
            }.disabled(automatic)
            Hairline()
            note(p.issue ?? "Pi summarizes older messages after \(tokens(p.context-p.reserve)) tokens and keeps about \(tokens(p.keep)) of recent history in full.",
                 trouble:p.issue != nil)
            Hairline().padding(.top,18)
            ValueRow(title:"Pi default reasoning",value:levelName(p.effort),
                     hint:"Used when a client does not choose a level. Reasoning uses part of the response budget.",
                     values:["Off","Low","High","XHigh"]) {
                p.effort = ["off","low","high","xhigh"][$0]
            }
            Hairline()
            note("Choose reasoning in each bb chat. Switching profiles keeps those choices and the Pi default.")
            if canCopy {
                Button("Copy Pi Default to bb Chats…") {
                    levelsToConfirm = c.bb?.levels ?? [:]
                    confirmCopy = true
                }.buttonStyle(PilotButton()).disabled(c.blocked).padding(.top,14)
                    .help("Set the same level once for all available Qwen4 chats.")
            }
            HStack(spacing:8) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(PilotButton()).keyboardShortcut(.cancelAction)
                Button("Done") {
                    c.clearFeedback()
                    c.draft=p; c.auto=automatic
                    dismiss()
                }.buttonStyle(PilotButton(kind:.main)).keyboardShortcut(.defaultAction).disabled(p.issue != nil)
            }.padding(.top,24)
        }
        .foregroundStyle(t.text).padding(.horizontal,edge).padding(.vertical,24).frame(width:420)
        .background(t.body.ignoresSafeArea())
        .alert("Set \(levelName(p.effort)) for all Qwen4 chats?",isPresented:$confirmCopy) {
            Button("Copy Once") {
                guard canCopy, !c.blocked else { return }
                c.run("copyReasoning", expectedLevels:levelsToConfirm)
                dismiss()
            }.disabled(!canCopy || c.blocked)
            Button("Cancel",role:.cancel) {}
        } message: {
            Text("This replaces the individual levels in \(levelsToConfirm.count) idle bb \(levelsToConfirm.count == 1 ? "chat" : "chats"). Future profile changes will keep each chat’s level.")
        }
    }
}
struct Panel: View {
    @ObservedObject var c: Controller
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scene
    @State private var advanced=false
    @State private var advancedHover=false
    @State private var confirmStop=false
    @State private var confirmRestart=false
    var preview = false

    // MARK: Header

    private var failed: Bool { c.issue != nil || c.state?.phase == "error" }
    private var honking: Bool { c.issue == nil && c.state?.online == true && c.state?.runningVersion == "uncensored" }
    /// What the server really runs, not what is selected below.
    private var loaded: String {
        if c.issue != nil { return "The status could not be read" }
        guard let s = c.state else { return "Looking for the server" }
        return s.online ? "\(c.versionTag.name) weights on \(engineName(s.engine))" : "Nothing is loaded"
    }
    private var details: String {
        guard let s = c.state, s.online else { return "Qwen4-35B-A3B in oQ4e" }
        return "Qwen4-35B-A3B in oQ4e, \(tokens(s.actual ?? s.profile.context)) of context on the server"
    }
    private var toolbar: some View {
        HStack(spacing:4) {
            Spacer()
            Button { Task { await c.refresh(force:true) } } label: {
                Image(systemName:"arrow.clockwise").frame(width:28,height:24).contentShape(Rectangle())
            }.help("Refresh status").accessibilityLabel("Refresh status").keyboardShortcut("r").disabled(c.working)
            Menu {
                Button("Restore Previous Settings…") { c.restore() }.disabled(c.state?.previous==nil)
                if c.state?.online==false {
                    Button("Save Only") { c.run("apply") }.disabled(c.blocked || !c.pending || c.draft.issue != nil)
                }
                Divider()
                Button("Show Engine Logs") {
                    let dir = c.state?.preferred == "omlx" ? ".omlx/logs" : "Library/Application Support/Qwen Switch/logs"
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(dir))
                }
                Button("Quit qwe-qwe pilot") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: { Image(systemName:"ellipsis").frame(width:28,height:24).contentShape(Rectangle()) }
            .menuStyle(.button).menuIndicator(.hidden).fixedSize().disabled(c.working).accessibilityLabel("More")
        }
        .buttonStyle(.plain).font(.system(size:13,weight:.medium)).foregroundStyle(Paint.ivory.opacity(0.75))
    }
    private var title: some View {
        HStack(spacing:14) {
            Goose(honk:honking,bust:true).frame(width:66,height:50)
            VStack(alignment:.leading,spacing:2) {
                Text("Qwen4 35B").font(.system(size:23,weight:.semibold)).tracking(-0.3)
                Text(loaded).font(.system(size:13))
                    .foregroundStyle(c.versionTag.alert || c.issue != nil ? Paint.coral : honking ? Paint.brass : Paint.ivory.opacity(0.72))
            }.lineLimit(1).help(details)
            Spacer(minLength:0)
            HStack(spacing:7) {
                if c.working { ProgressView().controlSize(.small) }
                Text(c.status).font(.system(size:13,weight:.medium))
                    .foregroundStyle(failed ? Paint.coral : Paint.ivory.opacity(c.state?.online == true || c.working ? 1 : 0.62))
            }.help(c.state?.phase == "sleeping" ? "The server is ready and will reload the model on demand." : c.status)
        }
    }
    private func readout(_ title: String, _ value: String?, _ unit: String = "", trouble: Bool = false) -> some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(value ?? "–").font(.system(size:27,weight:.medium)).monospacedDigit().tracking(-0.5)
                    .foregroundStyle(trouble ? Paint.coral : Paint.ivory)
                if value != nil && !unit.isEmpty { Text(unit).font(.system(size:12.5)) }
            }
            Text(title).font(.system(size:11.5))
        }
        .foregroundStyle(Paint.ivory.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
    private var readouts: some View {
        let s = c.working || c.issue != nil ? nil : c.state
        return HStack(spacing:0) {
            readout("Speed",s?.speed.map { String(format:"%.1f",$0) },"tok/s")
                .help("Server-reported generation speed averaged across requests.")
            readout("Memory",s?.memory.map { String(format:"%.1f",$0/1073741824) },"GiB")
                .help("Memory allocated by Splash or used by the loaded oMLX model.")
            readout("Memory pressure",s?.pressure?.capitalized,trouble:s?.pressure != nil && s?.pressure?.lowercased() != "normal")
                .help("System memory pressure. A dash means the server has no reading.")
        }
    }
    private var header: some View {
        VStack(alignment:.leading,spacing:0) {
            title
            readouts.padding(.top,24)
        }
        .foregroundStyle(Paint.ivory).padding(.horizontal,edge).padding(.top,14).padding(.bottom,24)
        .background(Paint.racing)
        // The buttons share the title bar with the window controls.
        .overlay {
            GeometryReader { g in
                let bar = max(g.safeAreaInsets.top,28)
                toolbar.padding(.trailing,12).frame(height:bar).offset(y:-g.safeAreaInsets.top)
            }
        }
        .environment(\.colorScheme,.dark)
    }

    // MARK: Settings

    private var controls: some View {
        let ready = c.state?.canSwitchVersion == true
        let locked = c.working || c.state == nil
        return VStack(spacing:0) {
            Row(title:"Engine") {
                Segments(items:[
                    .init(title:"Splash",hint:"Splash with DFlash 2. Apply to switch servers.",selected:c.chosen=="splash") { c.chosen="splash"; c.clearFeedback() },
                    .init(title:"oMLX",hint:"oMLX with multi-token prediction. Apply to switch servers.",selected:c.chosen=="omlx") { c.chosen="omlx"; c.clearFeedback() }
                ]).frame(width:190)
            }
            Hairline()
            Row(title:"Uncensored",note:ready || c.state == nil ? "Heretic v3 weights" : "Model files are not installed",height:54) {
                Switch(title:"Uncensored model version",isOn:c.version == "uncensored",enabled:ready || c.state == nil,tint:Paint.hex(0xB08A42)) {
                    c.version = c.version == "uncensored" ? "original" : "uncensored"
                    c.clearFeedback()
                }
            }.help(ready ? "Load the Heretic v3 weights. Apply restarts the engine."
                         : "Install the Heretic v3 files to enable this switch.")
            Hairline()
            Row(title:"Profile",note:c.draft.preset == nil ? "Custom limits" : nil) {
                Segments(items:[
                    .init(title:"Speed",hint:"64K context, 8K response",selected:c.draft.preset == .speed) { c.preset(.speed) },
                    .init(title:"Balance",hint:"128K context, 16K response",selected:c.draft.preset == .balance) { c.preset(.balance) },
                    .init(title:"Quality",hint:"Experimental: 128K context, 24K response",selected:c.draft.preset == .quality) { c.preset(.quality) }
                ]).frame(width:252)
            }
            Hairline()
            Numbers(key:\.context,options:[32,48,64,80,96,128,160,192,256,384,512,1024],title:"Context window",
                    hint:"Capacity for instructions, chat, tools and output. Larger requests can take longer to read.",
                    profile:$c.draft,auto:c.auto)
            Hairline()
            Numbers(key:\.response,options:[2,4,8,12,16,24,32,48,64,96,128],title:"Longest response",
                    hint:"Upper limit per model call, including reasoning. Pi can reduce it near a full context.",
                    profile:$c.draft,auto:c.auto)
            Hairline()
            Button { advanced=true } label: {
                Row(title:"Advanced") {
                    Value(text:c.auto ? "Automatic" : "Manual",symbol:"chevron.right",quiet:true,hover:advancedHover)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { advancedHover=$0 }.help("Adjust history, reserved space and the Pi default.")
        }
        .disabled(locked).opacity(locked ? 0.8 : 1)
        .padding(.horizontal,edge).padding(.top,8)
    }

    // MARK: Footer

    private var footer: some View {
        let t = Theme.of(scheme)
        let trouble = c.issue != nil || c.lastError != nil || c.draft.issue != nil
            || (c.versionTag.alert && !c.working && c.state?.busy != true)
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(c.bbCaption).lineLimit(1)
                    .foregroundStyle(c.retryReload || c.bb?.available == false ? t.trouble : t.quiet)
                    .help("bb uses updated limits on the next turn. Each Qwen4 chat keeps its own settings.")
                Spacer()
                if c.retryReload {
                    Button("Reload Limits") { c.run("reload") }.disabled(c.blocked || c.pending)
                } else if c.state?.previous != nil {
                    Button("Restore previous") { c.restore() }.disabled(c.working)
                        .help("Load the previous profile for review. Apply to restore it.")
                }
            }.font(.system(size:12)).buttonStyle(PilotButton(kind:.link))
            if let hint = c.helper {
                Text(hint).font(.system(size:12)).foregroundStyle(trouble ? t.trouble : t.text)
                    .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            }
            HStack(spacing:8) {
                if c.state?.online == true || c.state?.engine == "standby" {
                    Button("Stop") { confirmStop=true }.disabled(c.blocked)
                        .help("Stop the local server and release its memory.")
                    Button("Restart") { confirmRestart=true }
                        .disabled(c.blocked || c.pending || c.state?.online != true)
                        .help("Restart the current engine with the saved settings.")
                }
                Spacer(minLength:0)
                if c.editing {
                    Button("Reset") { c.reset() }.buttonStyle(PilotButton(kind:.link)).disabled(c.working)
                        .padding(.trailing,8).help("Discard edits and reload saved values.")
                }
                // Nothing to apply, nothing to press.
                if c.state != nil && (c.pending || c.state?.online != true) {
                    Button(c.mainTitle) { c.run(c.state?.online==true ? "apply":"start") }
                        .buttonStyle(PilotButton(kind:.main)).keyboardShortcut(.defaultAction)
                        .disabled(c.blocked || c.draft.issue != nil)
                }
            }.buttonStyle(PilotButton()).frame(height:30)
        }.padding(.horizontal,edge).padding(.top,14).padding(.bottom,22)
    }

    var body: some View {
        VStack(spacing:0) {
            header
            controls
            footer
        }
        .frame(width:panelWidth)
        .background {
            VStack(spacing:0) { Paint.racing.frame(height:120); Theme.of(scheme).body }.ignoresSafeArea()
        }
        .sheet(isPresented:$advanced) { Advanced(c:c,p:c.draft,automatic:c.auto) }
        .alert("Stop the server?",isPresented:$confirmStop) {
            Button("Stop",role:.destructive) { c.run("stop") }
            Button("Cancel",role:.cancel) {}
        } message: { Text("This unloads the model. Your settings and chat history are kept.") }
        .alert("Restart the server?",isPresented:$confirmRestart) {
            Button("Restart") { c.run("restart") }
            Button("Cancel",role:.cancel) {}
        } message: { Text("The local endpoint will be unavailable during startup.") }
        .onChange(of:c.draft) { _,_ in if c.editing { c.clearFeedback() } }
        .task(id:scene) {
            guard !preview else { return }
            await c.refresh(force:true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds:scene == .active ? 2_500_000_000 : 10_000_000_000)
                if !Task.isCancelled && NSApp.windows.contains(where: { $0.isVisible && $0.identifier?.rawValue.contains("pilot") == true || $0.isKeyWindow }) {
                    await c.refresh()
                }
            }
        }
    }
}
