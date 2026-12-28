# IPAOSBrowserEngine v0.2.1 — B1 validated within tested scope

Swift Package: модели идентичности, снимок DOM, ссылки на элементы, валидатор и адаптер WKWebView.
Версия 0.2 = v0.1 + исправления по source-level аудиту (см. CHANGES.md). B1 прошёл сборки и тесты на macOS и iOS Simulator; ниже приведены логи Codemagic. Это подтверждает только перечисленные проверки, не является гарантией production-безопасности.

> **Важно:** историческая область `browser-engine-b1-v0.2.1-green` сохранена отдельно; R1/R2 зафиксированы последующими зелёными прогоном [6b319500](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b3195002ec2fb6a1d46399e).

## Текущие изменения интеграции

`BrowserSession` создаёт и удерживает `WKWebsiteDataStore` один раз, а также хранит привязанный `taskID` для повторной проверки `PersonalProfileGrant`. Вкладки одной сессии должны создаваться через `WKBrowserAdapter(session:)`; compatibility initializer с `configuration:` создаёт отдельную сессию и подходит только для самостоятельной вкладки. Новая навигация вытесняет предыдущую с ошибкой `navigationSuperseded`; `cancelNavigation()` явно отменяет загрузку. Навигация `.user` ожидает `didCommit`, а `.agent` — `didFinish` или timeout. `close()` идемпотентно завершает ожидающую операцию, останавливает загрузку и отвязывает делегаты, не удаляя данные сессии.

R1 (shared `WKWebsiteDataStore`) и R2 (navigation replacement и adapter lifecycle) прошли сборку и тесты на macOS и iOS Simulator в указанном ниже прогоне R2. Тесты идентичности хранилища не заменяют отдельную проверку фактического обмена cookies в WebKit.

R3: общий timeout навигации и тесты семантики `.user`/`.agent` добавлены в исходники, но ещё не прошли CI. `.user` ожидает `didCommit`, `.agent` — `didFinish`; redirect-цепочки остаются непроверенными, поэтому R3 не считается завершённым.

Последующий Simulator-прогон выявил сбой повторной навигации после отмены (`InvalidTransition ... failed(deinit)`) и то, что истёкший grant маскировался ошибкой timeout. Добавлено удержание `WKNavigation` на время `stopLoading()` и повторная проверка grant при timeout; оба исправления ещё ожидают CI-проверки.

R4 вводит отдельное состояние `.recovering`: обычная навигация и снимки не могут обходить termination, а восстановление возвращает адаптер в `.live` только после соответствующего WebKit callback. Сборочная проверка R4 прошла; статус запуска recovery tests отдельно не зафиксирован. Настоящее завершение Web Content Process на устройстве не проверено.

R5 добавляет WebKit-независимую политику admission для navigation action и response, включая MIME type, и фиксирует причины блокировки. Redirect callback не использует `webView.url` для решения безопасности; допустимость ответа проверяется отдельно. `target=_blank` регистрируется без создания второго `WKWebView`. Изменения и policy unit tests ещё не прошли CI; настоящие redirect chains не проверены.

R6.1–R6.2 добавляют fail-closed проверку `frameID == .main` и сопоставление нормализованного `BrowserOrigin` ссылки, snapshot и текущего контекста. HTTP/HTTPS default ports нормализуются; `about:blank` не получает web-origin. Это не активирует `executeDOMAction`, который остаётся unsupported. `PersonalProfileGrant` не является разрешением на сайт, а `WKContentWorld` не является межсайтовой security boundary. R6.1–R6.2 tests ещё не прошли CI.

Тесты приложения и резолвера запускаются из корня репозитория общей схемой `iPAOS`:

```sh
xcodebuild test -project iPAOS.xcodeproj -scheme iPAOS -destination 'platform=iOS Simulator,name=<simulator>'
```

## Результаты проверки

| Область | Статус |
|---|---|
| macOS `swift build` и `swift test` | Зелёные — [Codemagic browser-engine-b1](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b31766a2ec2fb6a1d462a1e) |
| Сборка и тесты iOS Simulator | Зелёные — [Codemagic browser-engine-b1](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b31766a2ec2fb6a1d462a1e) |
| R1/R2: shared session + navigation replacement + lifecycle | Зелёные — [Codemagic browser-engine-b1](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b3195002ec2fb6a1d46399e) |
| Мутации `BrowserReferenceValidator` | Baseline 21/21; 14/15 мутантов убиты ожидаемыми тестами; единственный ожидаемый выживший — `duplicate check removed`. Неожиданных выживших, недействительных мутантов и убийств не тем тестом нет — [Codemagic browser-engine-mutation](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b3174292ec2fb6a1d4628f6) |
| Физический iPhone | NOT TESTED |
| Исполнитель действий (click/type/submit) | Не реализован (B2); `executeDOMAction` = unsupported |

## Повторный запуск проверок

1. `swift build` и `swift test`.
2. `python3 Scripts/mutate_validator.py`: ожидается baseline 21/21; `duplicate check removed` — ожидаемый выживший.
3. `xcodebuild test -scheme IPAOSBrowserEngine -destination 'platform=iOS Simulator,name=<имя из xcrun simctl list devices>'`.
4. Сверка `SHA256SUMS` с локальными файлами.

## Границы гарантий (читать до интеграции)

- **`BrowserURLPolicy` не сетевой firewall.** Он проверяет адреса навигации верхнего уровня (действие и ответ).
  Подресурсы (изображения, скрипты, XHR/fetch, iframe-документы) этим пакетом не фильтруются.
  Для их ограничения потребуется отдельный механизм (например, `WKContentRuleList`): не реализован, не проверен.
- **`isSensitive` — эвристика** по `type` и `autocomplete`. Это не классификация персональных данных:
  произвольное текстовое поле с личными данными останется `false`. Значения полей скрипт не читает вообще.
- **Редиректы.** `didReceiveServerRedirect...` не используется как security boundary; URL ответа независимо проверяется в `decidePolicyFor navigationResponse`. Поведение на реальных цепочках редиректов не проверено.
- **Отзыв grant** прекращает использование сессии и завершает ожидающую загрузку; данные хранилища не удаляются.
- **Закрытые shadow roots, iframe, slot, `designMode`** не поддержаны; `limitations` сообщает об этом в каждом снимке.
- **Origin:** `BrowserOrigin` сравнивает только HTTP(S) scheme/host/effective port. Opaque origins, включая `about:blank`, не получают web-origin полномочий; межсайтовая изоляция содержимого iframe не реализована.
- **Тесты гибели процесса** используют имитацию вызова делегата, а не настоящее завершение Web Content Process.

## Принципы

- Содержимое страницы: недоверенные данные.
- Ссылка на элемент ограничена вкладкой, эпохой, nonce документа и снимком; `ValidatedTarget` не Codable.
- Swift-проверка не заменяет проверку на странице в том же JS-вызове, что и действие (B2).
- Профиль обязателен; личный профиль только с действующим grant на конкретную задачу.
