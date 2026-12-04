# Шахматы PRO (ChessAdvisor iOS)

iOS-приложение на базе `WKWebView` с локальным `chess://` обработчиком для полностью офлайн-работы Stockfish WASM и Web Worker. Собирается в `.ipa` через GitHub Actions для установки через AltStore без Mac.

## Структура проекта

- `ChessAdvisor/AppDelegate.swift` — точка входа приложения.
- `ChessAdvisor/ViewController.swift` — `WKWebView`, локальный `LocalAssetSchemeHandler` (`chess://`), мост буфера обмена (`iosCopy`) и восстановление после перезапуска WebContent.
- `ChessAdvisor/chess_advisor.html`, `chess_advisor.css`, `chess_advisor.js` — интерфейс и шахматный движок.
- `ChessAdvisor/Assets.xcassets/` — иконка приложения и цвет экрана запуска (`LaunchBackground`).
- `ChessAdvisorTests/` — модульные тесты (`XCTest`).
- `project.yml` — конфигурация XcodeGen.
- `.github/workflows/build-ipa.yml` — CI-сборка и тестирование на `macos-15`.

## Получение `.ipa` в GitHub Actions

1. Откройте вкладку **Actions** в репозитории — workflow **Build iOS IPA for AltStore** запускается автоматически при пуше в `main`/`master`, при открытии Pull Request, а также вручную кнопкой **Run workflow**.
2. После успешного прохождения тестов и сборки откройте завершённый запуск и скачайте артефакт **`ChessAdvisor-IPA`** — внутри находится `ChessAdvisor.ipa`.

## Установка через AltStore на iPhone

1. Перешлите `ChessAdvisor.ipa` на iPhone (AirDrop / «Файлы» / Telegram).
2. Откройте **AltStore** → вкладка **My Apps** → нажмите **`+`** → выберите `ChessAdvisor.ipa`.
3. AltStore подпишет приложение вашим Apple ID и установит иконку **Шахматы PRO** на экран «Домой».
4. При использовании бесплатного Apple ID обновляйте подпись в AltStore раз в 7 дней (когда ПК с AltServer и iPhone в одной Wi-Fi сети).

## Локальная сборка (macOS)

```bash
brew install xcodegen
xcodegen generate
open ChessAdvisor.xcodeproj
```
