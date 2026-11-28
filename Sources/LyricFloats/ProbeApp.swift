import AppKit
import Combine
import Darwin
import SwiftUI

@main
@MainActor
enum ProbeEntry {
    static func main() {
        if CommandLine.arguments.contains("--playback-helper") {
            PlaybackHelper.run()
            return
        }

        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegate = ProbeAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class ProbeAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let model = ProbeModel(demo: CommandLine.arguments.contains("--demo"))
    private let showsDiagnostics = CommandLine.arguments.contains("--diagnostics")
    private var statusItem: NSStatusItem?
    private var languageObservation: AnyCancellable?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        languageObservation = model.$interfaceLanguage.sink { [weak self] language in
            self?.configureMainMenu(language: language)
        }
        showSettings()
        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func showSettings() {
        if NSApp.activationPolicy() != .regular, !NSApp.setActivationPolicy(.regular) {
            NSLog("LyricFloats: macOS declined regular activation policy")
        }
        let window = self.window ?? makeWindow()
        self.window = window
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func closeSettings() { window?.performClose(nil) }
    @objc private func minimizeSettings() { window?.performMiniaturize(nil) }
    @objc private func toggleLyrics() { model.togglePreview() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func makeWindow() -> NSWindow {
        let title = showsDiagnostics ? "LyricFloats Diagnostics" : "LyricFloats"
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: Group {
            if showsDiagnostics {
                DiagnosticsView(model: model)
            } else {
                MainSettingsView(model: model)
            }
        })
        window.title = title
        window.toolbar = NSToolbar(identifier: "LyricFloats.SettingsToolbar")
        window.toolbarStyle = .unified
        window.contentMinSize = showsDiagnostics ? NSSize(width: 660, height: 560) : NSSize(width: 520, height: 440)
        window.setContentSize(showsDiagnostics ? NSSize(width: 770, height: 780) : NSSize(width: 610, height: 595))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "LyricFloats")
        image?.isTemplate = true
        item.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        menuNeedsUpdate(menu)
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let language = model.interfaceLanguage
        menu.removeAllItems()
        addItem(language.text("Settings…"), action: #selector(showSettings), to: menu)
        let lyricsTitle = model.previewVisible ? "Hide Desktop Lyrics" : "Show Desktop Lyrics"
        addItem(language.text(lyricsTitle), action: #selector(toggleLyrics), to: menu)
        menu.addItem(.separator())
        addItem(language.text("Quit LyricFloats"), action: #selector(quit), to: menu)
    }

    private func configureMainMenu(language: InterfaceLanguage) {
        let main = NSMenu()
        let appMenu = addSubmenu("LyricFloats", to: main)
        addItem(language.text("Settings…"), action: #selector(showSettings), key: ",", to: appMenu)
        appMenu.addItem(.separator())
        addItem(language.text("Quit LyricFloats"), action: #selector(quit), key: "q", to: appMenu)

        let edit = addSubmenu(language.text("Edit"), to: main)
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
                                     ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: language.text(title), action: NSSelectorFromString(action), keyEquivalent: key)
        }

        let windows = addSubmenu(language.text("Window"), to: main)
        addItem(language.text("Minimize"), action: #selector(minimizeSettings), key: "m", to: windows)
        addItem(language.text("Close Window"), action: #selector(closeSettings), key: "w", to: windows)
        NSApp.mainMenu = main
        NSApp.windowsMenu = windows
    }

    private func addSubmenu(_ title: String, to menu: NSMenu) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        item.submenu = submenu
        menu.addItem(item)
        return submenu
    }

    private func addItem(_ title: String, action: Selector, key: String = "", to menu: NSMenu) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
    }
}
