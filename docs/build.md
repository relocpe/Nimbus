# Build

```bash
git clone https://github.com/relocpe/Nimbus.git
cd Nimbus
./macos/build.sh
```

You need `swiftc`, `clang`, `make` and LuaJIT for `utunws2` (zapret2):

```bash
brew install luajit
```

Output: `build/macos/Nimbus.app` and the `dist/Nimbus-macOS-universal.zip` archive. The build is ad-hoc signed.

At build time `Payload/engine-generation` gets a `zapret2-<git>` stamp. After a new app version is installed, Nimbus syncs `Payload` to `/Library/Application Support/ZapretMac` on launch (administrator password prompt) and restarts the engine if needed.

The Windows version (C#/.NET 8, WPF) is built on Windows with the .NET 8 SDK installed:

```powershell
pwsh ./windows/build.ps1
```

Strategies and Lua scripts are synced with [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) by `./tools/sync-flowseal-zapret2.sh` (zapret2 / Flowseal 2.0).

The script downloads `winws2.exe` and WinDivert from the [zapret2](https://github.com/bol-van/zapret2) release with a SHA-256 check, runs the tests and builds two files: `dist/Nimbus-Windows-x64.exe` (runs as is, no .NET install needed) and `dist/Nimbus-Windows-x64-lite.exe` (smaller, requires the .NET 8 Desktop Runtime). A `v*` tag starts the `Release` workflow, which builds the macOS app and both Windows builds and attaches them to the release.
