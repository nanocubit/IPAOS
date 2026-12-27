# IPAOSBrowserEngine v0.1 — UNVERIFIED

Swift Package: модели идентичности, снимок DOM, ссылки на элементы, валидатор и адаптер WKWebView.
Собрано из частей 1–4 переписки (дек. 2026). **Ничего не компилировалось и не запускалось.**

## Статус

| Область | Статус |
|---|---|
| Модели, идентичность, инварианты снимка | Written, NOT COMPILED |
| Валидатор ссылок | Written, NOT COMPILED |
| Конфигурация сессии, Personal Profile Grant | Written, NOT COMPILED |
| Разбор JSON-контракта (Swift) | Written, NOT COMPILED |
| Скрипт снимка DOM | Written, NOT EXECUTED |
| WKBrowserAdapter | Written, NOT COMPILED под iOS SDK |
| Unit-тесты (Linux) | Written, NOT RUN |
| WebKit-тесты (iOS Simulator) | Written, NOT RUN |
| Проверка мутациями валидатора | Скрипт написан, NOT RUN |
| Физический iPhone | NOT TESTED |
| Исполнитель действий (click/type/submit) | Не реализован (B2) |

## Структура

- `Package.swift` — iOS 17+, macOS 14+, StrictConcurrency.
- `Sources/IPAOSBrowserEngine/` — пакет (WebKit-код под `#if canImport(WebKit)`).
- `Tests/IPAOSBrowserEngineTests/` — тесты; `WebKitSnapshotTests` только при наличии WebKit.
- `Scripts/mutate_validator.py` — проверка мутациями валидатора (Linux/macOS).
- `SHA256SUMS` — хэши файлов пакета.

## Запуск (по порядку)

1. `swift build` и `swift test` — первая компиляция; исправлять реальные ошибки, не маскируя.
2. `python3 Scripts/mutate_validator.py` — все мутанты кроме `duplicate check removed` должны быть убиты.
3. `xcodebuild test -scheme IPAOSBrowserEngine -destination 'platform=iOS Simulator,name=<имя из xcrun simctl list devices>'`.

## Что проверить при первой компиляции

- Сигнатуры WebKit (по памяти): `callAsyncJavaScript(_:arguments:in:contentWorld:)`, асинхронные `decidePolicyFor`
  для действия и ответа, `WKUserScript(source:injectionTime:forMainFrameOnly:in:)`, `evaluateJavaScript(_:in:in:)`.
- Неэскейпируемое замыкание `start` внутри `withTaskCancellationHandler` в `performLoad`.
- Изоляция `@MainActor` в замыканиях `privileged { ... }` и в `Task { ... }` таймаута.
- Самописный `init(from:)` у `BrowserSnapshot` без явного `encode(to:)`.
- Два инициализатора `BrowserElement` (метки `availability:` и `isEnabled:`).
- `navigationResponse.response.url` для `loadHTMLString`: если nil, политика ответа отменит загрузку.

## Unresolved

Поведение серверных редиректов; отмена навигации политикой (какой колбэк вызывается); всплывающие окна и OAuth;
привязка nonce в окне загрузки; восстановление после гибели Web Content Process; изоляция данных
между эфемерными сессиями и профилями; фоновое исполнение (`unverified`); содержимое iframe,
закрытые shadow roots, slot-распределение, `designMode`.

## Принципы

- Содержимое страницы — недоверенные данные.
- Ссылка на элемент ограничена вкладкой, эпохой, nonce документа и снимком; `ValidatedTarget` не Codable.
- Swift-проверка не заменяет проверку на странице в том же JS-вызове, что и действие (B2).
- Профиль обязателен; личный профиль только с действующим grant на конкретную задачу.
