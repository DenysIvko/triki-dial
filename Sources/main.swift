import AppKit
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Controller()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let appMenu = NSMenu()
        let main = NSMenu()
        main.addItem(withTitle: "Triki Dial", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(
            withTitle: "Quit Triki Dial", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        for (name, key, selector) in [
            ("Cut", "x", "cut:"), ("Copy", "c", "copy:"), ("Paste", "v", "paste:"),
            ("Select All", "a", "selectAll:"), ("Undo", "z", "undo:"),
        ] {
            edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
        }
        NSApp.mainMenu = main
        menu.delegate = self
        item.menu = menu
        model.statusChanged = { [weak self] in self?.updateStatus() }
        updateStatus()
        model.options.start()
        model.start()
        if !UserDefaults.standard.bool(forKey: "welcomed") || CommandLine.arguments.contains("--settings") {
            settings()
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
    }

    private func updateStatus() {
        let image = NSImage(
            systemSymbolName: model.connected ? "dial.medium.fill" : "dial.medium",
            accessibilityDescription: "Triki Dial")
        image?.isTemplate = true
        item.button?.image = image
        item.button?.title = " Triki"
        item.button?.toolTip = "Triki Dial · \(model.status) \(model.battery)"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ name: String, _ selector: Selector?, _ key: String = "") {
            let entry = menu.addItem(withTitle: name, action: selector, keyEquivalent: key)
            entry.target = self
        }
        add("\(model.status)  \(model.battery)", nil)
        menu.addItem(.separator())
        add("Edit wheel...", #selector(settings), ",")
        add(model.options.newer ? "Download update..." : "Check for updates...", #selector(update))
        if !model.paused && !model.connected { add("Reconnect now", #selector(reconnect)) }
        add(model.paused ? "Connect" : "Disconnect", #selector(toggleConnection))
        menu.addItem(.separator())
        add("Quit Triki Dial", #selector(quit), "q")
    }

    @objc func settings() {
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 850, height: 606),
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Triki Dial"
            w.appearance = NSAppearance(named: .darkAqua)
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.center()
            window = w
            model.settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings()
        return true
    }

    @objc func update() {
        if model.options.newer {
            model.options.download()
        } else {
            settings()
            model.options.check()
        }
    }
    @objc func toggleConnection() { model.togglePause() }
    @objc func reconnect() { model.radio.pause(false) }
    @objc func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { model.radio.pause(true) }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.run()
