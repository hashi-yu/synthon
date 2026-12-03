import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildMenu()

        let contentRect = NSRect(x: 0, y: 0, width: 1280, height: 820)
        let window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Synthon"
        window.minSize = NSSize(width: 900, height: 600)
        window.isReleasedWhenClosed = false
        window.center()

        let canvas = CanvasNSView(frame: contentRect)
        canvas.autoresizingMask = [.width, .height]
        window.contentView = canvas
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        self.window = window

        if CommandLine.arguments.contains("--demo") {
            canvas.loadDemo(nil)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "Synthon")
        appMenu.addItem(withTitle: "About Synthon", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Synthon", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        let export = NSMenuItem(
            title: "Export SVG…",
            action: #selector(CanvasNSView.exportSVG(_:)),
            keyEquivalent: "s"
        )
        export.target = nil
        fileMenu.addItem(export)
        fileMenu.addItem(.separator())
        let demo = NSMenuItem(
            title: "Load Demo Scheme",
            action: #selector(CanvasNSView.loadDemo(_:)),
            keyEquivalent: "d"
        )
        demo.target = nil
        fileMenu.addItem(demo)
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        let undo = NSMenuItem(title: "Undo", action: #selector(CanvasNSView.undo(_:)), keyEquivalent: "z")
        undo.target = nil
        editMenu.addItem(undo)
        let redo = NSMenuItem(title: "Redo", action: #selector(CanvasNSView.redo(_:)), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        redo.target = nil
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        let copy = NSMenuItem(title: "Copy", action: #selector(CanvasNSView.copy(_:)), keyEquivalent: "c")
        copy.target = nil
        editMenu.addItem(copy)
        editItem.submenu = editMenu

        let viewItem = NSMenuItem()
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        let diff = NSMenuItem(title: "Toggle Reaction Diff", action: #selector(CanvasNSView.toggleDiff(_:)), keyEquivalent: "")
        diff.target = nil
        viewMenu.addItem(diff)
        let cheat = NSMenuItem(title: "Show Cheat Sheet", action: #selector(CanvasNSView.toggleCheatSheet(_:)), keyEquivalent: "")
        cheat.target = nil
        viewMenu.addItem(cheat)
        viewItem.submenu = viewMenu

        NSApp.mainMenu = mainMenu
    }
}
