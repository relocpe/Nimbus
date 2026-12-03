# nimbus-panel

The main panel of both apps, drawn with [Rune](https://github.com/anomalyco/rune).

The Mac app (`macos/App/RunePanel.swift`) and the Windows app (`windows/src/Nimbus/RunePanel.cs`) start it as a
helper and talk to it over stdin/stdout, one JSON object per line (`src/protocol.rs`). The app sends the main
page already worded (`state`), where to open (`show`) and `hide`; the panel sends back presses (`action`) and
`shown` / `hidden`. It opens as a non-activating panel under the menu bar icon / over the tray and closes when it
loses focus. It exits when stdin closes.

Why a helper and not a library: Rune wants the main thread's event loop, and so do AppKit and WPF. A separate
process keeps the engine, tray icon, settings and the other pages exactly as they were, crashes stay contained,
and the protocol is the same on both systems. If the helper is missing or keeps crashing (or
`NIMBUS_NATIVE_PANEL=1`), the apps fall back to their own panel.

Other pages (Ещё, Настройки, Списки, Диагностика, the test) are still native: a press there hides this panel and
opens the native one on that page; going back to the main page hands over again.

Look: `src/theme.rs` holds the colours, type and radii; `src/view.rs` lays out the page. Glyphs are SF Symbols
rendered by the Mac app, Segoe Fluent Icons on Windows, bundled SVGs elsewhere.

```sh
cargo run -- --window mac-on-dark            # the panel in a window with sample data
cargo run -- --snap on.png --scene win-problem-light --scale 2 --size 300x480
cargo test                                   # protocol, against tests/fixtures (shared with the Swift and C# tests)
python3 tools/probe.py target/release/nimbus-panel --shot overlay.png    # drive it like the apps, measure
```
