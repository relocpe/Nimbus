# Сборка

```bash
git clone https://github.com/relocpe/Nimbus.git
cd Nimbus
./macos/build.sh
```

Нужны `swiftc`, `clang`, `make` и LuaJIT для `utunws2` (zapret2):

```bash
brew install luajit
```

Результат: `build/macos/Nimbus.app` и архив `dist/Nimbus-macOS-universal.zip`. Сборка подписывается ad-hoc.

При сборке в `Payload/engine-generation` попадает метка `zapret2-<git>`. После установки новой версии приложения при запуске Nimbus сам синхронизирует `Payload` в `/Library/Application Support/ZapretMac` (запрос пароля администратора) и при необходимости перезапускает движок.

Windows-версия (C#/.NET 8, WPF) собирается на Windows с установленным .NET 8 SDK:

```powershell
pwsh ./windows/build.ps1
```

Стратегии и Lua-скрипты синхронизируются с [Flowseal/zapret-discord-youtube](https://github.com/Flowseal/zapret-discord-youtube) через `./tools/sync-flowseal-zapret2.sh` (zapret2 / Flowseal 2.0).

Скрипт скачивает `winws2.exe` и WinDivert из релиза [zapret2](https://github.com/bol-van/zapret2) с проверкой SHA-256, прогоняет тесты и собирает два файла: `dist/Nimbus-Windows-x64.exe` (работает сразу, .NET ставить не нужно) и `dist/Nimbus-Windows-x64-lite.exe` (меньше, нужен установленный .NET 8 Desktop Runtime). Тег `v*` запускает workflow `Release`, который собирает macOS и обе Windows-сборки и прикладывает их к релизу.
