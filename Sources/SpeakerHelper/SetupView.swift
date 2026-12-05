import AppKit
import ServiceManagement
import SpeakerHelperCore
import SwiftUI

/// First-launch setup: grant Screen Recording, choose login start, learn the shortcut.
struct SetupView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions = Permissions.shared
    var done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                Text("Welcome to SpeakerHelper")
                    .font(.largeTitle.weight(.semibold))
                Text("Draw on your screen while you present. Two quick steps and you are ready.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 36)
            .padding(.horizontal, 40)

            Form {
                Section {
                    screenRow
                    LabeledContent {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.large)
                    } label: {
                        row("keyboard", .orange, "Keyboard shortcut",
                            "Works without Accessibility or Input Monitoring permission.")
                    }
                } header: { Text("Permissions") }

                Section {
                    LabeledContent {
                        ShortcutRecorder(store: store, key: "draw")
                    } label: {
                        row("pencil.tip.crop.circle", .red, "Draw on screen", "Press it anywhere. Press it again or Esc to stop.")
                    }
                    Toggle(isOn: Binding(get: { store.login }, set: { store.login = store.app?.setLogin($0) ?? false })) {
                        row("power", .gray, "Open at login", "SpeakerHelper waits in the menu bar.")
                    }
                } header: { Text("Getting Started") }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            HStack {
                Text("You can change everything later in Settings (⌘,).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(permissions.screenGranted ? "Get Started" : "Skip for Now") { done() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { permissions.startWatching(); store.reload() }
        .onDisappear { permissions.stopWatching() }
    }

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var screenRow: some View {
        LabeledContent {
            switch permissions.screen {
            case .granted:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .labelStyle(.titleAndIcon).foregroundStyle(.green)
            case .needsRelaunch:
                HStack {
                    Button("Open Settings…") { permissions.openScreenPane() }
                    Button("Relaunch") { Permissions.relaunch() }.buttonStyle(.borderedProminent)
                }
            default:
                Button("Allow…") { permissions.requestScreen() }.buttonStyle(.borderedProminent)
            }
        } label: {
            row("rectangle.dashed.badge.record", .blue, "Screen Recording",
                permissions.screen == .needsRelaunch
                    ? "Turn on SpeakerHelper in System Settings, then relaunch."
                    : "Needed to freeze the screen you draw on. Nothing is recorded or sent.")
        }
    }
}

/// Small window controller for the setup.
final class SetupWindow {
    private var window: NSWindow?

    func show(store: SettingsStore, onDone: @escaping () -> Void) {
        if let w = window { NSApp.activate(); w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.title = "SpeakerHelper Setup"
        w.contentViewController = NSHostingController(rootView: SetupView(store: store) { [weak self] in
            onDone()
            self?.window?.close()
        })
        w.center()
        window = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    var nsWindow: NSWindow? { window }
}
