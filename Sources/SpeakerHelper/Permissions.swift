import AppKit
import ScreenCaptureKit

/// The only permission SpeakerHelper needs is Screen Recording. The global
/// shortcut uses the system hotkey API, so Accessibility and Input Monitoring
/// are not needed.
@MainActor
final class Permissions: ObservableObject {
    static let shared = Permissions()

    enum State: Equatable { case unknown, granted, missing, needsRelaunch }

    @Published private(set) var screen: State = .unknown
    private var asked = false
    private var timer: Timer?

    static let screenPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    var screenGranted: Bool { screen == .granted }

    /// Fast check; no prompt.
    func refresh() {
        if CGPreflightScreenCaptureAccess() { screen = .granted; return }
        // Only the silent check here: any capture call while access is off makes
        // macOS show its prompt again, so polling must never capture.
        // After you switch it on, macOS often keeps saying "no" until a restart.
        screen = asked ? .needsRelaunch : .missing
    }

    /// Shows the macOS prompt the first time, then opens the right Settings pane.
    func requestScreen() {
        asked = true
        if !CGRequestScreenCaptureAccess() { NSWorkspace.shared.open(Self.screenPane) }
        refresh()
    }

    func openScreenPane() {
        asked = true
        NSWorkspace.shared.open(Self.screenPane)
    }

    /// Re-check every second while a window that shows the status is open.
    func startWatching() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in Permissions.shared.refresh() }
        }
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    /// Quit and start again, so macOS applies a permission it just granted.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.7; /usr/bin/open \"$0\" --args --after-setup", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}

