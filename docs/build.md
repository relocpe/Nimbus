# Сборка

```bash
git clone https://github.com/relocpe/Nimbus.git
cd Nimbus
./macos/build.sh
```

Нужны `swiftc`, `clang` и `make`. Результат: `build/macos/Nimbus.app` и архив `dist/Nimbus-macOS-universal.zip`. Сборка подписывается ad-hoc.

Windows-версия (C#/.NET 8, WPF) собирается на Windows с установленным .NET 8 SDK:

```powershell
pwsh ./windows/build.ps1
```

Скрипт скачивает `winws.exe` и WinDivert из релиза zapret с проверкой SHA-256, прогоняет тесты и собирает два файла: `dist/Nimbus-Windows-x64.exe` (работает сразу, .NET ставить не нужно) и `dist/Nimbus-Windows-x64-lite.exe` (меньше, нужен установленный .NET 8 Desktop Runtime). Тег `v*` запускает workflow `Release`, который собирает macOS и обе Windows-сборки и прикладывает их к релизу.
