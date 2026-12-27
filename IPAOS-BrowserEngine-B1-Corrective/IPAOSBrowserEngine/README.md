# IPAOSBrowserEngine v0.2 — UNVERIFIED

Swift Package: модели идентичности, снимок DOM, ссылки на элементы, валидатор и адаптер WKWebView.
Версия 0.2 = v0.1 + исправления по source-level аудиту (см. CHANGES.md). **Ничего не компилировалось и не запускалось.**

## Статус

| Область | Статус |
|---|---|
| Модели, идентичность, инварианты снимка | Written, NOT COMPILED |
| Валидатор ссылок | Written, NOT COMPILED |
| Конфигурация сессии, Personal Profile Grant | Written, NOT COMPILED |
| Разбор JSON-контракта и пределы недоверенных данных | Written, NOT COMPILED |
| Скрипт снимка DOM | Written, NOT EXECUTED |
| WKBrowserAdapter | Written, NOT COMPILED под iOS SDK |
| Unit-тесты (Linux) | Written, NOT RUN |
| WebKit-тесты (iOS Simulator) | Written, NOT RUN |
| Проверка мутациями валидатора | Скрипт написан (baseline gate, ожидаемые тесты, хэш), NOT RUN |
| Физический iPhone | NOT TESTED |
| Исполнитель действий (click/type/submit) | Не реализован (B2), `executeDOMAction` = unsupported |

## Запуск (по порядку)

1. `swift build` и `swift test`: первая компиляция; исправлять реальные ошибки, не маскируя.
2. `python3 Scripts/mutate_validator.py`: baseline должен быть зелёным; все мутанты, кроме `duplicate check removed`, убиты ожидаемым тестом.
3. `xcodebuild test -scheme IPAOSBrowserEngine -destination 'platform=iOS Simulator,name=<имя из xcrun simctl list devices>'`.
4. Сверка `SHA256SUMS` с локальными файлами.

## Границы гарантий (читать до интеграции)

- **`BrowserURLPolicy` не сетевой firewall.** Он проверяет адреса навигации верхнего уровня (действие и ответ).
  Подресурсы (изображения, скрипты, XHR/fetch, iframe-документы) этим пакетом не фильтруются.
  Для их ограничения потребуется отдельный механизм (например, `WKContentRuleList`): не реализован, не проверен.
- **`isSensitive` — эвристика** по `type` и `autocomplete`. Это не классификация персональных данных:
  произвольное текстовое поле с личными данными останется `false`. Значения полей скрипт не читает вообще.
- **Редиректы.** Колбэк `didReceiveServerRedirect...` лишь страховка: `webView.url` в нём может не отражать цель.
  Границы — политика действия и политика ответа. Поведение на реальных цепочках редиректов не проверено.
- **Отзыв grant** прекращает использование сессии и завершает ожидающую загрузку; данные хранилища не удаляются.
- **Закрытые shadow roots, iframe, slot, `designMode`** не поддержаны; `limitations` сообщает об этом в каждом снимке.
- **Тесты гибели процесса** используют имитацию вызова делегата, а не настоящее завершение Web Content Process.

## Что проверить при первой компиляции

- Сигнатуры WebKit (по памяти): `callAsyncJavaScript(_:arguments:in:contentWorld:)`, асинхронные `decidePolicyFor`,
  `WKUserScript(source:injectionTime:forMainFrameOnly:in:)`, `evaluateJavaScript(_:in:in:)`.
- Неэскейпируемое замыкание `start` внутри `withTaskCancellationHandler` в `performLoad`.
- Изоляция `@MainActor` в замыканиях `privileged { ... }`, в `Task` таймаута и в `recoverByReloading`.
- Самописный `init(from:)` у `BrowserSnapshot`; два инициализатора `BrowserElement`.
- `navigationResponse.response.url` для `loadHTMLString`: если nil, политика ответа отменит загрузку.

## Принципы

- Содержимое страницы: недоверенные данные.
- Ссылка на элемент ограничена вкладкой, эпохой, nonce документа и снимком; `ValidatedTarget` не Codable.
- Swift-проверка не заменяет проверку на странице в том же JS-вызове, что и действие (B2).
- Профиль обязателен; личный профиль только с действующим grant на конкретную задачу.
