import AppKit
import Carbon.HIToolbox
import SpeakerHelperCore

// MARK: - files and log

enum Paths {
    static let support: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpeakerHelper", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let config = support.appendingPathComponent("config.toml")
    static let backup = support.appendingPathComponent("config.backup.toml")
    static let log: URL = {
        let u = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/SpeakerHelper", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u.appendingPathComponent("speakerhelper.log")
    }()
    /// Default config shipped inside the app bundle.
    static var bundledConfig: URL? { Bundle.main.url(forResource: "config", withExtension: "toml") }

    /// Create config.toml from the bundled default the first time.
    static func ensureConfig() -> URL {
        if !FileManager.default.fileExists(atPath: config.path), let src = bundledConfig {
            try? FileManager.default.copyItem(at: src, to: config)
        }
        return config
    }
}

enum Log {
    static func write(_ level: String, _ msg: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(level) \(msg)\n"
        FileHandle.standardError.write(line.data(using: .utf8)!)
        guard let data = line.data(using: .utf8) else { return }
        if let h = try? FileHandle(forWritingTo: Paths.log) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: Paths.log)
        }
    }
    static func info(_ m: String) { write("INFO", m) }
    static func warn(_ m: String) { write("WARN", m) }
}

func loadConfig() -> Config {
    let c = Config.load(path: Paths.ensureConfig().path)
    c.errors.forEach { Log.warn("config: \($0)") }
    return c
}

// MARK: - global hotkeys (Carbon)
// RegisterEventHotKey is the system hotkey API: no Accessibility or Input
// Monitoring permission, and the key does not reach the app in front.

final class HotkeyCenter {
    static let shared = HotkeyCenter()
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    func register(_ bindings: [(String, Hotkey, () -> Void)]) -> [String] {
        unregisterAll()
        installHandler()
        var errors: [String] = []
        for (i, (name, hk, action)) in bindings.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5348_4b59), id: UInt32(i + 1)) // 'SHKY'
            let status = RegisterEventHotKey(hk.keyCode, hk.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
                actions[UInt32(i + 1)] = action
            } else {
                errors.append("hotkey \(name) = \(hk.spec) is already used by another app (error \(status)); change it in Settings")
            }
        }
        return errors
    }

    func unregisterAll() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        actions = [:]
    }

    fileprivate func fire(_ id: UInt32) {
        guard let a = actions[id] else { return }
        DispatchQueue.main.async(execute: a)
    }

    private func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            HotkeyCenter.shared.fire(hk.id)
            return noErr
        }, 1, &type, nil, nil)
    }
}

// MARK: - clipboard

enum Clipboard {
    static func copy(png: Data) -> Bool {
        let pb = NSPasteboard.general
        pb.clearContents()
        var ok = pb.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { ok = pb.setData(tiff, forType: .tiff) || ok }
        return ok
    }
}

// MARK: - icons

enum Icons {
    /// Menu bar template: pointer bubble with a pen stroke cut out.
    static func menuBar() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let s = r.width
            let cx = s * 0.42, cy = s * 0.42, rad = s * 0.36
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.move(to: CGPoint(x: s * 0.96, y: s * 0.96))
            ctx.addLine(to: CGPoint(x: cx + rad * 0.2, y: cy + rad))
            ctx.addLine(to: CGPoint(x: cx + rad, y: cy + rad * 0.2))
            ctx.closePath()
            ctx.fillPath()
            ctx.fillEllipse(in: CGRect(x: cx - rad, y: cy - rad, width: 2 * rad, height: 2 * rad))
            ctx.setBlendMode(.clear)
            ctx.setLineWidth(s * 0.09)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addLines(between: [CGPoint(x: cx - rad * 0.55, y: cy + rad * 0.25), CGPoint(x: cx - rad * 0.15, y: cy - rad * 0.2),
                                   CGPoint(x: cx + rad * 0.15, y: cy + rad * 0.1), CGPoint(x: cx + rad * 0.55, y: cy - rad * 0.35)])
            ctx.strokePath()
            return true
        }
        img.isTemplate = true
        return img
    }
}
