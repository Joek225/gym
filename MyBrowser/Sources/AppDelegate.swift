import AppKit
import WebKit

/// The app's starting point. Builds the menu bar and opens browser windows.
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        // Before anything reads saved files or website data: bring them over from the old
        // sandbox folder (once).
        Migration.moveOutOfSandboxIfNeeded()
        super.init()
    }

    static var shared: AppDelegate { NSApp.delegate as! AppDelegate }

    private(set) var controllers: [BrowserWindowController] = []
    private var windowsOpen = false
    private var isRebuilding = false
    private var pendingURLs: [URL] = []

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        // Notice any activity (used to wake windows that blacked out on an idle new tab).
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { event in
            MainActor.assumeIsolated {
                AppDelegate.shared.controllers.forEach { $0.userActed() }
            }
            return event
        }
        // Private windows are never saved.
        SessionSaver.shared.windowsProvider = { [weak self] in self?.controllers.filter { !$0.isPrivate }.map(\.store) ?? [] }
        ContentBlocker.prepare()


        Task { @MainActor in
            // Extensions only start (and use memory) if you've installed any.
            if #available(macOS 15.4, *) {
                if let folder = Self.argument(after: "--install-extension") {   // used by the automatic test
                    let failure = await ExtensionManager.shared.install(from: URL(fileURLWithPath: folder))
                    NSLog("MyBrowser extension install: %@", failure ?? "OK")
                    if CommandLine.arguments.contains("--quit-after-install") { NSApp.terminate(nil); return }
                }
                if CommandLine.arguments.contains("--extensions-all-sites") {   // used by the automatic test
                    let dirs = (try? FileManager.default.contentsOfDirectory(at: ExtensionManager.folder, includingPropertiesForKeys: nil)) ?? []
                    for dir in dirs { ExtensionManager.setSiteAccess(.allSites, for: dir.lastPathComponent) }
                }
                if ExtensionManager.hasInstalledExtensions {
                    await ExtensionManager.shared.loadInstalled()
                    for context in ExtensionManager.shared.contexts {
                        NSLog("MyBrowser extension loaded: %@ (%ld warnings)", ExtensionManager.name(of: context),
                              ExtensionManager.warnings(of: context).count)
                    }
                }
            }
            self.openWindows()
        }
    }

    private static func argument(after flag: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private func openWindows() {
        let sessions = SessionSaver.shared.load()
        if sessions.isEmpty {
            open(BrowserWindowController(session: nil))
        } else {
            for session in sessions { open(BrowserWindowController(session: session)) }
        }

        windowsOpen = true
        pendingURLs.forEach { frontController?.openFromLaunch($0) }
        pendingURLs = []

        // Optional: `MyBrowser --open https://example.com` opens a page at launch.
        if let address = Self.argument(after: "--open"), let url = AddressParser.url(from: address) {
            frontController?.openFromLaunch(url)
        }
        NSApp.activate()

        // Used by the automatic test: make the window very wide and check it stays that size.
        if CommandLine.arguments.contains("--test-page-load"), let controller = frontController {
            // Test only: how far a real site gets (text on the page, errors it hit).
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                controller.selectedTab?.webView?.evaluateJavaScript(
                    "JSON.stringify({title: document.title, url: location.href.slice(0, 80), text: document.body ? document.body.innerText.length : -1, errors: (window.__errs || []).slice(0, 8)})"
                ) { result, error in
                    NSLog("MyBrowser page load test: %@", (result as? String) ?? String(describing: error))
                }
            }
        }
        if let i = CommandLine.arguments.firstIndex(of: "--test-webstore"), i + 1 < CommandLine.arguments.count {
            WebStore.testDownload(id: CommandLine.arguments[i + 1])
        }
        if CommandLine.arguments.contains("--test-memory"), let controller = frontController {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { MemoryTest.run(in: controller) }
        }
        if CommandLine.arguments.contains("--test-drop"), let controller = frontController {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { DropTest.run(in: controller) }
        }
        if CommandLine.arguments.contains("--test-resize"), let window = frontController?.window {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                window.setFrame(NSRect(x: 0, y: 0, width: 1900, height: 1000), display: true)
                window.layoutIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    NSLog("MyBrowser window width after resize: %d", Int(window.frame.width))
                    Self.saveSnapshot(of: window)
                    // Now make it narrow (like a laptop screen) and check nothing forces it wider.
                    window.setFrame(NSRect(x: 0, y: 0, width: 1000, height: 700), display: true)
                    window.layoutIfNeeded()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        NSLog("MyBrowser window width after shrink: %d", Int(window.frame.width))
                        for view in window.contentView?.subviews ?? [] {
                            NSLog("MyBrowser min width of %@: %d", String(describing: type(of: view)), Int(view.fittingSize.width))
                        }
                        // The narrow sidebar, then slid out as if the mouse were over it.
                        guard let controller = self.frontController else { return }
                        controller.testSidebar(peek: false)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            Self.saveSnapshot(of: window, name: "narrow")
                            controller.testSidebar(peek: true)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                Self.saveSnapshot(of: window, name: "peek")
                                controller.testSidebarReset()
                            }
                        }
                    }
                }
            }
        }
    }

    /// Used by the automatic test: saves a picture of the window's top part so the layout can be checked.
    private static func saveSnapshot(of window: NSWindow, name: String = "toolbar") {
        guard let view = window.contentView else { return }
        let rect = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return }
        view.cacheDisplay(in: rect, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
        try? png.write(to: url)
        NSLog("MyBrowser snapshot: %@", url.path)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !isRebuilding }

    func applicationWillTerminate(_ notification: Notification) {
        SessionSaver.shared.saveNow()
        HistoryStore.shared.save()
    }

    // MARK: Windows

    @discardableResult
    func open(_ controller: BrowserWindowController) -> BrowserWindowController {
        if let previous = frontController?.window, let window = controller.window {
            window.setFrame(previous.frame, display: false)
            window.setFrameTopLeftPoint(window.cascadeTopLeft(from: NSPoint(x: previous.frame.minX, y: previous.frame.maxY)))
        }
        controllers.append(controller)
        controller.showWindow(nil)
        if #available(macOS 15.4, *) { ExtensionManager.active?.controller.didOpenWindow(controller) }
        return controller
    }

    /// Re-creates every window with the current colors (used by Settings). Tabs, groups and
    /// pages come back as they were; pages reload when you look at them.
    func rebuildWindows(thenShowSettings: Bool) {
        // Wait a moment: this is usually called from a button inside one of the windows being replaced.
        DispatchQueue.main.async { [weak self] in self?.performRebuild(thenShowSettings: thenShowSettings) }
    }

    private func performRebuild(thenShowSettings: Bool) {
        SessionSaver.shared.saveNow()
        Theme.reload()
        let old = controllers
        let frontWasIndex = old.firstIndex { $0 === frontController } ?? 0
        isRebuilding = true
        var fresh: [BrowserWindowController] = []
        for controller in old where !controller.isPrivate {
            let replacement = BrowserWindowController(session: controller.store.snapshot())
            if let frame = controller.window?.frame { replacement.window?.setFrame(frame, display: false) }
            fresh.append(replacement)
        }
        if fresh.isEmpty { fresh.append(BrowserWindowController(session: nil)) }
        // Open the new windows first, then close the old ones (so the app never has zero windows).
        for c in fresh { controllers.append(c); c.showWindow(nil) }
        for c in old {
            controllers.removeAll { $0 === c }
            c.window?.close()
        }
        isRebuilding = false
        let front = fresh[min(frontWasIndex, fresh.count - 1)]
        front.window?.makeKeyAndOrderFront(nil)
        if thenShowSettings { front.openSettings(nil) }
        SessionSaver.shared.saveNow()
    }

    /// Set when you quit: macOS then closes the windows one by one, and those closes must not
    /// count as "you closed this window" (that used to drop all but one window's tabs).
    private var isQuitting = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isQuitting = true
        SessionSaver.shared.saveNow()   // every window, saved before any of them closes
        return .terminateNow
    }

    /// History → Restore Previous Session: reopens the windows from the backup.
    @objc func restorePreviousSession(_ sender: Any?) {
        let sessions = SessionSaver.shared.load(from: Storage.sessionBackup)
        guard !sessions.isEmpty else {
            let alert = NSAlert()
            alert.messageText = "No earlier session saved"
            alert.informativeText = "A backup is kept whenever a window with tabs is closed."
            alert.runModal()
            return
        }
        for session in sessions { open(BrowserWindowController(session: session)) }
    }

    func windowDidClose(_ controller: BrowserWindowController) {
        if isRebuilding || isQuitting { return }
        if #available(macOS 15.4, *) { ExtensionManager.active?.controller.didCloseWindow(controller) }
        // Keep the very last window in the saved session so its tabs come back next time.
        guard controllers.count > 1 else { SessionSaver.shared.saveNow(); return }
        // Closing a window on purpose keeps its tab groups: they appear on the groups bar as
        // closed groups, so you can reopen them (like Chrome's saved groups).
        if !controller.isPrivate {
            for group in controller.store.groups { GroupLibrary.shared.add(TabStore.savedGroup(group)) }
        }
        controllers.removeAll { $0 === controller }
        SessionSaver.shared.saveNow()
    }

    /// The window you're using (or the first one).
    var frontController: BrowserWindowController? {
        if let key = NSApp.keyWindow?.windowController as? BrowserWindowController { return key }
        if let main = NSApp.mainWindow?.windowController as? BrowserWindowController { return main }
        return controllers.first
    }

    func controller(containing tab: Tab) -> BrowserWindowController? {
        controllers.first { $0.store.allTabs.contains(tab) }
    }

    @objc func makeDefaultBrowser(_ sender: Any?) {
        let app = Bundle.main.bundleURL
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { _ in
            NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { _ in }
        }
    }

    func findTab(_ id: UUID) -> (Tab, BrowserWindowController)? {
        for c in controllers { if let t = c.store.allTabs.first(where: { $0.id == id }) { return (t, c) } }
        return nil
    }

    func findGroup(_ id: UUID) -> (TabGroup, BrowserWindowController)? {
        for c in controllers { if let g = c.store.groups.first(where: { $0.id == id }) { return (g, c) } }
        return nil
    }

    @objc func newWindow(_ sender: Any?) {
        open(BrowserWindowController(session: nil))
    }

    /// Like Chrome's Incognito: nothing from this window is saved (history, cookies,
    /// passwords, tabs). Everything is forgotten when you close it.
    @objc func newPrivateWindow(_ sender: Any?) {
        open(BrowserWindowController(session: nil, isPrivate: true))
    }

    /// Links opened from other apps (when MyBrowser is your default browser).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard windowsOpen else { pendingURLs += urls; return }   // still starting up
        let target = frontController ?? controllers.first
        for url in urls {
            if let target { target.openFromLaunch(url) } else {
                let c = open(BrowserWindowController(session: nil))
                c.openFromLaunch(url)
            }
        }
    }
}
