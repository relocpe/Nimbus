# Changelog

## 2.0.0

- New «Редакция» popover: no nested boxes or empty rows, the strategy can be changed right from the popover, the Telegram toggle is monochrome, and Discord and YouTube are rechecked on click.
- Reworked main window on macOS and Windows: shared tokens in `design/tokens.json`, one accent capsule per screen, a white quiet zone around the Telegram QR. Windows got an `iPhone / Android` switch and a check of the `netsh` firewall rule; on Mac, «Свои» shows `*-user.txt`. Fixed the cases where you could leave a list without saving it.
- `zapret2` engine updated to `v1.0.9`.
- Windows: if the strategy test was interrupted, the original strategy is restored on the next launch.
- «Удалить Nimbus…» added to «Настройки» on macOS and Windows.
- Updaters no longer offer drafts and prereleases.
- CI: `ci-ok` gate, check of all scripts, dry run of all 24 strategies. The release now includes `SHA256SUMS`.

## 1.9.13

- Encrypted DNS: UDP on `::1` (Mac), DNS over TCP on port 53 (Mac and Windows), and a background watchdog on Windows that restores DNS after a crash.
- Smart DNS for YouTube: filtering out dead `googlevideo.com` nodes is disabled when the bypass is off, a retry and a check against a control host run before a verdict, and the cache is cleared after sleep and a network change.
- Strategy selection: `googlevideo.com` is checked by actually downloading a chunk of data; Mac got automatic rollback of settings after an interrupted test.
- UX and text: «Вернуть» button when a domain is deleted, warning about an unsaved list on close on Windows, «Стоп» and selection progress on «Обзор» and in the popover, consistent wording without raw system errors.
- Interface and animations: fixed the `SpringEase` spring and the `Opacity` overshoot on Windows, aligned corner radii and the popover animation, updated service tiles on «Обзор» on Windows, added keyboard focus and a11y names.

## 1.9.12

- CI: macOS builds in checks and in the release moved to an Intel runner, so releases build without waiting in the arm64 queue.
- CI: shellcheck is installed from a release binary instead of Homebrew.

## 1.9.11

- «Телефон» page: steps and the QR code are shown only when the proxy is on and the network is active; the instructions are shorter.
- Service tiles are more compact, and «нет ответа» is no longer cut off.
- Windows: fixed the first-run wizard, the «Включить» button is inverted like on Mac, «Диагностика» got a button to enable TCP timestamps, and the sliding sidebar capsule and keyboard focus were added.
- Text, contrast and animation fixes on both platforms; «DNS для YouTube» row in «Диагностика».

## 1.9.10

- Encrypted DNS: live Google addresses for YouTube and filtering out dead googlevideo.com caches (Mac and Windows).
- The strategy test no longer overrates a strategy when some domains did not respond.

## 1.9.9

- Windows: the Telegram page opens again.
- Windows: the selected sidebar item shows its icon again.

## 1.9.8

- While the phone proxy is on, the computer does not go to sleep. The screen turns off as usual.
- Instagram added to the default lists.

## 1.9.7

- The phone proxy has its own «Телефон» page in the sidebar: switch, address, instructions and a QR code for Telegram.

## 1.9.6

- Phone proxy: YouTube and Telegram on iPhone and Android through the computer. It is turned on in settings, which also have «Как подключить» and a QR code for Telegram.
- Mac: the strategy test no longer runs without the bypass if the pf rules were lost after a restart.

## 1.9.5

- Mac: the bypass starts again. In 1.9.4 the start script crashed right after launch.
- Mac: diagnostics no longer hang on «Проверяем систему…» and always finish with a result.
- Mac: the DNS check in diagnostics works again.
- Mac: fixed the likely cause of the Telegram proxy not working.

## 1.9.4

- Telegram proxy with its own switch in the panel. It works even when the bypass is off.
- Encrypted DNS in settings, off by default. The previous DNS is restored on turn-off, quit, failure, sleep and network change.
- «Не открывается сайт» check in diagnostics: shows where the connection breaks and adds the site to the bypass with one button.
- Background failure checks run less often and without false alarms: the icon changes after two failures in a row.
- On failure you can press «Выключить» right away, not only «Подобрать».
- If the new version did not start after an update, the previous one is restored. An update without a checksum is not installed.
- Errors are shorter and clearer: what happened and what to do.
- Other review fixes: «Игры» on Mac, lists, first-run wizard, selection results.

## 1.9.3

- YouTube works through the bypass again: the QUIC profile now also uses the Google list.
- Windows: the selected YouTube mode is no longer reset after the strategy check and the first-run wizard.
- Windows: Discord and YouTube cards got icons.
- Windows: the start/stop button at the bottom of the sidebar is visible in the light theme.

## 1.9.2

- New look of the panel and window: large pixel N, status and uptime under it, no plate.
- Mac and Windows look the same. «Игры» is now in the sidebar, and the log moved to «Диагностика».
- DNS check in «Диагностика» and on «Обзор»: shows when addresses are spoofed.
- «Сообщать о сбое» switch in settings. Nothing is sent automatically.
- First launch on Windows now has a wizard, like on Mac.

## 1.9.1

- New look on Mac and Windows. The menu bar and tray show a short panel; everything else is in a window with a sidebar, including «Настройки».
- Status is one word, and the status block changes its fill with the state.
- New icon: pixel N. Gray when off, red when running, moves in steps during a check, breaks on failure.
- «Обход для игр» can be turned on right from the panel, and on Windows also from the right-click menu on the icon.
- Strategies keep their original names, for example general (ALT3).

## 1.9.0

- Compact menu bar panel: status, on/off, Discord/YouTube and «Открыть Nimbus».
- Window with a sidebar in the style of Dictator: overview, lists, strategies, diagnostics, settings. Windows also has «Игровой фильтр».
- Icons are system SF Symbols / Segoe Fluent, not placeholders from the mockup. The version in settings matches on Mac and Windows.

## 1.8.13

- YouTube and Discord are bypassed again if your own IP list has at least one address or a game preset is on. Before, these IPs went into all domain profiles, and the bypass worked only for them.
- The strategy check looks not only at youtube.com but also at the server that serves the video (`rrN---sn-*.googlevideo.com`). Smart mode will not pick a strategy where the video does not load.
- Windows: the IP list mode («Нет», «Загруженный», «Все») reaches the engine again; before, `ipset-all.txt` was always used.
- Lists: «Выбрать файл…» button (Windows and macOS) and pasting several entries at once; domains and IPs are sorted into files automatically. Windows: Game Filter got game presets, the first one is Battlefield 6.
- Strategies, Lua and lists checked against Flowseal zapret-discord-youtube 2.0.0 (tag `2.0.0`): no changes compared to 1.8.12, `tools/sync-flowseal-zapret2.sh` is pinned to the tag.
- Windows: `winws2.exe` from zapret2 v1.0.8 is launched, as stated. Before, a v1.0.7 copy from the shared payload overwrote it on every start. WinDivert did not change.
- macOS: `winws2.exe`, `cygwin1.dll` and WinDivert, which are not needed on Mac, were removed from the payload.
- Windows: if `winws2.exe` crashes on start with code 0xC0000142 (DLL init failed), Nimbus starts it again, up to three attempts. This sometimes broke CI.

## 1.8.12

- The «Все» mode no longer produces an empty ipset: the file contains `0.0.0.0/0` and `::/0`. Because of the empty file the Windows self-test failed and the release did not build.
- Updated panel screenshots.

## 1.8.11

- At 300 pt width the panel no longer cuts off the engine error, the clock, diagnostics counters and the «Применить» button.

## 1.8.10

- macOS: YouTube WS mode loads `wssize-retry.lua` and `wssize-compensate.lua`; otherwise the engine crashes with "wssize_first_retry does not exist".

## 1.8.9

- Windows builds are attached to the release again: `ACTIVE_GAME_UDP.bin` is no longer embedded twice.

## 1.8.8

- Lua no longer crashes if `gettid()` is empty: the random seed uses 0.
- Strategy ALT5 has the Discord Media profile, like the others.

## 1.8.7

- macOS: `utunws2` no longer crashes on Lua start (`gettid` was nil, `bitxor` in `zapret-lib.lua`).
- The error window shows the end of the log, where the real cause is, instead of the first lines of the launch.
- An available update is shown on the main panel, not only in settings.

## 1.8.6

- Main screen: removed the action grid and the gear. «Ещё» is the only place for the test, lists, diagnostics, logs and settings.
- Diagnostics no longer cuts an error in the middle of a line: a short status on the right, and warnings and errors wrap under the name.
- The strategy test starts after switching to «Ещё», not at the same time as the page slide.
- Windows: port 12 is no longer added to WinDivert when the game filter is off.

## 1.8.5

- macOS: `utunws2` no longer requires the divert `--port` (on Apple `BSD` is defined too). Without this the engine printed "Need divert port" and exited right away.

## 1.8.4

- macOS: quotes around `--ipset` paths for `/Library/Application Support/…` («Только списки» mode); otherwise `utunws2` does not start.

## 1.8.3

- macOS: CI builds `utunws2` separately for arm64 and x86_64 and joins them with lipo (fix for release 1.8.2).

## 1.8.2

- macOS: `utunws2` in the release is universal again (arm64 + x86_64), so the engine no longer crashes on Apple Silicon with "Bad CPU type".
- Automatic payload update on launch no longer shows an error if you cancelled the password prompt or the migration failed.

## 1.8.1

- Fixed release publishing on GitHub (macOS is published even if the Windows build fails for a while).
- Windows: correct parsing of `--name="…"` in zapret2 strategies.

## 1.8.0

- Flowseal 2.0 / zapret2 integration: Lua profiles, updated strategies and lists; default YouTube WS mode is `ws-disorder`.
- macOS: `utunws2` engine, automatic payload sync on app launch (`engine-generation`).
- Windows: `winws2.exe` from zapret2 v1.0.8, updated engine argument building.

## 1.7.2

- New «Сигнал» look instead of the Raycast and Minimal Glow themes; light and dark follow the system.
- New dotted N in the menu bar and tray; a wave runs across it during a check, for no more than 20 s.
- Main panel reworked: system fonts, one column, header with «⋯» and settings, actions in a 2×2 grid.
- Discord: voice and screen sharing go through a separate profile by Discord IP addresses, with any strategy.
- CS2: Valve networks no longer go into the bypass and the game filter, which caused lag.

## 1.7.1

- macOS: switching the theme no longer closes the panel; the selected theme applies immediately.
- New N mark in the menu bar, tray and panel header; connection animation.
- Panel height is fixed, pages scroll.
- Simplified main screen and settings: one status, check time, settings in two groups, quit in the footer.
- Higher contrast of labels, warnings and the Minimal Glow theme.
- README shortened, technical notes moved to docs.

## 1.7.0

- Two panel themes: Raycast and Minimal Glow.
- «Тема» item in settings: themes switch without a restart.
- macOS: new menu bar glyph, an arc with a moving dot.
- Windows: launching a second instance brings the already running window to the front.
