import SwiftUI
import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: Controller?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if controller?.working == true {
            let alert = NSAlert()
            alert.messageText = "A change is in progress"
            alert.informativeText = "Please wait until the operation completes before quitting."
            alert.addButton(withTitle:"OK")
            alert.runModal()
            return .terminateCancel
        }
        return .terminateNow
    }
}

@main
struct PilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var controller = Controller()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        Window("qwe-qwe pilot", id:"pilot") {
            Panel(c:controller).onAppear { delegate.controller=controller }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("Show qwe-qwe pilot") { show() }.keyboardShortcut("1")
            }
        }
        MenuBarExtra {
            Button("Show qwe-qwe pilot") { show() }.keyboardShortcut("1")
            Divider()
            Button("Quit qwe-qwe pilot") { NSApp.terminate(nil) }.keyboardShortcut("q").disabled(controller.working)
        } label: {
            let s = controller.state
            Image(nsImage:Goose.menuBar(honk:s?.online == true && s?.runningVersion == "uncensored"))
                .accessibilityLabel("qwe-qwe pilot")
        }
    }
    func show() {
        openWindow(id:"pilot")
        NSApp.activate(ignoringOtherApps:true)
    }
}
