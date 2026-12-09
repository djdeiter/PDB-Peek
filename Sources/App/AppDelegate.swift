import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    var welcome: NSWindow?
    /// Set only by the -PDBPeekAppearance launch argument (screenshots).
    private var appearanceOverride: NSAppearance?
    var windows: [NSWindowController] = []
    private var help: NSWindow?
    private let recentMenu = NSMenu(title: "Open Recent")
    private let chainMenu = NSMenu(title: "Chain")
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false   // one structure per window; keeps View and Window menus free of tab items
        // Screenshot/testing hooks only: -PDBPeekAppearance light|dark forces an appearance.
        switch UserDefaults.standard.string(forKey: "PDBPeekAppearance") {
        case "light": appearanceOverride = NSAppearance(named: .aqua)
        case "dark": appearanceOverride = NSAppearance(named: .darkAqua)
        default: break
        }
        makeMenus()
        if windows.isEmpty { showWelcome() }
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcome() }; return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { urls.forEach { openFile($0) } }
    // MARK: Menus
    // Standard macOS menus. Items without a target go through the responder chain, so view commands act on the
    // structure in the key window and disable themselves when there is none.
    private func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        item.tag = tag; item.target = target
        return item
    }
    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title); items.forEach(menu.addItem)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: ""); parent.submenu = menu
        return parent
    }
    private func makeMenus() {
        let main = NSMenu()
        // App menu
        let services = NSMenu(title: "Services"); NSApp.servicesMenu = services
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: ""); servicesItem.submenu = services
        let app = NSMenu(title: "PDB Peek")
        for i in [item("About PDB Peek", #selector(about), target: self), .separator(), servicesItem, .separator(),
                  item("Hide PDB Peek", #selector(NSApplication.hide(_:)), "h"),
                  item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
                  item("Show All", #selector(NSApplication.unhideAllApplications(_:))), .separator(),
                  item("Quit PDB Peek", #selector(NSApplication.terminate(_:)), "q")] { app.addItem(i) }
        let appItem = NSMenuItem(); appItem.submenu = app; main.addItem(appItem)
        // File
        recentMenu.delegate = self
        let recentItem = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: ""); recentItem.submenu = recentMenu
        let file = NSMenu(title: "File")
        for i in [item("Open…", #selector(openPanel), "o", target: self), recentItem, .separator(),
                  item("Close", #selector(NSWindow.performClose(_:)), "w"),
                  item("Export as PNG…", #selector(MoleculeViewController.exportPNG(_:)), "e", [.command, .shift])] { file.addItem(i) }
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: ""); fileItem.submenu = file; main.addItem(fileItem)
        // Edit: standard items; the ones nothing in the key window handles are disabled automatically.
        let edit = NSMenu(title: "Edit")
        for i in [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
                  item("Cut", #selector(NSText.cut(_:)), "x"),
                  item("Copy", #selector(MoleculeViewController.copy(_:)), "c"),
                  item("Paste", #selector(NSText.paste(_:)), "v"),
                  item("Select All", #selector(NSText.selectAll(_:)), "a")] { edit.addItem(i) }
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: ""); editItem.submenu = edit; main.addItem(editItem)
        // View
        let style = Representation.allCases.map { item($0.title, #selector(MoleculeViewController.selectRepresentation(_:)), String($0.rawValue + 1), .command, tag: $0.rawValue) }
        let color = Coloring.allCases.map { item($0.title, #selector(MoleculeViewController.selectColoring(_:)), String($0.rawValue + 1), [.command, .option], tag: $0.rawValue) }
        chainMenu.delegate = self
        let chainItem = NSMenuItem(title: "Chain", action: nil, keyEquivalent: ""); chainItem.submenu = chainMenu
        let view = NSMenu(title: "View")
        for i in [submenu("Style", style), submenu("Color By", color), chainItem, .separator(),
                  item("Show Water", #selector(MoleculeViewController.toggleWaterFromMenu(_:))),
                  item("Show Hydrogens", #selector(MoleculeViewController.toggleHydrogensFromMenu(_:))), .separator(),
                  item("Rock", #selector(MoleculeViewController.toggleRockFromMenu(_:)), "r"),
                  item("Focus on Selected Atom", #selector(MoleculeViewController.focusAtom)),
                  item("Clear Selection", #selector(MoleculeViewController.clearSelection)),
                  item("Reset View", #selector(MoleculeViewController.resetCamera), "0"), .separator(),
                  item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])] { view.addItem(i) }
        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: ""); viewItem.submenu = view; main.addItem(viewItem)
        // Window (the system appends the list of open windows)
        let window = NSMenu(title: "Window")
        for i in [item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))), .separator(),
                  item("PDB Peek Drop Box", #selector(showWelcome), target: self), .separator(),
                  item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))] { window.addItem(i) }
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: ""); windowItem.submenu = window; main.addItem(windowItem)
        NSApp.windowsMenu = window
        // Help (the system adds the search field)
        let helpMenu = NSMenu(title: "Help")
        for i in [item("PDB Peek Help", #selector(showHelp), "?", target: self), .separator(),
                  item("Open Sample (Crambin)", #selector(openSample), target: self),
                  item("Open Sample (Ethanol)", #selector(openEthanol), target: self), .separator(),
                  item("Enable Quick Look Preview…", #selector(extensionHelp), target: self)] { helpMenu.addItem(i) }
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: ""); helpItem.submenu = helpMenu; main.addItem(helpItem)
        NSApp.mainMenu = main
        NSApp.helpMenu = helpMenu
    }
    private var activeViewer: MoleculeViewController? {
        (NSApp.keyWindow ?? NSApp.mainWindow)?.contentViewController as? MoleculeViewController
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentMenu {
            menu.removeAllItems()
            for url in NSDocumentController.shared.recentDocumentURLs {
                let entry = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
                entry.target = self; entry.representedObject = url; menu.addItem(entry)
            }
            menu.addItem(.separator())
            let clear = NSMenuItem(title: "Clear Menu", action: #selector(clearRecent), keyEquivalent: ""); clear.target = self
            menu.addItem(clear)
        } else if menu === chainMenu {
            menu.removeAllItems()
            guard let viewer = activeViewer, viewer.hasStructure else { return }
            for (index, title) in viewer.chainMenuTitles.enumerated() {
                let entry = NSMenuItem(title: title, action: #selector(MoleculeViewController.selectChain(_:)), keyEquivalent: "")
                entry.tag = index; menu.addItem(entry)
            }
        }
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(clearRecent) { return !NSDocumentController.shared.recentDocumentURLs.isEmpty }
        return true
    }
    @objc private func openRecent(_ sender: NSMenuItem) { if let url = sender.representedObject as? URL { openFile(url) } }
    @objc private func clearRecent() { NSDocumentController.shared.clearRecentDocuments(nil) }
    @objc func showHelp() {
        if let help { help.makeKeyAndOrderFront(nil); return }
        let heading = NSFont.systemFont(ofSize: 15, weight: .semibold), body = NSFont.systemFont(ofSize: 13)
        let text = NSMutableAttributedString()
        func section(_ title: String, _ content: String) {
            text.append(NSAttributedString(string: title + "\n", attributes: [.font: heading, .foregroundColor: NSColor.labelColor]))
            text.append(NSAttributedString(string: content + "\n\n", attributes: [.font: body, .foregroundColor: NSColor.labelColor]))
        }
        section("Getting started", "Choose File > Open, drag a file onto the drop box, or try Help > Open Sample (Crambin). In Finder, select a structure file and press the space bar for a Quick Look preview. If the preview does not appear, enable PDB Peek under System Settings > General > Login Items & Extensions > Quick Look.")
        section("Supported files", "PDB and ENT, CIF and mmCIF, XYZ, MOL and SDF (V2000), and MOL2. The first model or molecule is shown. Files up to 32 MiB and 100,000 atoms open in the app; Quick Look previews up to 16 MiB.")
        section("Looking around", "Drag to rotate, scroll to zoom. Click an atom to see its identity, residue, occupancy and B-factor. View > Rock gently swings the structure; View > Reset View returns to the starting orientation.")
        section("Style and color", "View > Style chooses Auto, Ball & stick, Space filling, Backbone, Lines or Points (Command-1 to 6). View > Color By chooses Element, Chain or Residue rainbow (Option-Command-1 to 3). View > Chain and the Show Water and Show Hydrogens items filter what is drawn.")
        section("Copy and export", "Edit > Copy puts the current view on the clipboard as an image. File > Export as PNG saves it as a PNG at twice the size of the window. Both include the current orientation, style, colors and any selected atoms.")
        section("Privacy", "PDB Peek works entirely on your Mac. It has no network access, accounts or analytics, and only reads files you open and writes images you export.")
        section("Sample data", "Crambin (PDB entry 1CRN) comes from the RCSB Protein Data Bank, whose data are in the public domain (CC0). The ethanol sample is a small illustrative molecule, not energy minimized.")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 520))
        scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        let textView = NSTextView(frame: scroll.bounds)
        textView.isEditable = false; textView.isSelectable = true; textView.textContainerInset = NSSize(width: 18, height: 16)
        textView.autoresizingMask = [.width]; textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.textStorage?.setAttributedString(text)
        textView.setAccessibilityLabel("PDB Peek Help")
        scroll.documentView = textView
        let window = NSWindow(contentRect: scroll.bounds, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "PDB Peek Help"; window.contentView = scroll; window.isReleasedWhenClosed = false
        window.center(); window.makeKeyAndOrderFront(nil)
        help = window
    }
    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "PDB Peek", .applicationVersion: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"), NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "Copyright (c) 2026 Los Palmos LLC", .credits: NSAttributedString(string: "MIT licensed · No accounts · No analytics · No network permissions")])
    }
    /// Files on a drag that PDB Peek can read, by extension. Every supported format is accepted.
    static func supportedFiles(on pasteboard: NSPasteboard) -> [URL] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter(MoleculeParser.isSupportedFile)
    }
    @objc func showWelcome() {
        if let welcome { welcome.makeKeyAndOrderFront(nil); return }
        let side = DropBoxView.side
        let root = DropBoxView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        root.onOpen = { [weak self] in self?.openPanel() }
        root.onDrop = { [weak self] urls in urls.forEach { self?.openFile($0) } }
        root.acceptedFiles = { Self.supportedFiles(on: $0.draggingPasteboard) }
        // Minimal, transparent title bar: the traffic lights sit over the content, no title text.
        let window = NSWindow(contentRect: root.bounds, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.title = "PDB Peek"
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.contentView = root
        if let appearanceOverride { window.appearance = appearanceOverride }
        root.previewHover = UserDefaults.standard.bool(forKey: "PDBPeekDropHover")   // screenshot hook only
        window.isReleasedWhenClosed = false; window.center(); window.makeKeyAndOrderFront(nil)
        welcome = window
    }
    @objc func extensionHelp() {
        let alert = NSAlert()
        alert.messageText = "Enable PDB Peek in Quick Look"
        alert.informativeText = "On macOS 15 or later, open System Settings → General → Login Items & Extensions → Quick Look and enable PDB Peek. On older versions, search System Settings for Extensions.\n\nThen close and reopen the Finder preview. If another molecular preview extension handles the same file type, disable that extension. Keep PDB Peek in Applications; you can quit the app after installation."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    @objc func openPanel() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = MoleculeParser.extensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK { panel.urls.forEach { openFile($0) } }
    }
    @objc func openSample() {
        openBundledSample("1CRN", "pdb")
    }
    @objc func openEthanol() { openBundledSample("ethanol", "xyz") }
    /// Samples are read from the app bundle and are never added to Open Recent. The window is a normal viewer window,
    /// so Copy and Export as PNG work on it like on any other file.
    private func openBundledSample(_ name: String, _ ext: String) {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { NSSound.beep(); return }
        openFile(url, addToRecents: false)
    }
    func openFile(_ url: URL, addToRecents: Bool = true) {
        if addToRecents { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
        makeViewerWindow(title: url.lastPathComponent).load(url)
    }
    /// Opens an empty viewer window; the caller loads or shows a structure in it.
    func makeViewerWindow(title: String) -> MoleculeViewController {
        let viewer = MoleculeViewController()
        viewer.compactChrome = true   // app windows only; Quick Look keeps its own layout
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.collectionBehavior = [.fullScreenPrimary]
        window.title = title; window.contentViewController = viewer
        // The title bar takes the control bar's color so the two read as one compact header.
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true; window.backgroundColor = MoleculeViewController.barColor
        let barWidth = ceil(viewer.minimumBarWidth)
        window.contentMinSize = NSSize(width: max(520, barWidth), height: 440)
        window.setContentSize(NSSize(width: max(900, barWidth), height: 720))
        window.isReleasedWhenClosed = false
        let controller = NSWindowController(window: window)
        windows.removeAll { $0.window?.isVisible == false }
        windows.append(controller)
        // Release the viewer (and its SceneKit scene) as soon as its window closes.
        final class Token { var observer: NSObjectProtocol? }
        let token = Token()
        token.observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self, weak controller] _ in
            self?.windows.removeAll { $0 === controller }
            if let observer = token.observer { NotificationCenter.default.removeObserver(observer); token.observer = nil }
        }
        window.center(); controller.showWindow(nil)
        return viewer
    }
}
