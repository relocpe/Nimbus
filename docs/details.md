# Internals, setup and troubleshooting

## Requirements

### macOS

- macOS 14 or later, Intel or Apple Silicon.
- Administrator rights are needed on first launch: a system service is installed.
- Turn off Cloudflare WARP: it intercepts all connections. Regular VPNs (OpenVPN, WireGuard and similar) can stay on.
- DNS should not be the provider's, for example `1.1.1.1` or `8.8.8.8`.

If you update from version 1.4.0 or older on macOS 27, one update has to be installed manually: because of a `lipo -verify_arch` bug, the built-in installer of the old copy rejects the universal binary. Unpack `Nimbus-macOS-universal.zip` and drag `Nimbus.app` to Applications. Later updates from the menu install on their own again.

### Windows

- Windows 10 or 11, 64-bit.
- Administrator rights: WinDivert loads a network driver.
- Turn off Cloudflare WARP, GoodbyeDPI and other zapret builds. Regular VPNs can stay on.
- DNS should not be the provider's, for example `1.1.1.1` or `8.8.8.8`.

Put `Nimbus-Windows-x64.exe` in a permanent folder, for example `C:\Program Files\Nimbus` or `C:\Users\<name>\Apps`, and keep it there: autostart and updates use that path.

After the first launch, the panel opens by clicking the red pixel `N` icon in the notification area. If the icon is not visible, it may be hidden under the `^` arrow.

Windows Defender and other antivirus programs often flag WinDivert (`WinDivert64.sys`) and `winws2.exe` as `HackTool`/`RiskWare`. This is a false positive: the driver intercepts packets, which is why it is classified this way. If the file was deleted or blocked, add `Nimbus-Windows-x64.exe` and the `C:\ProgramData\Nimbus` folder to the antivirus exclusions. Download Nimbus only from the releases page of this repository.

Windows engine: `winws2.exe` (zapret2 v1.0.9) and the WinDivert driver.

## Strategies and lists

The strategy is selected in the Nimbus window, in the «Способы» section. «Подобрать» tries the current strategy and several proven ones and stops at the first one where Discord and YouTube open. You can run all strategies in a row there as well, in «Способы».

In the «Списки» section you can paste a link, a domain or an IP. Nimbus strips `https://` and the path and converts Cyrillic to punycode. «Обновить списки» in the same section pulls the shared lists and leaves your `*-user.txt` files alone. The files can also be edited by hand. They are in `~/Library/Application Support/ZapretMac/lists/` on macOS and in `%APPDATA%\Nimbus\lists` on Windows:

| File | Purpose |
| --- | --- |
| `list-general-user.txt` | Extra domains |
| `list-exclude-user.txt` | Excluded domains |
| `ipset-all-user.txt` | Extra IP addresses |
| `ipset-exclude-user.txt` | Excluded IP addresses |

If you edited the files by hand, select the strategy again so the service restarts. An entry added in the panel restarts the service by itself.

«Запускать при входе» is enabled in «Настройки». On Windows it creates the `Nimbus` scheduled task with highest privileges, so UAC does not ask at login. If the engine was on, Nimbus starts it again after a reboot or an update.

At the very bottom of «Настройки» there is «Удалить Nimbus…»: it stops the bypass, removes the background service or firewall rule, autostart and settings, and closes the app (on macOS it also moves `Nimbus.app` to the Trash).

## VPN

Nimbus does not touch the traffic of regular VPNs. Turn off Cloudflare WARP: it intercepts all connections, and the bypass will not work.

On macOS the `pf` rules are bound to the physical interface and pass through tunnels (`utun*`, `ipsec*`, `ppp*`, `tun*`, `tap*`, `wg*`), the addresses of servers that VPN clients are connected to, and the addresses from «Настройки» → «Не трогать» (an IP or network, comma-separated, for example `203.0.113.7, 203.0.113.0/24`). The list changes on the fly: the engine is not restarted, only the `pf` anchor is updated. Nimbus may not see a VPN server that has no permanent socket (UDP without `connect`); in that case add its address to this field.

On Windows, while a VPN adapter is active, the engine binds to the physical interface and excludes the VPN server addresses and the addresses from the same «Не трогать» field. When a VPN adapter appears or disappears, the engine restarts once.

The «Диагностика» section exists on both platforms. On macOS it checks `pf`, the `com.apple/zapret-macos` anchor, `utun50`, the route and gateway MAC, the IPv6 state and an active VPN. On Windows: the `winws2` process, TCP timestamps, other zapret builds, VPN, DNS and HTTPS. If a VPN is on, the header shows «не трогаем». For clients that intercept all connections (WARP), a warning is shown. «Автопауза при VPN» optionally pauses Nimbus while all traffic goes through a VPN.

## Game filter

The «Игры» section exists on both platforms (on Windows the switch is also available in the popover and the tray). The game filter works on top of the selected strategy and is needed when Discord and YouTube open but a game (Call of Duty, Steam, Battle.net) does not connect: game traffic does not go to port 443.

| Mode | What it does |
| --- | --- |
| **Выкл** | As before, only web and Discord voice. Leave it this way if you don't use games. |
| **Игры** | A narrow set of ports for CoD, Steam and Battle.net: UDP `3074, 3075, 3478–3480, 3659, 4379–4380, 27000–27050` and TCP `3074, 3075, 1119, 3724`. |
| **Широкий** | All ports `1024–65535` over TCP and UDP. It loads the system more and more often affects other programs. |

On these ports the bypass applies only to IPs from the current bypass addresses (`--ipset`). So if you turn on «Игры» or «Широкий» while «Только списки» is selected, Nimbus switches the mode to «Стандартные» itself; otherwise the filter does nothing. The «Все» mode helps if the game's addresses are not in the list, but it is better not to leave it on all the time: banks and Gosuslugi may stop opening, and ping may go up. Add your own addresses in «Списки» or by hand in `ipset-all-user.txt` / `list-general-user.txt`, and exclusions in `ipset-exclude-user.txt`.

On Windows the Call of Duty anti-cheat (Ricochet) sometimes prevents the game from starting if WinDivert is loaded, or may treat packet modification as third-party software. Nimbus does **not** hide the driver. If the game starts without Nimbus and breaks with it, turn off the game filter or the whole engine.

## How it works

### macOS

The app installs the LaunchDaemon `io.github.nimbus.engine` and the service files in `/Library/Application Support/ZapretMac`. The service runs the `utunws2` engine (zapret2 v1.0.9) on the `utun50` interface and uses `pf` rules (anchor `com.apple/zapret-macos`) to send HTTP/HTTPS, Discord and QUIC traffic to it. If the system has an IPv6 route and a gateway MAC, Nimbus adds the `fd77::1` address on `utun50` and the same `inet6` rules; otherwise only IPv4 is used. If the engine stops or the network changes, the `pf` rules are removed.

«Выйти» closes only the menu bar app; the service keeps running. The bypass is turned off with the switch on the main screen.

### Windows

When the engine starts, Nimbus unpacks `winws2.exe` (zapret2 v1.0.9), WinDivert and the strategy files into `C:\ProgramData\Nimbus` and runs `winws2` in the background. By default the same ports are intercepted as on Mac: TCP 80, 443, 2053, 2083, 2087, 2096, 8443 and UDP 443, 19294–19344, 50000–50100. The game filter extends this set.

Strategies, binary payloads and lists are shared with the Mac version (`macos/Payload`). Settings and lists are stored in `%APPDATA%\Nimbus`.

When the engine starts, Nimbus enables TCP timestamps: `netsh interface tcp set global timestamps=enabled`. Without them, strategies with `fooling=ts` do not work.

«Выйти» closes the panel, but the engine keeps running. The bypass is turned off with the switch on the main screen.

Updates: from the `relocpe/Nimbus` release list, Nimbus takes the stable release with the highest version newer than the installed one; drafts and prereleases are skipped. The full build downloads `Nimbus-Windows-x64.exe`, the lite build downloads `Nimbus-Windows-x64-lite.exe`. If the release lists a SHA-256, the checksum is verified, then the file replaces the current one.

## Troubleshooting

The log is opened from the «Диагностика» section. On macOS the main file is `engine.log`. On Windows: `C:\ProgramData\Nimbus\engine.log`.

macOS:

- **The service does not start.** Check `engine.log`. The most common cause is Cloudflare WARP or another zapret build.
- **The indicator is red while the service is running.** Pick another strategy and check that DNS is not the provider's.
- **Internet is gone after a service failure.** Stop the service manually:

  ```bash
  sudo "/Library/Application Support/ZapretMac/stop.sh"
  ```

Windows: if internet is gone, turn off the engine in Nimbus or end the `winws2.exe` process in Task Manager.

If that did not help, open an issue and attach the logs («Диагностика» → «Скопировать журнал»), after removing your user name, real IPs and VPN names.
