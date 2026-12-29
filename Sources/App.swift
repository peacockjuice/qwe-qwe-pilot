import AppKit

/// Alone in its file, because `build/Render` has a `main` of its own.
@main struct PilotApp {
    @MainActor static func main() {
        let pilot = Pilot(Glass(Screens(Controller())),in:NSWindow())
        NSApplication.shared.delegate = pilot
        withExtendedLifetime(pilot) { NSApplication.shared.run() }
    }
}
