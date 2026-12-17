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

---

# Nimbus

Приложение для строки меню macOS и области уведомлений Windows. Запускает zapret, чтобы открывались Discord и YouTube.

<img src="docs/screenshots/macos-dark-main.png" width="320" alt="Nimbus, macOS"> <img src="docs/screenshots/windows-light-main.png" width="320" alt="Nimbus, Windows">

<img src="docs/screenshots/macos-light-window.png" width="645" alt="Nimbus, окно на macOS">

<img src="docs/screenshots/windows-dark-window.png" width="645" alt="Nimbus, окно на Windows">

## Скачать

[Последний релиз](https://github.com/relocpe/Nimbus/releases/latest)

- macOS: `Nimbus-macOS-universal.zip` (Intel и Apple Silicon).
- Windows: `Nimbus-Windows-x64.exe` — один файл, внутри уже есть .NET 8, установка не нужна. `Nimbus-Windows-x64-lite.exe` меньше, но нужен установленный .NET 8 Desktop Runtime.

## Установка

### macOS

macOS 14 или новее.

1. Распакуйте архив и переместите `Nimbus.app` в папку «Программы».
2. Приложение подписано ad-hoc, поэтому при первом запуске macOS его блокирует. Откройте «Системные настройки» → «Конфиденциальность и безопасность» → «Всё равно открыть» или снимите карантин: `xattr -dr com.apple.quarantine /Applications/Nimbus.app`.
3. Нажмите на значок в строке меню, выберите стратегию и включите переключатель. macOS запросит пароль администратора.

### Windows

Windows 10 или 11, 64-бит.

1. Положите `Nimbus-Windows-x64.exe` в постоянную папку (на этот путь ссылаются автозапуск и обновления) и запустите файл. Подтвердите запрос UAC.
2. Если SmartScreen пишет «Система Windows защитила ваш компьютер», нажмите «Подробнее» → «Выполнить в любом случае». Файл не подписан сертификатом.
3. Выберите стратегию и включите переключатель.

## Удаление

macOS: `sudo "/Library/Application Support/ZapretMac/stop.sh"`, затем удалите `/Applications/Nimbus.app`, `/Library/Application Support/ZapretMac`, `/Library/LaunchDaemons/io.github.nimbus.engine.plist`, `/Library/LaunchDaemons/io.github.nimbus.dnsguard.plist` и при желании `~/Library/Application Support/ZapretMac`.

Windows: выключите переключатель или завершите `winws.exe`, затем удалите exe, задачу планировщика `Nimbus` (`schtasks /Delete /TN Nimbus /F`), `C:\ProgramData\Nimbus` и `%APPDATA%\Nimbus`. Отдельного деинсталлятора нет. Драйвер WinDivert может остаться загруженным до перезагрузки.

Сборка, устройство и решение проблем: [docs/](docs/readme.md).

## Лицензия

MIT. Подробности в [LICENSE](LICENSE).

Прокси для Telegram написан по [tg-ws-proxy](https://github.com/Flowseal/tg-ws-proxy) от Flowseal (MIT).
