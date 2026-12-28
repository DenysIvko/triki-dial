import AppKit
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = Controller()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var window: NSWindow?
    private let ready = trayImage("Ready", fallback: "dial.medium.fill")
    private let attention = trayImage("Attention", fallback: "exclamationmark.triangle.fill")

    private static func trayImage(_ name: String, fallback: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "ico"),
            let image = NSImage(contentsOf: url)
        else { return NSImage(systemSymbolName: fallback, accessibilityDescription: nil) }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = false
        return image
    }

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
        ProductAnalytics.shared.capture(.appOpened)
        model.options.start()
        model.start()
        if !UserDefaults.standard.bool(forKey: "welcomed") || ProductAnalytics.shared.needsConsent || CommandLine.arguments.contains("--settings") {
            settings()
            UserDefaults.standard.set(true, forKey: "welcomed")
        }
    }

    private func updateStatus() {
        item.button?.image = model.connected ? ready : attention
        item.button?.title = " Triki"
        let detail = model.connected ? "Connected · \(model.status) \(model.battery)" : model.connectionHint
        item.button?.toolTip = "Triki Dial · \(detail)"
        item.button?.setAccessibilityLabel("Triki Dial, \(detail)")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ name: String, _ selector: Selector?, _ key: String = "") {
            let entry = menu.addItem(withTitle: name, action: selector, keyEquivalent: key)
            entry.target = self
        }
        add(model.connected ? "\(model.status)  \(model.battery)" : model.connectionHint, nil)
        if !model.connected {
            add(model.paused ? "Connect" : "Reconnect now", #selector(reconnect))
        }
        menu.addItem(.separator())
        add("Edit wheel...", #selector(settings), ",")
        add(model.options.newer ? "Download update..." : "Check for updates...", #selector(update))
        if !model.paused { add("Disconnect", #selector(toggleConnection)) }
        menu.addItem(.separator())
        add("Quit Triki Dial", #selector(quit), "q")
    }

    @objc func settings() {
        ProductAnalytics.shared.capture(.settingsOpened)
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
        if let window { ProductAnalytics.shared.offerConsent(in: window) }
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
    @objc func reconnect() { model.reconnect() }
    @objc func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { model.radio.pause(true) }
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.run()
