import AppKit

@main struct Render {
    @MainActor static func main() {
        _ = NSApplication.shared
        let arguments = CommandLine.arguments
        if arguments.contains("--test") { Checks.run(); return }
        if let i = arguments.firstIndex(of:"--dots"), i+1 < arguments.count { Shots.write(to:arguments[i+1]); return }
        if arguments.contains("--icon") {
            for n in [16,32,128,256,512] { for factor in [1,2] {
                Showcase.save(Mark.icon(n*factor),"build/Pilot.iconset/icon_\(n)x\(n)"+(factor == 1 ? "" : "@2x")+".png")
            } }
            return
        }
        if arguments.contains("--readme") { Showcase.readme() } else { Showcase.run() }
    }
}
