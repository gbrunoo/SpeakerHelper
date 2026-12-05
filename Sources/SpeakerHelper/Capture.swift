import AppKit
import ScreenCaptureKit

/// The frozen screen: one display (or all) at full physical resolution.
struct Shot {
    let frame: NSRect          // Cocoa coordinates, points
    let scale: Double          // pixels per point
    let image: CGImage?        // nil = no permission / failed
    let problem: String
}

enum Capture {
    static let help = "SpeakerHelper cannot see the screen. Open System Settings > Privacy & Security > "
        + "Screen & System Audio Recording, turn on SpeakerHelper, then quit and reopen it."

    static func displayID(_ s: NSScreen) -> CGDirectDisplayID {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    static func screenUnderMouse() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private static var askedThisRun = false

    /// Asks macOS at most once per run; later calls only check, so the system
    /// prompt does not come back on every draw.
    static func hasPermission(ask: Bool) -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if ask && !askedThisRun {
            askedThisRun = true
            CGRequestScreenCaptureAccess()
        }
        return false
    }

    static func take(allScreens: Bool) async -> Shot {
        let screens = allScreens && NSScreen.screens.count > 1 ? NSScreen.screens : [screenUnderMouse()]
        let frame = screens.map(\.frame).reduce(screens[0].frame) { $0.union($1) }
        let scale = screens.map(\.backingScaleFactor).max() ?? 2
        guard hasPermission(ask: true) else { return Shot(frame: frame, scale: scale, image: nil, problem: help) }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            var parts: [(NSScreen, CGImage)] = []
            for s in screens {
                guard let d = content.displays.first(where: { $0.displayID == displayID(s) }) else { continue }
                let filter = SCContentFilter(display: d, excludingWindows: [])
                let conf = SCStreamConfiguration()
                conf.width = Int(s.frame.width * s.backingScaleFactor)
                conf.height = Int(s.frame.height * s.backingScaleFactor)
                conf.showsCursor = false
                conf.captureResolution = .best
                parts.append((s, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: conf)))
            }
            guard !parts.isEmpty else { return Shot(frame: frame, scale: scale, image: nil, problem: help) }
            if parts.count == 1 { return Shot(frame: frame, scale: scale, image: parts[0].1, problem: "") }
            // monitor = "all": paste every display at its place
            let W = Int(frame.width * scale), H = Int(frame.height * scale)
            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return Shot(frame: frame, scale: scale, image: parts[0].1, problem: "")
            }
            for (s, img) in parts {
                ctx.draw(img, in: CGRect(x: (s.frame.minX - frame.minX) * scale, y: (s.frame.minY - frame.minY) * scale,
                                         width: s.frame.width * scale, height: s.frame.height * scale))
            }
            return Shot(frame: frame, scale: scale, image: ctx.makeImage(), problem: "")
        } catch {
            Log.warn("screen capture failed: \(error)")
            return Shot(frame: frame, scale: scale, image: nil, problem: help)
        }
    }
}
