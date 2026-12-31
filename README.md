# Nimbus

Menu bar app for macOS and tray app for Windows. It runs zapret so Discord and YouTube work.

<img src="docs/screenshots/macos-dark-main.png" width="320" alt="Nimbus, macOS"> <img src="docs/screenshots/windows-light-main.png" width="320" alt="Nimbus, Windows">

<img src="docs/screenshots/macos-light-window.png" width="645" alt="Nimbus, window, macOS">

<img src="docs/screenshots/windows-dark-window.png" width="645" alt="Nimbus, window, Windows">

## Download

[Latest release](https://github.com/relocpe/Nimbus/releases/latest)

- macOS: `Nimbus-macOS-universal.zip` (Intel and Apple Silicon).
- Windows: `Nimbus-Windows-x64.exe` is a single file with .NET 8 bundled; no install needed. `Nimbus-Windows-x64-lite.exe` is smaller and requires the .NET 8 Desktop Runtime.

## Install

### macOS

macOS 14 or later.

1. Unpack the zip and move `Nimbus.app` to Applications.
2. The app is ad-hoc signed, so macOS blocks it on first launch. Open System Settings → Privacy & Security → Open Anyway, or run `xattr -dr com.apple.quarantine /Applications/Nimbus.app`.
3. Click the menu bar icon, pick a strategy, and turn on the switch. macOS will ask for an administrator password.

### Windows

Windows 10 or 11, 64-bit.

1. Put `Nimbus-Windows-x64.exe` in a permanent folder (autostart and updates use that path) and run it. Accept the UAC prompt.
2. If SmartScreen says “Windows protected your PC”, choose More info → Run anyway. The file is not signed.
3. Pick a strategy and turn on the switch.

## Uninstall

macOS: `sudo "/Library/Application Support/ZapretMac/stop.sh"`, then delete `/Applications/Nimbus.app`, `/Library/Application Support/ZapretMac`, `/Library/LaunchDaemons/io.github.nimbus.engine.plist`, `/Library/LaunchDaemons/io.github.nimbus.dnsguard.plist`, and optionally `~/Library/Application Support/ZapretMac`.

Windows: turn off the switch or end `winws.exe`, then delete the exe, the scheduled task `Nimbus` (`schtasks /Delete /TN Nimbus /F`), `C:\ProgramData\Nimbus`, and `%APPDATA%\Nimbus`. There is no uninstaller. The WinDivert driver may stay loaded until reboot.

Build, internals, and troubleshooting: [docs/](docs/readme.md).

## License

MIT. See [LICENSE](LICENSE).

The Telegram proxy is a native port of [tg-ws-proxy](https://github.com/Flowseal/tg-ws-proxy) by Flowseal (MIT).
