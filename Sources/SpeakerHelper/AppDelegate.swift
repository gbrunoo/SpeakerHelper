import AppKit
import ServiceManagement
import SpeakerHelperCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private(set) var cfg = Config(text: nil)
    private var statusItem: NSStatusItem?
    private var overlay: Overlay?
    private var opening = false
    private var settingsController: SettingsWindowController?
    private let setupWindow = SetupWindow()
    private var toldScreen = false
    lazy var store = SettingsStore(app: self)

    func applicationDidFinishLaunching(_ n: Notification) {
        cfg = loadConfig()
        installMainMenu()
        applyMenuBarIcon()
        registerHotkeys()
        Log.info("ready: \(cfg.string("hotkey", "draw")) draws, \(cfg.string("hotkey", "quit")) quits, config \(Paths.config.path)")
        if CommandLine.arguments.contains("--selftest") { SelfTest.run(app: self) }
        if CommandLine.arguments.contains("--settings") { openSettings() }
        showSetupIfNeeded()
    }

    /// Opening the app again (Finder, Dock) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    // MARK: hotkeys and menu bar

    func registerHotkeys() {
        let (valid, errors) = Hotkey.build([("draw", cfg.string("hotkey", "draw")), ("quit", cfg.string("hotkey", "quit"))])
        errors.forEach { Log.warn($0) }
        let actions: [String: () -> Void] = ["draw": { [weak self] in self?.toggle() }, "quit": { NSApp.terminate(nil) }]
        HotkeyCenter.shared.register(valid.map { ($0.0, $0.1, actions[$0.0]!) }).forEach { Log.warn($0) }
    }

    func pauseHotkeys(_ paused: Bool) {
        if paused { HotkeyCenter.shared.unregisterAll() } else { registerHotkeys() }
    }

    var drawLabel: String { (try? Hotkey(parsing: cfg.string("hotkey", "draw")).pretty) ?? cfg.string("hotkey", "draw") }

    func applyMenuBarIcon() {
        if cfg.bool("behavior", "tray_icon") {
            NSApp.setActivationPolicy(.accessory)
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.image = Icons.menuBar()
                let menu = NSMenu()
                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
            statusItem?.button?.toolTip = "SpeakerHelper: \(drawLabel) to draw"
        } else {
            if let s = statusItem { NSStatusBar.system.removeStatusItem(s) }
            statusItem = nil
            NSApp.setActivationPolicy(.regular) // so you can see it runs; click the Dock icon for Settings
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(item("Draw (\(drawLabel))", #selector(menuDraw)))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        let login = item("Start at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Quit SpeakerHelper", #selector(NSApplication.terminate(_:)), target: NSApp))
    }

    private func item(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = target ?? self
        return i
    }

    /// Hidden main menu: gives Cmd+C / Cmd+V / Cmd+, to the Settings window.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(item("Settings…", #selector(openSettings), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Quit SpeakerHelper", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        for (t, a, k) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: t, action: Selector(a), keyEquivalent: k))
        }
        editItem.submenu = edit
        main.addItem(editItem)
        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.mainMenu = main
    }

    @objc func menuDraw() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.toggle() } } // let the menu close
    @objc func openConfigFile() {
        // your default text editor
        try? Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-t", Paths.ensureConfig().path])
    }
    @objc func openLog() { NSWorkspace.shared.open(Paths.log) }
    @objc func toggleLogin() { setLogin(SMAppService.mainApp.status != .enabled) }

    @discardableResult
    func setLogin(_ on: Bool) -> Bool {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.warn("start at login: \(error)")
        }
        return SMAppService.mainApp.status == .enabled
    }

    // MARK: draw mode

    func toggle() {
        if let o = overlay { o.close(); return }
        guard !opening else { return }
        opening = true
        cfg = loadConfig() // settings apply on every open
        let all = cfg.string("behavior", "monitor") == "all"
        Task { @MainActor in
            let shot = await Capture.take(allScreens: all)
            self.opening = false
            self.present(shot)
        }
    }

    func present(_ shot: Shot) {
        if !shot.problem.isEmpty {
            Log.warn(shot.problem)
            if !toldScreen { // once per run: explain and offer the permission
                toldScreen = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    self?.overlay?.close()
                    self?.openSetup()
                }
            }
        }
        let o = Overlay(cfg: cfg, shot: shot)
        o.onClose = { [weak self] in self?.overlay = nil }
        o.onExport = { [weak self] in self?.export($0) }
        overlay = o
        o.show()
    }

    var lastExport: CGImage? // read by the self-test

    func export(_ o: Overlay) {
        guard let img = o.renderExport(), let png = Export.png(img) else {
            o.showHud("Could not render the image (see the log)", force: true)
            return
        }
        lastExport = img
        var done: [String] = []
        if o.model.cfg.bool("export", "copy_to_clipboard") { done.append(Clipboard.copy(png: png) ? "Copied" : "Clipboard failed") }
        let folder = o.model.cfg.string("export", "save_folder")
        if !folder.isEmpty {
            let dir = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath, isDirectory: true)
            let file = dir.appendingPathComponent(Export.fileName(o.model.cfg.string("export", "filename")))
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try png.write(to: file)
                done.append("Saved \(file.lastPathComponent)")
            } catch {
                Log.warn("save failed: \(error)")
                done.append("Save failed: \(error.localizedDescription)")
            }
        }
        o.doFlash()
        if o.model.cfg.bool("export", "exit_after_save") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { o.close() }
        } else {
            o.showHud(done.isEmpty ? "Nothing to do (export is off in Settings)" : done.joined(separator: "  •  "), force: true)
        }
    }

    var currentOverlay: Overlay? { overlay }

    // MARK: settings

    @objc func openSettings() {
        if settingsController == nil { settingsController = SettingsWindowController(store: store) }
        settingsController?.show()
    }

    @objc func openKeys() {
        if settingsController == nil { settingsController = SettingsWindowController(store: store) }
        settingsController?.show(pane: "keys")
    }

    // MARK: first-launch setup

    static let setupDoneKey = "SetupDone"

    /// Shown on first launch, from Settings > General, and when draw mode cannot see the screen.
    @objc func openSetup() {
        setupWindow.show(store: store) {
            UserDefaults.standard.set(true, forKey: AppDelegate.setupDoneKey)
        }
    }

    private func showSetupIfNeeded() {
        let args = CommandLine.arguments
        guard !args.contains("--selftest") else { return }
        // first launch, or back from "Relaunch" in the setup
        if args.contains("--after-setup") || !UserDefaults.standard.bool(forKey: AppDelegate.setupDoneKey) {
            openSetup()
        }
    }

    /// Called by the Settings store after each change.
    func settingsChanged(old: Config, new: Config) {
        cfg = new
        if old.string("hotkey", "draw") != new.string("hotkey", "draw") || old.string("hotkey", "quit") != new.string("hotkey", "quit") {
            registerHotkeys()
        }
        applyMenuBarIcon()
    }

    var settingsForTests: SettingsWindowController? { settingsController }
    var setupForTests: NSWindow? { setupWindow.nsWindow }
}
