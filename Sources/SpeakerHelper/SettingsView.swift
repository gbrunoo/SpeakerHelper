import AppKit
import ServiceManagement
import SpeakerHelperCore
import SwiftUI

// Settings window following the macOS conventions:
// toolbar tabs with icon + label, the window title follows the pane, the last
// pane comes back, only the close button is enabled, Esc and ⌘. close it, and
// every change applies at once (no Save / Cancel).

/// Reads and writes config.toml. Every change is written at once, keeping the
/// file's comments; draw mode uses it the next time it opens.
final class SettingsStore: ObservableObject {
    @Published private(set) var cfg: Config
    @Published var errors: [String] = []
    @Published var login = false
    weak var app: AppDelegate?

    init(app: AppDelegate) {
        self.app = app
        cfg = loadConfig()
        errors = cfg.errors
        login = SMAppService.mainApp.status == .enabled
    }

    func reload() {
        cfg = loadConfig()
        errors = cfg.errors
        login = SMAppService.mainApp.status == .enabled
    }

    func set(_ section: String, _ key: String, _ value: TomlValue) {
        let url = Paths.ensureConfig()
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        do {
            try TOML.setValue(text, section: section, key: key, value: value).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errors = ["Could not save: \(error.localizedDescription)"]
            return
        }
        let old = cfg
        cfg = loadConfig()
        errors = cfg.errors
        app?.settingsChanged(old: old, new: cfg)
    }

    func resetToDefaults() {
        let alert = NSAlert()
        alert.messageText = "Reset all settings to their defaults?"
        alert.informativeText = "Your current config.toml is kept as config.backup.toml in the same folder."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].hasDestructiveAction = true
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn, let src = Paths.bundledConfig else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: Paths.backup)
        try? fm.copyItem(at: Paths.config, to: Paths.backup)
        try? fm.removeItem(at: Paths.config)
        try? fm.copyItem(at: src, to: Paths.config)
        let old = cfg
        reload()
        app?.settingsChanged(old: old, new: cfg)
    }

    // MARK: bindings

    func bool(_ s: String, _ k: String) -> Binding<Bool> {
        Binding(get: { self.cfg.bool(s, k) }, set: { self.set(s, k, .bool($0)) })
    }

    func number(_ s: String, _ k: String, integer: Bool = true) -> Binding<Double> {
        Binding(get: { self.cfg.double(s, k) },
                set: { self.set(s, k, integer ? .int(Int($0.rounded())) : .double(($0 * 100).rounded() / 100)) })
    }

    func string(_ s: String, _ k: String) -> Binding<String> {
        Binding(get: { self.cfg.string(s, k) }, set: { self.set(s, k, .string($0)) })
    }

    func int(_ s: String, _ k: String) -> Binding<Int> {
        Binding(get: { self.cfg.int(s, k) }, set: { self.set(s, k, .int($0)) })
    }

    func color(_ s: String, _ k: String) -> Binding<Color> {
        Binding(get: { Color(self.cfg.color(s, k)) }, set: { self.set(s, k, .string(RGB($0).hex)) })
    }

    func colorKey(_ letter: String) -> Binding<Color> {
        Binding(get: { Color(self.cfg.colorKey(letter) ?? .black) }, set: { self.set("colors", letter, .string(RGB($0).hex)) })
    }
}

extension Color {
    init(_ c: RGB) { self.init(.sRGB, red: Double(c.r) / 255, green: Double(c.g) / 255, blue: Double(c.b) / 255) }
}

extension RGB {
    init(_ c: Color) {
        let n = NSColor(c).usingColorSpace(.sRGB) ?? .black
        self.init(r: UInt8((n.redComponent * 255).rounded()), g: UInt8((n.greenComponent * 255).rounded()),
                  b: UInt8((n.blueComponent * 255).rounded()))
    }
}

// MARK: - reusable rows

private let fonts = ["Helvetica Neue", "SF Pro", "Helvetica", "Avenir Next", "Arial", "Futura", "Gill Sans", "Menlo",
                     "Marker Felt", "Chalkboard SE", "Noteworthy"]

/// Title with an optional secondary description under it (HIG: small, secondary colour).
struct RowLabel: View {
    let title: String
    var detail: String? = nil
    init(_ title: String, _ detail: String? = nil) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct NumberRow: View {
    @ObservedObject var store: SettingsStore
    let title: String, section: String, key: String
    var range: ClosedRange<Double>
    var step: Double = 1
    var unit = "pt"
    var integer = true

    var body: some View {
        let b = store.number(section, key, integer: integer)
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: b, format: .number.precision(.fractionLength(0...(integer ? 0 : 1))))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 56)
                Stepper(title, value: b, in: range, step: step).labelsHidden()
                Text(unit).foregroundStyle(.secondary).frame(width: 18, alignment: .leading)
            }
        }
    }
}

struct SliderRow: View {
    @ObservedObject var store: SettingsStore
    let title: String
    var detail: String? = nil
    let section: String, key: String
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String = { v in v == v.rounded() ? String(Int(v)) : String(format: "%.2g", v) }
    var integer = false
    var low: String? = nil, high: String? = nil

    var body: some View {
        let b = store.number(section, key, integer: integer)
        LabeledContent {
            HStack(spacing: 8) {
                Slider(value: b, in: range, step: step) { Text(title) } minimumValueLabel: {
                    Text(low ?? "").font(.caption).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text(high ?? "").font(.caption).foregroundStyle(.secondary)
                }
                .labelsHidden()
                .frame(width: 190)
                Text(format(b.wrappedValue)).monospacedDigit().foregroundStyle(.secondary).frame(width: 38, alignment: .trailing)
            }
        } label: { RowLabel(title, detail) }
    }
}

struct FontPicker: View {
    @ObservedObject var store: SettingsStore
    let title: String, section: String, key: String
    var body: some View {
        let cur = store.cfg.string(section, key)
        Picker(title, selection: store.string(section, key)) {
            ForEach(fonts.contains(cur) ? fonts : fonts + [cur], id: \.self) { Text($0).font(.custom($0, size: 13)).tag($0) }
        }
    }
}

// MARK: - panes

struct GeneralPane: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions = Permissions.shared

    var body: some View {
        Form {
            Section("Keyboard Shortcuts") {
                LabeledContent { ShortcutRecorder(store: store, key: "draw") } label: {
                    RowLabel("Draw on screen", "Press again, or Esc, to stop drawing.")
                }
                LabeledContent("Quit SpeakerHelper") { ShortcutRecorder(store: store, key: "quit") }
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { store.login }, set: { store.login = store.app?.setLogin($0) ?? false }))
                Toggle(isOn: store.bool("behavior", "tray_icon")) { RowLabel("Show in menu bar", "When off, SpeakerHelper shows in the Dock.") }
            } header: { Text("Startup") }
            Section("Permissions") {
                LabeledContent {
                    if permissions.screenGranted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Set Up…") { store.app?.openSetup() }
                    }
                } label: { RowLabel("Screen Recording", "Needed to freeze the screen you draw on.") }
            }
            ErrorsSection(store: store)
        }
        .formStyle(.grouped)
        .onAppear { permissions.startWatching() }
        .onDisappear { permissions.stopWatching() }
    }
}

struct PenPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Pen") {
                ColorPicker("Color", selection: store.color("pen", "color"), supportsOpacity: false)
                NumberRow(store: store, title: "Width", section: "pen", key: "width", range: 1...200)
                SliderRow(store: store, title: "Smoothing", detail: "Rounds the line when you let go.", section: "pen",
                          key: "smoothing", range: 0...6, step: 1, integer: true, low: "Off", high: "Max")
                SliderRow(store: store, title: "Stabilizer", detail: "Steadies the hand while you draw; the pen lags a little.",
                          section: "pen", key: "stabilizer", range: 0...20, step: 1, integer: true, low: "Off", high: "Max")
            }
            Section {
                LabeledContent {
                    HStack(spacing: 14) {
                        ForEach(store.cfg.colorList.map(\.0), id: \.self) { letter in
                            VStack(spacing: 4) {
                                ColorPicker(letter.uppercased(), selection: store.colorKey(letter), supportsOpacity: false).labelsHidden()
                                Text(letter.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }
                    }
                } label: { RowLabel("Color keys", "Press the letter while drawing.") }
            } header: { Text("Colors") }
            Section {
                Picker("Arrowhead", selection: store.string("arrow", "head_at")) {
                    Text("Where you click").tag("start")
                    Text("Where you release").tag("end")
                }
                SliderRow(store: store, title: "Head length", section: "arrow", key: "head_length", range: 1...10, step: 0.5,
                          format: { String(format: "%.1f×", $0) })
                SliderRow(store: store, title: "Head width", section: "arrow", key: "head_width", range: 1...10, step: 0.5,
                          format: { String(format: "%.1f×", $0) })
            } header: { Text("Arrow") } footer: {
                Text("Hold ⌃⇧ or ⌘⇧ before you click, then drag. Sizes are times the line width.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Boards") {
                ColorPicker("Whiteboard (W)", selection: store.color("board", "whiteboard"), supportsOpacity: false)
                ColorPicker("Blackboard (K)", selection: store.color("board", "blackboard"), supportsOpacity: false)
            }
        }
        .formStyle(.grouped)
    }
}

struct TextStepsPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        let penFill = store.cfg.string("steps", "fill").isEmpty
        Form {
            Section {
                FontPicker(store: store, title: "Font", section: "text", key: "font_family")
                Toggle("Bold", isOn: store.bool("text", "bold"))
                NumberRow(store: store, title: "Size", section: "text", key: "size", range: 4...600)
            } header: { Text("Text") } footer: {
                Text("Press T while drawing, type, then press Esc.").font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Picker("When you drag", selection: store.string("steps", "pointer_at")) {
                    Text("Tip stays where you click").tag("start")
                    Text("Bubble stays where you click").tag("end")
                }
                NumberRow(store: store, title: "First number", section: "steps", key: "start_at", range: 0...999, unit: "")
                NumberRow(store: store, title: "Size", section: "steps", key: "radius", range: 4...300)
                Toggle("Use pen color", isOn: Binding(get: { penFill }, set: {
                    store.set("steps", "fill", .string($0 ? "" : store.cfg.color("pen", "color").hex))
                }))
                if !penFill { ColorPicker("Bubble color", selection: store.color("steps", "fill"), supportsOpacity: false) }
                ColorPicker("Number color", selection: store.color("steps", "text_color"), supportsOpacity: false)
                FontPicker(store: store, title: "Number font", section: "steps", key: "font_family")
                SliderRow(store: store, title: "Number size", section: "steps", key: "font_scale", range: 0.5...2, step: 0.05,
                          format: { "\(Int(($0 * 100).rounded()))%" })
            } header: { Text("Steps") } footer: {
                Text("Press S while drawing. Click for a round bubble; click and drag for a bubble that points.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Bubble Style") {
                NumberRow(store: store, title: "Outline", section: "steps", key: "outline_width", range: 0...20)
                if store.cfg.double("steps", "outline_width") > 0 {
                    ColorPicker("Outline color", selection: store.color("steps", "outline_color"), supportsOpacity: false)
                }
                Toggle("Drop shadow", isOn: store.bool("steps", "shadow"))
                if store.cfg.bool("steps", "shadow") {
                    SliderRow(store: store, title: "Shadow opacity", section: "steps", key: "shadow_opacity", range: 0...1,
                              step: 0.05, format: { "\(Int(($0 * 100).rounded()))%" })
                    SliderRow(store: store, title: "Shadow blur", section: "steps", key: "shadow_blur", range: 0...12, step: 0.5)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct CopyPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        let folder = store.cfg.string("export", "save_folder")
        Form {
            Section {
                Toggle(isOn: store.bool("export", "copy_to_clipboard")) { RowLabel("Copy to clipboard", "⌃S or ⌘S while drawing.") }
                Toggle("Save a PNG file", isOn: Binding(get: { !folder.isEmpty }, set: { on in
                    if on { chooseFolder() } else { store.set("export", "save_folder", .string("")) }
                }))
                if !folder.isEmpty {
                    LabeledContent("Folder") {
                        HStack {
                            Text((folder as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                            Button("Change…") { chooseFolder() }
                        }
                    }
                    LabeledContent {
                        TextField("File name", text: store.string("export", "filename")).labelsHidden()
                            .textFieldStyle(.roundedBorder).frame(width: 250)
                    } label: { RowLabel("File name", "%Y %m %d %H %M %S insert the date and time.") }
                }
                Toggle("Stop drawing after copying", isOn: store.bool("export", "exit_after_save"))
            } header: { Text("Copy and Save") }
            Section("Quality") {
                Picker("Edge smoothing", selection: store.int("export", "supersample")) {
                    Text("Fast").tag(1)
                    Text("Smooth").tag(2)
                    Text("Smoother").tag(3)
                    Text("Smoothest").tag(4)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Choose"
        p.message = "Choose where SpeakerHelper saves the PNG files."
        guard p.runModal() == .OK, let url = p.url else { return }
        store.set("export", "save_folder", .string((url.path as NSString).abbreviatingWithTildeInPath))
    }
}

struct AdvancedPane: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Form {
            Section("Drawing") {
                Picker("Draw on", selection: store.string("behavior", "monitor")) {
                    Text("Screen with the pointer").tag("cursor")
                    Text("All screens").tag("all")
                }
                Picker("Pointer", selection: store.string("behavior", "cursor")) {
                    Text("Crosshair").tag("crosshair")
                    Text("Arrow").tag("default")
                    Text("Hand").tag("pointer")
                    Text("Hidden").tag("none")
                    let cur = store.cfg.string("behavior", "cursor")
                    if !["crosshair", "default", "pointer", "none"].contains(cur) { Text(cur).tag(cur) }
                }
                Toggle("Right-click stops drawing", isOn: store.bool("behavior", "right_click_exits"))
                Toggle(isOn: store.bool("behavior", "show_hints")) { RowLabel("Show hints", "A small label with the tool, size and \"Copied\".") }
                if store.cfg.bool("behavior", "show_hints") {
                    SliderRow(store: store, title: "Hint duration", section: "behavior", key: "hint_seconds", range: 0.5...5,
                              step: 0.5, format: { String(format: "%.1f s", $0) })
                }
            }
            Section("Sizes") {
                NumberRow(store: store, title: "Pen width range", section: "pen", key: "min_width", range: 1...200)
                NumberRow(store: store, title: "…up to", section: "pen", key: "max_width", range: 1...200)
                NumberRow(store: store, title: "Pen width step", section: "pen", key: "width_step", range: 1...20)
                NumberRow(store: store, title: "Text size range", section: "text", key: "min_size", range: 4...600)
                NumberRow(store: store, title: "…up to", section: "text", key: "max_size", range: 4...600)
                NumberRow(store: store, title: "Text size step", section: "text", key: "size_step", range: 1...40)
                NumberRow(store: store, title: "Bubble size range", section: "steps", key: "min_radius", range: 4...300)
                NumberRow(store: store, title: "…up to", section: "steps", key: "max_radius", range: 4...300)
                NumberRow(store: store, title: "Bubble size step", section: "steps", key: "radius_step", range: 1...20)
                NumberRow(store: store, title: "Ignore moves under", section: "pen", key: "min_point_distance", range: 0...20)
                NumberRow(store: store, title: "Smallest arrowhead", section: "arrow", key: "head_min", range: 4...60)
                NumberRow(store: store, title: "Shadow offset right", section: "steps", key: "shadow_offset_x",
                          range: -20...20, step: 0.5, integer: false)
                NumberRow(store: store, title: "Shadow offset down", section: "steps", key: "shadow_offset_y",
                          range: -20...20, step: 0.5, integer: false)
                ColorPicker("Shadow color", selection: store.color("steps", "shadow_color"), supportsOpacity: false)
            }
            Section {
                LabeledContent {
                    HStack {
                        Button("Open Log") { store.app?.openLog() }
                        Button("Edit File…") { store.app?.openConfigFile() }
                    }
                } label: { RowLabel("Settings file", "config.toml in Application Support. Edits made there show up here.") }
                LabeledContent("Reset all settings") {
                    Button("Reset…", role: .destructive) { store.resetToDefaults() }
                }
            } header: { Text("Settings File") }
            ErrorsSection(store: store)
        }
        .formStyle(.grouped)
    }
}

// MARK: - keys reference

/// One key as a small keycap, e.g. ⌃, ⇧, S, Drag.
struct Keycap: View {
    let text: String
    var wide = false
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, wide ? 8 : 0)
            .frame(minWidth: 24, minHeight: 22)
            .background(.background, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(.separator, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 0, y: 1)
    }
}

/// A row: what it does, how, and the keys. "+" joins keys pressed together, "/" separates alternatives.
struct KeyRow: View {
    let title: String
    var detail: String? = nil
    let keys: [[String]]   // alternatives, each a combination

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                ForEach(Array(keys.enumerated()), id: \.offset) { i, combo in
                    if i > 0 { Text("or").font(.caption).foregroundStyle(.secondary) }
                    HStack(spacing: 3) {
                        ForEach(Array(combo.enumerated()), id: \.offset) { j, k in
                            if j > 0 { Text("+").font(.caption).foregroundStyle(.tertiary) }
                            Keycap(text: k, wide: k.count > 1)
                        }
                    }
                }
            }
        } label: { RowLabel(title, detail) }
    }
}

struct KeysPane: View {
    @ObservedObject var store: SettingsStore

    private func symbols(_ key: String) -> [String] {
        guard let hk = try? Hotkey(parsing: store.cfg.string("hotkey", key)) else { return [store.cfg.string("hotkey", key)] }
        let s = hk.symbols
        var mods = s.filter { "⌃⌥⇧⌘".contains($0) }.map(String.init)
        mods.append(String(s.drop { "⌃⌥⇧⌘".contains($0) }))
        return mods
    }

    var body: some View {
        let headAtStart = store.cfg.string("arrow", "head_at") == "start"
        let tipAtStart = store.cfg.string("steps", "pointer_at") == "start"
        let rightExits = store.cfg.bool("behavior", "right_click_exits")
        Form {
            Section {
                KeyRow(title: "Start or stop drawing", detail: "Works from any app. Change it in General.", keys: [symbols("draw")])
                KeyRow(title: "Stop drawing", keys: rightExits ? [["Esc"], ["Right-click"]] : [["Esc"]])
                KeyRow(title: "Quit SpeakerHelper", keys: [symbols("quit")])
            } header: { Text("Start and Stop") }

            Section {
                KeyRow(title: "Freehand pen", keys: [["Drag"]])
                KeyRow(title: "Straight line", keys: [["⇧", "Drag"]])
                KeyRow(title: "Rectangle", keys: [["⌃", "Drag"], ["⌘", "Drag"]])
                KeyRow(title: "Arrow",
                       detail: headAtStart ? "The head goes where you click." : "The head goes where you release.",
                       keys: [["⌃", "⇧", "Drag"], ["⌘", "⇧", "Drag"]])
                KeyRow(title: "Ellipse", detail: "Hold Tab, then drag.", keys: [["Tab", "Drag"]])
            } header: { Text("Shapes") } footer: {
                Text("Hold the keys before you press the mouse button: the tool is chosen at the click.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section {
                KeyRow(title: "Type text", detail: "At the pointer. ↩ adds a line, ⌫ deletes, Esc finishes.", keys: [["T"]])
                KeyRow(title: "Numbered steps on or off", keys: [["S"]])
                KeyRow(title: "Round bubble", detail: "In steps mode.", keys: [["Click"]])
                KeyRow(title: "Pointing bubble",
                       detail: tipAtStart ? "In steps mode. The tip stays where you click." : "In steps mode. The bubble stays where you click.",
                       keys: [["Drag"]])
            } header: { Text("Text and Steps") } footer: {
                Text("Undoing a bubble frees its number; the next one continues from the highest.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        ForEach(store.cfg.colorList.map(\.0), id: \.self) { letter in
                            HStack(spacing: 4) {
                                Circle().fill(Color(store.cfg.colorKey(letter) ?? .black)).frame(width: 10, height: 10)
                                Keycap(text: letter.uppercased())
                            }
                        }
                    }
                } label: { RowLabel("Change color", "Edit the colors in Pen.") }
                KeyRow(title: "Thicker or thinner", detail: "Pen width; text size while typing; bubble size in steps mode.",
                       keys: [["Scroll"], ["+"], ["−"]])
            } header: { Text("Color and Size") }

            Section {
                KeyRow(title: "Undo", keys: [["⌃", "Z"], ["⌘", "Z"]])
                KeyRow(title: "Redo", keys: [["⌃", "Y"], ["⌘", "Y"]])
                KeyRow(title: "Erase everything", detail: "Undo brings it back.", keys: [["E"]])
                KeyRow(title: "Whiteboard", detail: "Press again to show the screen.", keys: [["W"]])
                KeyRow(title: "Blackboard", detail: "Press again to show the screen.", keys: [["K"]])
            } header: { Text("Edit and Background") }

            Section {
                KeyRow(title: "Copy the image",
                       detail: store.cfg.string("export", "save_folder").isEmpty
                           ? "Screen and drawing, full resolution."
                           : "Also saves a PNG to \((store.cfg.string("export", "save_folder") as NSString).abbreviatingWithTildeInPath).",
                       keys: [["⌃", "S"], ["⌘", "S"], ["⌘", "C"]])
            } header: { Text("Copy") }
        }
        .formStyle(.grouped)
    }
}

// MARK: - about

struct AboutPane: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("SpeakerHelper").font(.title.weight(.semibold))
            Text("Version \(version)").font(.callout).foregroundStyle(.secondary)
            Text("Draw on your screen while you present.")
                .foregroundStyle(.secondary)
            Divider().frame(width: 220).padding(.vertical, 6)
            Text("Made with \(Image(systemName: "heart.fill")) by Gabriel Bruno")
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.multicolor)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(20)
    }
}

/// Problems found in config.toml, shown where you would look for them.
struct ErrorsSection: View {
    @ObservedObject var store: SettingsStore
    var body: some View {
        if !store.errors.isEmpty {
            Section {
                ForEach(store.errors, id: \.self) { e in
                    Label(e, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor).font(.callout).textSelection(.enabled)
                }
            } header: { Text("Problems in config.toml") }
        }
    }
}

// MARK: - window

final class SettingsWindow: NSWindow {
    // Esc and ⌘. close the window (Settings are applied already).
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

/// Toolbar-tab Settings window (NSTabViewController, .toolbar style, preference toolbar).
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let lastPaneKey = "SettingsLastPane"
    private let tabs = NSTabViewController()
    let store: SettingsStore

    struct Pane {
        let id, title, symbol: String
        let height: Double
        let view: AnyView
    }

    init(store: SettingsStore) {
        self.store = store
        let panes = [
            Pane(id: "general", title: "General", symbol: "gearshape", height: 440, view: AnyView(GeneralPane(store: store))),
            Pane(id: "keys", title: "Keys", symbol: "keyboard", height: 660, view: AnyView(KeysPane(store: store))),
            Pane(id: "pen", title: "Pen", symbol: "pencil.tip", height: 600, view: AnyView(PenPane(store: store))),
            Pane(id: "text", title: "Text & Steps", symbol: "textformat.123", height: 620, view: AnyView(TextStepsPane(store: store))),
            Pane(id: "copy", title: "Copy", symbol: "doc.on.clipboard", height: 380, view: AnyView(CopyPane(store: store))),
            Pane(id: "advanced", title: "Advanced", symbol: "gearshape.2", height: 620, view: AnyView(AdvancedPane(store: store))),
            Pane(id: "about", title: "About", symbol: "info.circle", height: 360, view: AnyView(AboutPane())),
        ]
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.allowUserInteraction]
        for p in panes {
            let vc = NSHostingController(rootView: p.view.frame(width: 560, height: p.height))
            vc.sizingOptions = [.preferredContentSize]
            vc.title = p.title
            let item = NSTabViewItem(viewController: vc)
            item.label = p.title
            item.identifier = p.id
            item.image = NSImage(systemSymbolName: p.symbol, accessibilityDescription: p.title)
            tabs.addTabViewItem(item)
        }
        let w = SettingsWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable] // HIG: dim minimize and zoom
        w.toolbarStyle = .preference
        w.toolbar?.allowsUserCustomization = false
        w.isReleasedWhenClosed = false
        super.init(window: w)
        w.delegate = self
        if let last = UserDefaults.standard.string(forKey: Self.lastPaneKey),
           let i = panes.firstIndex(where: { $0.id == last }) {
            tabs.selectedTabViewItemIndex = i
        }
        updateTitle()
        w.center()
        w.setFrameAutosaveName("SpeakerHelperSettings")
        tabsObserver = tabs.observe(\.selectedTabViewItemIndex) { [weak self] _, _ in
            DispatchQueue.main.async { self?.selectionChanged() }
        }
    }

    private var tabsObserver: NSKeyValueObservation?

    required init?(coder: NSCoder) { fatalError("not used") }

    private func selectionChanged() {
        updateTitle()
        if let id = tabs.tabViewItems[safe: tabs.selectedTabViewItemIndex]?.identifier as? String {
            UserDefaults.standard.set(id, forKey: Self.lastPaneKey)
        }
    }

    /// HIG: the window title shows the current pane.
    private func updateTitle() {
        window?.title = tabs.tabViewItems[safe: tabs.selectedTabViewItemIndex]?.label ?? "SpeakerHelper Settings"
    }

    func show(pane: String? = nil) {
        if let pane, let i = tabs.tabViewItems.firstIndex(where: { ($0.identifier as? String) == pane }) {
            tabs.selectedTabViewItemIndex = i
        }
        store.reload()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { store.reload() } // edits made in a text editor

    // test hook
    func select(_ i: Int) { tabs.selectedTabViewItemIndex = i }
    var paneCount: Int { tabs.tabViewItems.count }
}

// MARK: - shortcut recorder

/// Click, then press the new shortcut. Esc cancels. Hotkeys pause while recording.
struct ShortcutRecorder: View {
    @ObservedObject var store: SettingsStore
    let key: String
    @State private var recording = false
    @State private var monitor: Any?
    @State private var message: String?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(message ?? (recording ? "Type Shortcut" : current))
                .frame(minWidth: 84)
                .foregroundStyle(recording ? .secondary : .primary)
        }
        .help(recording ? "Press the new shortcut, or Esc to cancel" : "Click to record a new shortcut")
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(recording ? Color.accentColor : .clear, lineWidth: 2))
        .onDisappear { stop() }
    }

    private var current: String {
        (try? Hotkey(parsing: store.cfg.string("hotkey", key)).symbols) ?? store.cfg.string("hotkey", key)
    }

    private func start() {
        recording = true
        message = nil
        store.app?.pauseHotkeys(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let f = e.modifierFlags.intersection([.control, .option, .shift, .command])
            if e.keyCode == 53 && f.isEmpty { stop(); return nil } // Esc
            var mods: UInt32 = 0
            if f.contains(.control) { mods |= Hotkey.control }
            if f.contains(.option) { mods |= Hotkey.option }
            if f.contains(.shift) { mods |= Hotkey.shift }
            if f.contains(.command) { mods |= Hotkey.cmd }
            let hk = Hotkey(keyCode: UInt32(e.keyCode), modifiers: mods)
            let isF = hk.spec.split(separator: "+").last.map { $0.hasPrefix("f") && $0.count > 1 } ?? false
            guard Hotkey.keyNames[hk.keyCode] != nil else { message = "Key Not Supported"; return nil }
            guard mods & (Hotkey.control | Hotkey.option | Hotkey.cmd) != 0 || isF else { message = "Add ⌃, ⌥ or ⌘"; return nil }
            store.set("hotkey", key, .string(hk.spec))
            stop()
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        if recording { store.app?.pauseHotkeys(false) }
        recording = false
        message = nil
    }
}
