import AppKit
import PDFKit
import UniformTypeIdentifiers

if CommandLine.arguments.contains("--selftest") {
    Task { @MainActor in await selftest(); exit(0) }
    RunLoop.main.run()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Updater.shared.startChecking()
        // macOS doesn't always ask for a first window, for example when it's restoring after a crash.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if NSDocumentController.shared.documents.isEmpty, NSApp.modalWindow == nil, !NSApp.windows.contains(where: \.isVisible) { Shell.front.showWindow(nil) }
        }
    }
    func applicationShouldOpenUntitledFile(_ app: NSApplication) -> Bool { true }
    func applicationOpenUntitledFile(_ app: NSApplication) -> Bool { Shell.front.showWindow(nil); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) {
        Shell.all.forEach { $0.docs.forEach { $0.reader.remember() } }
    }

    @objc func checkForUpdates(_ sender: Any?) { Updater.shared.checkFromMenu() }
    @objc func clearHistory(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Clear your reading history?"
        alert.informativeText = "This forgets recent PDFs and the pages you left them at. The PDFs themselves aren't touched."
        alert.addButton(withTitle: "Clear"); alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { History.shared.clear() }
    }
    @objc func makeDefault(_ sender: Any?) {
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: .pdf) { error in
            if let error { DispatchQueue.main.async { NSApp.presentError(error) } }
        }
    }

    /// Open Recent
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for b in History.shared.books.prefix(15) { menu.addItem(ActionItem(b.title) { Home.open(b) }) }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(withTitle: "Clear History…", action: #selector(clearHistory), keyEquivalent: "")
    }

    func buildMenu() -> NSMenu {
        let main = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title); m.items = items
            let i = NSMenuItem(); i.submenu = m; main.addItem(i); return m
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key); i.keyEquivalentModifierMask = mods; i.tag = tag; return i
        }
        let line = NSMenuItem.separator
        typealias R = ReaderController

        _ = menu("Folio", [item("About Folio", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), item("Check for Updates…", #selector(checkForUpdates)),
                           item("Make Folio the Default PDF App", #selector(makeDefault)), line(),
                           item("Hide Folio", #selector(NSApplication.hide), "h"), item("Hide Others", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
                           item("Show All", #selector(NSApplication.unhideAllApplications)), line(), item("Quit Folio", #selector(NSApplication.terminate), "q")])
        let recent = NSMenu(); recent.delegate = self
        let recentItem = item("Open Recent", nil); recentItem.submenu = recent
        _ = menu("File", [item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"), recentItem, item("Home", #selector(Shell.goHome), "h", [.command, .shift]), line(),
                          item("Close Tab", #selector(Shell.closeTab), "w"), item("Close Window", #selector(NSWindow.performClose), "w", [.command, .shift]), item("Save", #selector(NSDocument.save(_:)), "s"),
                          item("Save As…", #selector(NSDocument.saveAs), "s", [.command, .shift]), item("Revert to Saved", #selector(NSDocument.revertToSaved)), line(),
                          item("Print…", #selector(NSDocument.printDocument), "p")])
        _ = menu("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), line(),
                          item("Cut", #selector(NSText.cut), "x"), item("Copy", #selector(NSText.copy(_:)), "c"), item("Paste", #selector(NSText.paste), "v"),
                          item("Select All", #selector(NSText.selectAll), "a"), line(),
                          item("Find…", #selector(R.find), "f"), item("Find Next", #selector(R.findNext), "g"), item("Find Previous", #selector(R.findPrevious), "g", [.command, .shift])])
        let ink = item("Highlight Colour", nil); ink.submenu = inkMenu()
        _ = menu("Annotate", [item("Highlight", #selector(R.highlight), "h", [.command, .control]), item("Underline", #selector(R.underline), "u", [.command, .control]), item("Strikethrough", #selector(R.strikethrough), "x", [.command, .control]), ink, line(),
                              item("Add Note…", #selector(R.addNote), "n", [.command, .shift]), item("Show All Notes", #selector(R.showNotes))])
        _ = menu("View", R.modes.enumerated().map { item($1.name, #selector(R.menuMode), "\($0 + 1)", tag: $0) } + [
            item("Cover on Its Own Page", #selector(R.toggleCover)), line(),
            item("Zoom In", #selector(R.zoomIn), "+"), item("Zoom Out", #selector(R.zoomOut), "-"), item("Actual Size", #selector(R.actualSize), "0"),
            item("Zoom to Fit", #selector(R.zoomToFit), "9"), line(),
            item("Show Navigation", #selector(R.flipSidebar), "s", [.command, .control]), item("Show Tools", #selector(R.flipTools), "t", [.command, .control]), item("Read Mode", #selector(R.readMode), "r", [.command, .control]), item("Enter Full Screen", #selector(NSWindow.toggleFullScreen), "f", [.command, .control])])
        _ = menu("Go", [item("Next Page", #selector(PDFView.goToNextPage), "\u{F701}", .option), item("Previous Page", #selector(PDFView.goToPreviousPage), "\u{F700}", .option),
                        item("Go to Page…", #selector(R.goToPage), "g", [.command, .option]), line(), item("Back", #selector(R.goBack), "["), item("Forward", #selector(R.goForward), "]")])
        NSApp.windowsMenu = menu("Window", [item("Minimize", #selector(NSWindow.performMiniaturize), "m"), item("Zoom", #selector(NSWindow.performZoom)), line(),
                                            item("Next Tab", #selector(Shell.nextTab), "\t", .control), item("Previous Tab", #selector(Shell.previousTab), "\t", [.control, .shift]),
                                            item("Move Tab to New Window", #selector(Shell.newWindow)), line(),
                                            item("Bring All to Front", #selector(NSApplication.arrangeInFront))])
        return main
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared, delegate = AppDelegate()
    app.delegate = delegate
    app.mainMenu = delegate.buildMenu()
    withExtendedLifetime(delegate) { app.run() }   // NSApplication doesn't keep its delegate alive
}
