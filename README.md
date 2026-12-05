# SpeakerHelper (native Swift)

ZoomIt-style draw-on-screen for presenters, as a native macOS menu bar app
(AppKit + SwiftUI, no dependencies). Same keys, same `config.toml` and same
Settings as the Electron version, at about 1 MB on disk and ~55 MB in memory.

## Website
The GitHub Pages landing page is in `docs/index.html`; it is self-contained and has no
external assets. Preview it locally with:
```
python3 -m http.server 8000 --bind 127.0.0.1 --directory docs
```
`.github/workflows/pages.yml` publishes the site on pushes to `app-source` or `main`.
For the first deployment, set **Settings → Pages → Build and deployment → Source** to
**GitHub Actions**.

## Build and install
```
./build-app.sh             # dist/SpeakerHelper.app (release, arm64, ad-hoc signed)
./build-app.sh --install   # also replaces /Applications/SpeakerHelper.app
swift test                 # config, hotkeys, smoothing, steps, arrows, export smoke test
dist/SpeakerHelper.app/Contents/MacOS/SpeakerHelper --selftest /tmp   # real overlay + Settings, synthetic events
```
Needs macOS 14+ and Xcode (or the Command Line Tools with Swift 6).

## Permissions and first-launch setup
Only **Screen & System Audio Recording** is needed. Hotkeys use the system hotkey API
(`RegisterEventHotKey`), so no Accessibility or Input Monitoring.
The setup window opens on first launch (and from Settings > General > Screen Recording, or when
draw mode cannot see the screen). It asks for the permission, checks it every second, offers
**Relaunch** when macOS needs a restart to apply it, and lets you set the shortcut and Open at Login.
Each rebuild has a new ad-hoc signature: macOS may ask for the permission again.

## Settings window
Toolbar panes (General, Pen, Text & Steps, Copy, Advanced) in the macOS settings style: the title
follows the pane, the last pane reopens, only the close button is on, Esc closes, ⌘, opens it,
and every change applies at once.

## Files
- Settings: `~/Library/Application Support/SpeakerHelper/config.toml` (also edited by Settings…, comments kept)
- Log: `~/Library/Logs/SpeakerHelper/speakerhelper.log`

## Code
| File | What |
|---|---|
| `Sources/SpeakerHelperCore/TOML.swift` | small TOML reader and comment-keeping editor |
| `Sources/SpeakerHelperCore/Config.swift` | defaults, validation, colours |
| `Sources/SpeakerHelperCore/Hotkey.swift` | "ctrl+2" <-> key code + modifiers |
| `Sources/SpeakerHelperCore/Shapes.swift` | shapes, geometry, Core Graphics drawing (screen and export) |
| `Sources/SpeakerHelperCore/DrawModel.swift` | draw mode logic: tools, steps, text, undo, keys |
| `Sources/SpeakerHelperCore/Export.swift` | full-resolution PNG export, supersampled where there are shapes |
| `Sources/SpeakerHelper/AppDelegate.swift` | menu bar, hotkeys, draw mode, export, login item |
| `Sources/SpeakerHelper/Capture.swift` | ScreenCaptureKit screenshot of the screen under the mouse (or all) |
| `Sources/SpeakerHelper/Overlay.swift` | borderless window above menu bar and Dock, input, hints |
| `Sources/SpeakerHelper/SettingsView.swift` | SwiftUI Settings (grouped form) |
| `Sources/SpeakerHelper/Support.swift` | paths, log, Carbon hotkeys, clipboard, menu bar icon |
