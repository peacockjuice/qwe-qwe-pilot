import AppKit
import Combine

/// The app around the panel: the window, the menus, the goose in the menu bar
/// and the reads of the server.
@MainActor final class Pilot: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private static let name = "qwe-qwe pilot"
    let c: Controller, screens: Screens, glass: Glass, window: NSWindow
    let pauses: (front: TimeInterval, behind: TimeInterval)
    private var reads: Task<Void,Never>?
    private var item: NSStatusItem?
    private var watch: AnyCancellable?

    init(_ glass: Glass, in window: NSWindow, pauses: (front: TimeInterval, behind: TimeInterval) = (2.5,10)) {
        (self.glass,self.window,self.pauses) = (glass,window,pauses)
        screens = glass.screens
        c = screens.c
        super.init()
        window.styleMask = [.titled,.closable,.miniaturizable,.fullSizeContentView]
        window.title = Self.name
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // The case is rounder than a window, so its corners show the desktop.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.setContentSize(Panel.size)
        window.contentView = Panel(glass)
        window.makeFirstResponder(glass)
        window.delegate = self
    }

    // MARK: Starting and quitting

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        let menu = mainMenu()
        NSApp.mainMenu = menu
        NSApp.windowsMenu = menu.items.last?.submenu
        let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.menu = barMenu()
        item.button?.setAccessibilityLabel(Self.name)
        self.item = item
        watch = c.$state.map { $0?.honks == true }.removeDuplicates().sink { item.button?.image = Mark.menuBar(honk:$0) }
        window.center()
        window.setFrameAutosaveName("pilot")
        show()
    }
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        if !c.working { return .terminateNow }
        c.bridge.warn("A change is in progress","Please wait until the operation completes before quitting.")
        return .terminateCancel
    }

    // MARK: Reading the server

    /// At once when the window comes to the front or goes behind, then every
    /// 2.5 seconds in front and every 10 behind. A window that is closed or
    /// minimized asks nothing.
    private func poll() {
        reads?.cancel()
        let pause = window.isKeyWindow ? pauses.front : pauses.behind
        reads = Task { [weak self,c,window] in
            var first = true
            while window.isVisible {
                await c.refresh(force:first)
                first = false
                try? await Task.sleep(nanoseconds:UInt64(pause*1e9))
                if Task.isCancelled { return }
            }
            if !Task.isCancelled { self?.reads = nil }
        }
    }
    func windowDidBecomeKey(_ notification: Notification) { poll() }
    func windowDidResignKey(_ notification: Notification) { poll() }
    /// Closed, minimized and covered windows draw nothing.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        glass.beat()
        // A window can come back without coming to the front.
        if reads == nil { poll() }
    }

    // MARK: Menus

    func mainMenu() -> NSMenu {
        let app = menu(Self.name,[
            NSMenuItem(title:"About \(Self.name)",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:""),
            .separator(),
            NSMenuItem(title:"Hide \(Self.name)",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h"),
            others(),
            NSMenuItem(title:"Show All",action:#selector(NSApplication.unhideAllApplications(_:)),keyEquivalent:""),
            .separator(),
            NSMenuItem(title:"Quit \(Self.name)",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")])
        let file = menu("File",[
            own("Show \(Self.name)",#selector(show),"1"),
            own("Refresh",#selector(refresh),"r"),
            own("Save Only",#selector(save),"s"),
            .separator(),
            NSMenuItem(title:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")])
        let edit = menu("Edit",[own("Copy Message",#selector(copyMessage),"c")])
        let window = menu("Window",[NSMenuItem(title:"Minimize",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")])
        let bar = NSMenu()
        for menu in [app,file,edit,window] {
            let item = NSMenuItem(title:menu.title,action:nil,keyEquivalent:"")
            item.submenu = menu
            bar.addItem(item)
        }
        return bar
    }
    func barMenu() -> NSMenu {
        menu(Self.name,[own("Show \(Self.name)",#selector(show),"1"),.separator(),own("Quit \(Self.name)",#selector(quit),"q")])
    }
    private func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title:title)
        menu.items = items
        return menu
    }
    private func own(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title:title,action:action,keyEquivalent:key)
        item.target = self
        return item
    }
    private func others() -> NSMenuItem {
        let item = NSMenuItem(title:"Hide Others",action:#selector(NSApplication.hideOtherApplications(_:)),keyEquivalent:"h")
        item.keyEquivalentModifierMask = [.command,.option]
        return item
    }
    /// What does nothing now is gray. The commands of the panel need its window.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(refresh): return window.isVisible && !c.working && !c.retrying
        case #selector(save): return window.isVisible && c.canSave
        case #selector(copyMessage): return window.isVisible && screens.message != nil
        case #selector(quit): return !c.working
        default: return true
        }
    }
    @objc func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func refresh() { c.retry() }
    @objc private func save() { screens.save(); glass.beat() }
    @objc private func copyMessage() { if let text = screens.message { c.bridge.copy(text) } }
}
