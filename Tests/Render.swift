import SwiftUI
import AppKit
@main struct Render {
    @MainActor static func main() {
        _ = NSApplication.shared
        let cm = CommandLine.arguments
        let pilot = Controller()
        pilot.state = Snapshot(engine:"splash", preferred:"splash",profile:.balance, previous:Profile.balance.applying(.speed),
            phase:"ready", busy:false, drift:false, actual:131072,speed:102.6,memory:28_375_366_205,pressure:"normal",
            version:"original", runningVersion:"original", previousVersion:"original", available:["original","uncensored"])
        pilot.bb = Chats(available:true,levels:["example":"high"],busy:false)
        if cm.contains("--test") {
            let modes:[(Preset,Int,Int,Int,Int)] = [(.speed,64,8,8,16),(.balance,128,16,16,24),(.quality,128,24,16,32)]
            pilot.bb = Chats(available:true,levels:["a":"low","b":"none","c":"high","d":"xhigh"],busy:false)
            for level in ["off","low","high","xhigh"] {
                pilot.draft.effort = level
                for (preset,ctx,out,recent,reserve) in modes {
                    pilot.preset(preset)
                    let p = pilot.draft
                    precondition(p.effort == level && p.preset == preset && p.issue == nil)
                    precondition([p.context,p.response,p.keep,p.reserve] == [ctx,out,recent,reserve].map { $0 * 1024 })
                    precondition(pilot.bbCaption == "bb connected, 4 Qwen chats")
                }
            }
            pilot.draft.keep = 12288
            precondition(pilot.draft.preset == nil)
            pilot.reset()
            precondition(!pilot.editing && pilot.draft == .balance)
            pilot.state?.reloadPending = true
            precondition(pilot.retryReload)
            pilot.state?.reloadPending = false
            // The switch is off until it is turned on, and turning it on is an edit
            // that restarts the engine.
            precondition(pilot.version == "original" && !pilot.editing && !pilot.versionChange)
            pilot.version = "uncensored"
            precondition(pilot.editing && pilot.versionChange && pilot.reloadRequired)
            precondition(pilot.mainTitle == "Switch Version")
            precondition(pilot.helper?.contains("without the usual refusals") == true)
            pilot.chosen = "omlx"
            precondition(pilot.mainTitle == "Switch Engine")
            pilot.reset()
            precondition(pilot.version == "original" && !pilot.editing && pilot.mainTitle == "Apply Changes")
            // What the server actually runs is shown, even when the file disagrees.
            pilot.state?.runningVersion = "uncensored"
            precondition(pilot.state?.versionMismatch == true && pilot.versionChange && pilot.reloadRequired)
            precondition(pilot.helper?.contains("running Uncensored") == true)
            pilot.state?.runningVersion = "original"
            // A restore point from before versions existed keeps the current one.
            pilot.state?.previousVersion = nil
            pilot.restore()
            precondition(pilot.version == "original")
            pilot.state?.previousVersion = "uncensored"
            pilot.restore()
            precondition(pilot.version == "uncensored" && pilot.versionChange)
            pilot.reset()
            // Without the files the switch is unavailable and explains itself.
            pilot.state?.available = ["original"]
            precondition(pilot.state?.canSwitchVersion == false)
            precondition(pilot.helper?.contains("Uncensored is unavailable") == true)
            pilot.state?.available = ["original","uncensored"]
            // A running server whose folder belongs to neither version is
            // named Unknown, never the selected one.
            pilot.state?.runningVersion = nil
            precondition(pilot.state?.versionUnknown == true && pilot.state?.versionMismatch == false)
            precondition(pilot.versionTag.name == "Unknown" && pilot.versionTag.alert)
            precondition(pilot.helper?.contains("does not know") == true)
            precondition(pilot.versionChange && pilot.reloadRequired)
            pilot.state?.runningVersion = "original"
            precondition(pilot.versionTag.name == "Original" && !pilot.versionTag.alert)
            // Restoring a version this Mac has no files for says so.
            pilot.state?.available = ["original"]
            pilot.version = "uncensored"
            pilot.run("apply")
            precondition(pilot.lastError?.contains("missing on this Mac") == true)
            pilot.state?.available = ["original","uncensored"]
            pilot.clearFeedback()
            pilot.reset()
            precondition(pilot.version == "original" && pilot.lastError == nil)
            // A version file the bridge could not read leaves the panel usable
            // and offers the repair instead of an empty switch.
            pilot.state?.version = nil
            pilot.state?.versionError = "Could not read the selected model version."
            precondition(!pilot.blocked && !pilot.editing && pilot.pending && pilot.versionChange)
            precondition(pilot.mainTitle == "Switch Version")
            precondition(pilot.helper?.contains("repair the file") == true)
            pilot.state?.versionError = nil
            pilot.state?.version = "original"
            precondition(!pilot.versionChange && pilot.mainTitle == "Apply Changes")
            print("PASS · 12 preset and reasoning combinations, manual limits, reset, reload, the Uncensored switch and a damaged version file")
            Checks.run()
            return
        }
        if let i = cm.firstIndex(of:"--dots"), i+1 < cm.count { Shots.write(to:cm[i+1]); return }
        if cm.contains("--readme") { Showcase.run(); return }
        if cm.contains("--icon") {
            for n in [16,32,128,256,512] {
                for factor in [1,2] {
                    let sz = CGFloat(n*factor)
                    let art = PilotIcon(size:sz * 0.80)
                        .shadow(color:.black.opacity(0.28),radius:sz * 0.024,y:sz * 0.025)
                        .frame(width:sz,height:sz)
                    let renderer = ImageRenderer(content:art)
                    let name = "icon_\(n)x\(n)"+(factor==1 ? "" : "@2x")
                    let data = NSBitmapImageRep(cgImage:renderer.cgImage!).representation(using:.png,properties:[:])!
                    try! data.write(to:URL(fileURLWithPath:"build/Pilot.iconset/"+name+".png"))
                }
            }
            return
        }
        for (name,dark,change) in states {
            let c = Showcase.controller(uncensored:name.contains("uncensored"))
            change(c)
            Showcase.save(Showcase.capture(Panel(c:c,preview:true),dark:dark),"build/\(name).png")
        }
        for dark in [false,true] {
            let c = Showcase.controller(uncensored:false)
            let sheet = Advanced(c:c,p:c.draft,automatic:!dark)
            Showcase.save(Showcase.capture(sheet,dark:dark,titled:false),"build/advanced-\(dark ? "dark" : "light").png")
        }
        print("Wrote \(states.count + 2) previews to build")
    }

    /// Every state the panel can be in, so a layout change shows up in all of them.
    @MainActor private static let states: [(String,Bool,(Controller) -> Void)] = [
        ("light",false,{ _ in }),
        ("dark",true,{ _ in }),
        ("light-uncensored",false,{ _ in }),
        ("dark-uncensored",true,{ _ in }),
        ("light-edited",false,{ $0.version = "uncensored" }),
        ("dark-edited",true,{ $0.version = "uncensored" }),
        ("light-custom",false,{ $0.draft.context = 1_048_576; $0.draft.response = 131_072; $0.draft = $0.draft.automatic }),
        ("light-invalid",false,{ $0.draft.context = 32768; $0.draft.response = 24576; $0.auto = false }),
        ("light-checking",false,{ $0.state = nil; $0.bb = nil }),
        ("light-switching",false,{ $0.version = "uncensored"; $0.operation = "Switching" }),
        ("light-reading",false,{ $0.state?.phase = "reading"; $0.state?.busy = true; $0.state?.processed = 41_200; $0.state?.prompt = 96_000 }),
        ("light-offline",false,{ $0.state?.engine = "off"; $0.state?.phase = "stopped"; $0.state?.runningVersion = nil
            $0.state?.speed = nil; $0.state?.memory = nil; $0.state?.pressure = nil }),
        ("light-error",false,{ $0.issue = "Cannot read the local settings. Refresh to retry." }),
        ("dark-failed",true,{ $0.lastError = "The new engine did not start. The previous engine, version and limits are back."; $0.chosen = "omlx" }),
        ("light-unknown",false,{ $0.version = "uncensored"; $0.state?.version = "uncensored"; $0.state?.runningVersion = nil; $0.state?.drift = true }),
        ("dark-mismatch",true,{ $0.state?.runningVersion = "uncensored"; $0.state?.drift = true; $0.state?.pressure = "critical" }),
        ("light-missing",false,{ $0.state?.available = ["original"] }),
        ("light-reload",false,{ $0.state?.reloadPending = true; $0.state?.previous = nil }),
    ]
}
