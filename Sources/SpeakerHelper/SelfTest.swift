import AppKit
import SpeakerHelperCore

/// `SpeakerHelper --selftest [out-folder]`: opens draw mode on a fake grey 2x screen
/// (800x500 points), drives the real overlay view with synthetic NSEvents,
/// exports, checks the pixels, opens Settings, then quits (exit 0 = pass).
/// The clipboard is not touched. Shows a window for a few seconds.
enum SelfTest {
    static func run(app: AppDelegate) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            var failures: [String] = []
            func check(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
            let args = CommandLine.arguments
            let out = args.firstIndex(of: "--selftest").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }

            // fake 2x screen at the main display's top-left
            let main = NSScreen.screens[0].frame
            let frame = NSRect(x: main.minX, y: main.maxY - 500, width: 800, height: 500)
            guard let ctx = Export.rgbaContext(width: 1600, height: 1000) else { exit(2) }
            ctx.setFillColor(RGB(r: 32, g: 32, b: 32).cg())
            ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
            var text = (try? String(contentsOf: Paths.bundledConfig!, encoding: .utf8)) ?? ""
            text = TOML.setValue(text, section: "export", key: "copy_to_clipboard", value: .bool(false))
            text = TOML.setValue(text, section: "export", key: "save_folder", value: .string(""))
            text = TOML.setValue(text, section: "export", key: "exit_after_save", value: .bool(false))
            let cfg = Config(text: text)
            let saved = app.cfg
            let o = Overlay(cfg: cfg, shot: Shot(frame: frame, scale: 2, image: ctx.makeImage(), problem: ""))
            o.onExport = { app.export($0) }
            var closed = false
            o.onClose = { closed = true }
            o.show()
            _ = saved

            let h = o.contentHeight
            let win = o.windowNumber
            func mouse(_ t: NSEvent.EventType, _ p: CGPoint, _ f: NSEvent.ModifierFlags = []) {
                let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: p.x, y: h - p.y), modifierFlags: f, timestamp: 0,
                                           windowNumber: win, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                o.send(e)
            }
            func drag(_ a: CGPoint, _ b: CGPoint, _ f: NSEvent.ModifierFlags = [], steps: Int = 8) {
                mouse(.leftMouseDown, a, f)
                for i in 1...steps {
                    let t = Double(i) / Double(steps)
                    mouse(.leftMouseDragged, CGPoint(x: (a.x + (b.x - a.x) * t).rounded(), y: (a.y + (b.y - a.y) * t).rounded()), f)
                }
                mouse(.leftMouseUp, b, f)
            }
            func key(_ chars: String, _ code: UInt16, _ f: NSEvent.ModifierFlags = []) {
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: win,
                                         context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                         isARepeat: false, keyCode: code)!
                o.send(e)
            }
            func keyUp(_ code: UInt16) {
                o.send(NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: win,
                                        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!)
            }

            drag(CGPoint(x: 40, y: 60), CGPoint(x: 300, y: 80))                    // pen
            drag(CGPoint(x: 40, y: 120), CGPoint(x: 300, y: 120), .shift)          // line
            drag(CGPoint(x: 40, y: 160), CGPoint(x: 300, y: 240), [.control, .shift]) // arrow
            key("b", 11)
            drag(CGPoint(x: 400, y: 40), CGPoint(x: 600, y: 140), .control)        // rectangle
            drag(CGPoint(x: 620, y: 40), CGPoint(x: 700, y: 100), .command)        // Cmd works like Ctrl
            key("\t", 48)
            drag(CGPoint(x: 400, y: 200), CGPoint(x: 600, y: 300))                 // ellipse with Tab held
            keyUp(48)
            check(o.model.shapes.map(\.kindName) == ["stroke", "line", "arrow", "rect", "rect", "ellipse"],
                  "tools: \(o.model.shapes.map(\.kindName))")
            if case .line(let a) = o.model.shapes[safe: 2] { check(Geometry.arrow(a).head[0] == CGPoint(x: 40, y: 160), "arrow head at click") }

            key("s", 1)
            for x in [100.0, 160, 220] { mouse(.leftMouseDown, CGPoint(x: x, y: 330)); mouse(.leftMouseUp, CGPoint(x: x, y: 330)) }
            key("z", 6, .control)                                                   // undo bubble 3
            mouse(.leftMouseDown, CGPoint(x: 220, y: 380)); mouse(.leftMouseUp, CGPoint(x: 220, y: 380))
            drag(CGPoint(x: 300, y: 420), CGPoint(x: 380, y: 360))                 // teardrop, tip at the click
            drag(CGPoint(x: 450, y: 420), CGPoint(x: 452, y: 421))                 // tiny drag = round bubble
            let steps = o.model.shapes.compactMap(\.step)
            check(steps.map(\.number) == [1, 2, 3, 4, 5], "step numbers \(steps.map(\.number))")
            check(steps.count == 5 && steps[3].tip == CGPoint(x: 300, y: 420) && steps[3].center == CGPoint(x: 380, y: 360), "teardrop")
            check(steps.count == 5 && steps[4].tip == nil && steps[4].center == CGPoint(x: 450, y: 420), "round bubble")
            key("s", 1)

            o.model.mouse = CGPoint(x: 500, y: 400)
            key("r", 15)
            key("t", 17)
            key("H", 4, .shift)
            key("i", 34)
            key("\r", 36)
            key("x", 7)
            key("\u{7f}", 51)
            check(o.model.editing?.text == "Hi\n", "typing: \(o.model.editing?.text ?? "nil")")
            key("\u{1b}", 53)                                                       // ends the text only
            check(o.model.editing == nil && !closed, "esc ends text")
            if case .text(let t) = o.model.shapes.last { check(t.text == "Hi", "text shape") } else { check(false, "text shape") }

            key("s", 1, .command)                                                   // export
            if let img = app.lastExport {
                check(img.width == 1600 && img.height == 1000, "export size \(img.width)x\(img.height)")
                func px(_ x: Double, _ y: Double) -> RGB { Export.pixel(img, Int((x * 2).rounded()), Int((y * 2).rounded())) }
                func near(_ a: RGB, _ b: RGB) -> Bool { abs(Int(a.r) - Int(b.r)) < 8 && abs(Int(a.g) - Int(b.g)) < 8 && abs(Int(a.b) - Int(b.b)) < 8 }
                let blue = cfg.colorKey("b")!, red = cfg.color("pen", "color")
                check(near(px(500, 40), blue), "rectangle edge \(px(500, 40).hex)")
                check(near(px(500, 90), RGB(r: 32, g: 32, b: 32)), "inside rectangle")
                check(near(px(170, 120), red), "line \(px(170, 120).hex)")
                check(near(px(220 - 22 * 0.8, 380), blue), "bubble body \(px(220 - 17.6, 380).hex)")
                check(near(px(5, 490), RGB(r: 32, g: 32, b: 32)), "empty area")
                if let out, let png = Export.png(img) { try? png.write(to: URL(fileURLWithPath: out).appendingPathComponent("export.png")) }
            } else {
                check(false, "no export")
            }
            let n = o.model.shapes.count
            key("e", 14)
            check(o.model.shapes.isEmpty, "erase")
            key("z", 6, .command)
            check(o.model.shapes.count == n, "undo erase")
            key("\u{1b}", 53)
            check(closed, "esc closes")

            // Settings: every pane opens; the window title follows the pane. Then the setup window.
            let lastPane = UserDefaults.standard.string(forKey: SettingsWindowController.lastPaneKey)
            app.openSettings()
            func snap(_ w: NSWindow?, _ name: String) {
                guard let out, let v = w?.contentView?.superview ?? w?.contentView,
                      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
            }
            var titles: [String] = []
            func pane(_ i: Int) {
                guard let s = app.settingsForTests else { check(false, "no settings window"); return finish() }
                if i == s.paneCount {
                    check(titles == ["General", "Keys", "Pen", "Text & Steps", "Copy", "Advanced", "About"], "pane titles \(titles)")
                    check(s.window?.styleMask.contains(.miniaturizable) == false && s.window?.styleMask.contains(.resizable) == false,
                          "only the close button")
                    s.window?.close()
                    UserDefaults.standard.set(lastPane, forKey: SettingsWindowController.lastPaneKey)
                    app.openSetup()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        check(app.setupForTests?.isVisible == true, "setup window")
                        snap(app.setupForTests, "setup.png")
                        app.setupForTests?.close()
                        finish()
                    }
                    return
                }
                s.select(i)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    titles.append(s.window?.title ?? "")
                    snap(s.window, "settings-\(i + 1).png")
                    pane(i + 1)
                }
            }
            func finish() {
                if failures.isEmpty { print("SELFTEST PASS") } else { print("SELFTEST FAIL\n- " + failures.joined(separator: "\n- ")) }
                exit(failures.isEmpty ? 0 : 1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { pane(0) }
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
