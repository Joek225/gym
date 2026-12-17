import AppKit

/// The menu bar at the top of the screen, with Chrome's keyboard shortcuts.
/// Menu items without a fixed target go to whatever is active (the window,
/// the web page, or the address bar), which is how Mac apps normally work.
@MainActor
enum MainMenu {
    private typealias W = BrowserWindowController

    static func build() -> NSMenu {
        let main = NSMenu()

        let app = submenu(in: main, title: "beababrowser")
        app.addItem(withTitle: "About beababrowser", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(W.openSettings(_:)), keyEquivalent: ",")
        app.addItem(withTitle: "Make Default Browser…", action: #selector(AppDelegate.makeDefaultBrowser(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Passwords…", action: #selector(W.openPasswords(_:)), keyEquivalent: "p")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(.separator())
        app.addItem(withTitle: "Hide beababrowser", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit beababrowser", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let file = submenu(in: main, title: "File")
        file.addItem(withTitle: "New Tab", action: #selector(W.newTab(_:)), keyEquivalent: "t")
        file.addItem(withTitle: "New Window", action: #selector(AppDelegate.newWindow(_:)), keyEquivalent: "n")
        file.addItem(withTitle: "New Private Window", action: #selector(AppDelegate.newPrivateWindow(_:)), keyEquivalent: "n")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: "Reopen Closed Tab", action: #selector(W.reopenClosedTab(_:)), keyEquivalent: "t")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(withTitle: "Search or Go to Address…", action: #selector(W.focusAddressBar(_:)), keyEquivalent: "l")
        file.addItem(.separator())
        file.addItem(withTitle: "Close Tab", action: #selector(W.closeTab(_:)), keyEquivalent: "w")
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
            .keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        file.addItem(withTitle: "Print…", action: #selector(W.printPage(_:)), keyEquivalent: "p")
        file.addItem(.separator())
        file.addItem(withTitle: "Passwords…", action: #selector(W.openPasswords(_:)), keyEquivalent: "")

        let edit = submenu(in: main, title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        // Like Chrome: ⌘⇧V pastes plain text, without the copied formatting.
        edit.addItem(withTitle: "Paste and Match Style", action: #selector(W.pasteWithoutFormatting(_:)), keyEquivalent: "V")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Copy Page Address", action: #selector(W.copyPageAddress(_:)), keyEquivalent: "")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Find…", action: #selector(W.findInPage(_:)), keyEquivalent: "f")
        edit.addItem(withTitle: "Find Next", action: #selector(W.findNext(_:)), keyEquivalent: "g")
        edit.addItem(withTitle: "Find Previous", action: #selector(W.findPrevious(_:)), keyEquivalent: "g")
            .keyEquivalentModifierMask = [.command, .shift]

        let view = submenu(in: main, title: "View")
        view.addItem(withTitle: "Hide Groups Bar", action: #selector(W.toggleBookmarksBar(_:)), keyEquivalent: "b")
            .keyEquivalentModifierMask = [.command, .shift]
        view.addItem(withTitle: "Show/Hide Tab Sidebar", action: #selector(W.toggleSidebar(_:)), keyEquivalent: "s")
            .keyEquivalentModifierMask = [.command, .control]
        view.addItem(.separator())
        view.addItem(withTitle: "Reload Page", action: #selector(W.reloadPage(_:)), keyEquivalent: "r")
        view.addItem(.separator())
        view.addItem(withTitle: "Actual Size", action: #selector(W.actualSize(_:)), keyEquivalent: "0")
        view.addItem(withTitle: "Zoom In", action: #selector(W.zoomInPage(_:)), keyEquivalent: "=")
        view.addItem(withTitle: "Zoom Out", action: #selector(W.zoomOutPage(_:)), keyEquivalent: "-")
        view.addItem(withTitle: "Page Info", action: #selector(W.showPageInfo(_:)), keyEquivalent: "i")
            .keyEquivalentModifierMask = [.command, .option, .shift]
        view.addItem(.separator())
        view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]

        let history = submenu(in: main, title: "History")
        history.addItem(withTitle: "Show All History", action: #selector(W.showHistory(_:)), keyEquivalent: "y")
        history.addItem(.separator())
        history.addItem(withTitle: "Back", action: #selector(W.goBack(_:)), keyEquivalent: "[")
        history.addItem(withTitle: "Forward", action: #selector(W.goForward(_:)), keyEquivalent: "]")
        history.addItem(.separator())
        history.addItem(withTitle: "Reopen Closed Tab", action: #selector(W.reopenClosedTab(_:)), keyEquivalent: "")
        history.addItem(withTitle: "Restore Previous Session", action: #selector(AppDelegate.restorePreviousSession(_:)), keyEquivalent: "")

        let bookmarks = submenu(in: main, title: "Bookmarks")
        bookmarks.addItem(withTitle: "Bookmark This Page…", action: #selector(W.bookmarkThisPage(_:)), keyEquivalent: "d")
        bookmarks.addItem(withTitle: "Add Folder…", action: #selector(W.newBookmarkFolder(_:)), keyEquivalent: "")
        bookmarks.addItem(.separator())
        BookmarksMenuDelegate.shared.fixedItemCount = bookmarks.items.count
        bookmarks.delegate = BookmarksMenuDelegate.shared

        let tab = submenu(in: main, title: "Tab")
        tab.addItem(withTitle: "Search Tabs…", action: #selector(W.searchTabs(_:)), keyEquivalent: "a")
            .keyEquivalentModifierMask = [.command, .shift]
        tab.addItem(.separator())
        tab.addItem(withTitle: "Select Next Tab", action: #selector(W.selectNextTab(_:)), keyEquivalent: "\t")
            .keyEquivalentModifierMask = [.control]
        hidden(tab, "Select Next Tab", #selector(W.selectNextTab(_:)), "}", [.command])
        hidden(tab, "Select Next Tab", #selector(W.selectNextTab(_:)), String(UnicodeScalar(NSRightArrowFunctionKey)!), [.command, .option])
        tab.addItem(withTitle: "Select Previous Tab", action: #selector(W.selectPreviousTab(_:)), keyEquivalent: "\t")
            .keyEquivalentModifierMask = [.control, .shift]
        hidden(tab, "Select Previous Tab", #selector(W.selectPreviousTab(_:)), "{", [.command])
        hidden(tab, "Select Previous Tab", #selector(W.selectPreviousTab(_:)), String(UnicodeScalar(NSLeftArrowFunctionKey)!), [.command, .option])
        tab.addItem(.separator())
        for n in 1...9 {
            let item = tab.addItem(withTitle: n == 9 ? "Select Last Tab" : "Select Tab \(n)",
                                   action: #selector(W.selectTabNumber(_:)), keyEquivalent: "\(n)")
            item.tag = n
        }
        let inGroup = NSMenu(title: "Select Tab in Current Group")
        for n in 1...9 {
            let item = inGroup.addItem(withTitle: n == 9 ? "Last Tab in Group" : "Tab \(n) in Group",
                                       action: #selector(W.selectGroupTabNumber(_:)), keyEquivalent: "\(n)")
            item.keyEquivalentModifierMask = [.option]
            item.tag = n
        }
        let inGroupItem = NSMenuItem(title: "Select Tab in Current Group", action: nil, keyEquivalent: "")
        inGroupItem.submenu = inGroup
        tab.addItem(inGroupItem)
        tab.addItem(.separator())
        tab.addItem(withTitle: "Pin Tab", action: #selector(W.togglePinCurrentTab(_:)), keyEquivalent: "")
        tab.addItem(withTitle: "Duplicate Tab", action: #selector(W.duplicateTab(_:)), keyEquivalent: "")
        tab.addItem(withTitle: "Add Tab to New Group", action: #selector(W.addTabToNewGroup(_:)), keyEquivalent: "g")
            .keyEquivalentModifierMask = [.command, .shift]
        tab.addItem(withTitle: "New Tab in Group", action: #selector(W.newTabInCurrentGroup(_:)), keyEquivalent: "c")
            .keyEquivalentModifierMask = [.command, .control]
        tab.addItem(withTitle: "Close Group", action: #selector(W.closeCurrentGroup(_:)), keyEquivalent: "w")
            .keyEquivalentModifierMask = [.command, .control]

        let extensions = submenu(in: main, title: "Extensions")
        extensions.addItem(withTitle: "Get from Chrome Web Store", action: #selector(W.openWebStore(_:)), keyEquivalent: "")
        extensions.addItem(withTitle: "Add Extension from Folder…", action: #selector(W.addExtensionFolder(_:)), keyEquivalent: "")
        extensions.addItem(.separator())
        ExtensionsMenuDelegate.shared.fixedItemCount = extensions.items.count
        extensions.delegate = ExtensionsMenuDelegate.shared

        let window = submenu(in: main, title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Downloads", action: #selector(W.showDownloads(_:)), keyEquivalent: "j")
            .keyEquivalentModifierMask = [.command, .shift]
        NSApp.windowsMenu = window

        return main
    }

    /// A shortcut that works but doesn't take up a line in the menu.
    private static func hidden(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, _ mods: NSEvent.ModifierFlags) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = mods
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
    }

    private static func submenu(in main: NSMenu, title: String) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        item.submenu = menu
        main.addItem(item)
        return menu
    }
}
