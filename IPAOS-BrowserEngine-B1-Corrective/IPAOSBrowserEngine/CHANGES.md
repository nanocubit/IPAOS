# v0.1 → v0.2: соответствие замечаниям аудита

Все изменения написаны в исходниках, ни одно не скомпилировано и не запущено.

| ID | Замечание | Что сделано | Статус |
|---|---|---|---|
| AUDIT-01 | Ответ навигации не проверял grant | `usableOrFailPending()` в политике действия и политике ответа; отзыв завершает ожидающую загрузку ошибкой `grantInvalid` | Written, не проверено |
| AUDIT-02 | `recoverByReloading` без механизма загрузки | Стал `async`, идёт через `privileged` и `performLoad` (ожидание, таймаут, ID, отмена); при неудаче остаётся `.processTerminated` | Written, не проверено |
| AUDIT-03 | Пределы недоверенного JSON | Лимит размера 8 МиБ до декодирования; строгие проверки nonce, URL, счётчиков; элементы с недопустимыми role/rawRole/inputType/rect отбрасываются и считаются; те же пределы в JS (rawRole, inputType, href, title) | Written, не проверено |
| AUDIT-04 | `loadTimeout` не ограничен | Диапазон 100 мс … 300 с, иначе `invalidLoadTimeout` | Written, не проверено |
| AUDIT-05 | Redirect guard по `webView.url` | Понижен до страховки в комментарии и README; поведение редиректов остаётся Unresolved | Не закрыто |
| AUDIT-06 | URL-политика не firewall | Документировано в README; фильтрация подресурсов не реализована | Документировано |
| AUDIT-07 | `sensitiveOf` эвристика | Явное ограничение в комментарии скрипта и README; логика не менялась | Документировано |
| AUDIT-08 | Nonce только на пустоту | Модель: 1–64 ASCII-символа (`invalidNonce`); payload страницы: ровно 32 символа `[0-9a-f]` | Written, не проверено |
| AUDIT-09 | Нет теста отзыва grant во время загрузки | `testGrantRevokedDuringLoadFailsLoadAndLocksSession` | Написан, не запущен |
| AUDIT-10 | Нет тестов таймаута и восстановления | `testLoadTimeoutFailsAndNextLoadSucceeds`, `testTerminationFailsPendingLoad`, `testSimulatedTerminationBlocksSnapshotAndRecoveryReloads`, `testLoadTimeoutRangeValidated` (имитация вызова делегата, не настоящая гибель процесса) | Написаны, не запущены |
| Mutation | Слабый скрипт | baseline gate; число выполненных тестов равно числу объявленных; убийца должен быть ожидаемым тестом; сборочная ошибка не считается убийством; SHA-256 до и после | Написан, не запущен |

Новые тесты Linux: формат nonce (payload и модель), лимит размера и длины URL, диапазоны счётчиков, отбрасывание элементов по rect/role/inputType.
Изменённое поведение: невалидный `id` элемента в payload теперь отбрасывает элемент (с учётом в `elementsDroppedOnDecode`), а не падает весь снимок.

# R1–R2: BrowserSession и lifecycle навигации

## R1 — Shared BrowserSession

| Компонент | Изменение | Статус |
|---|---|---|
| `BrowserSession` | Создаёт и удерживает один `WKWebsiteDataStore` и привязку `taskID` для сессии | Реализовано |
| `WKBrowserAdapter(session:)` | Получает хранилище через dependency injection от сессии | Реализовано |
| Compatibility initializer | Создаёт отдельную сессию и сохраняет обратную совместимость | Реализовано |
| Ownership tests | Проверяют shared data store, раздельные сессии и PersonalProfileGrant | Реализовано |

## R2 — Navigation Replacement & Adapter Lifecycle

| Компонент | Изменение | Статус |
|---|---|---|
| Новая навигация | Вытесняет предыдущую загрузку с `navigationSuperseded` | Реализовано |
| `cancelNavigation()` | Завершает текущую загрузку и оставляет адаптер пригодным для следующей навигации | Реализовано |
| `close()` | Идемпотентно завершает pending load, останавливает загрузку, отвязывает делегаты и очищает контекст документа | Реализовано |
| WebKit callbacks | UUID-защита гарантирует, что запоздалая отмена старой загрузки не затрагивает новую | Сохранено |
| Lifecycle tests | Покрывают replacement, отмену, повторный close, операции после close и close во время загрузки | Реализовано |

Проверка: Codemagic build [6b3195002ec2fb6a1d46399e](https://codemagic.io/app/6b2ea4d07ada8f607f74f0a4/build/6b3195002ec2fb6a1d46399e) прошёл зелёным на macOS и iOS Simulator.

# R3: Navigation Completion Semantics — implementation pending CI

| ID | Работа | Статус |
|---|---|---|
| R3-01 | Общий `loadTimeout` для `.user` до `didCommit` и `.agent` до `didFinish`; grant повторно проверяется при timeout | Исправлено в исходниках; CI ещё не запускался |
| R3-02 | Тесты разницы completion modes | Добавлены тесты commit, finish timeout, user commit timeout и recovery |
| R3-03 | Замена `.agent` навигации на `.user` | Добавлен тест |
| R3-04 | Recovery с пользовательской семантикой завершения | Добавлен тест |
| R3-05 | Ошибка после успешного user commit | Добавлен тест, вручную вызывающий поздний `didFail` после завершения continuation |
| R3-06 | Redirect lifecycle и реальные redirect-цепочки | Не исследовано/не проверено; R3 не завершён |

## Simulator follow-up: cancellation lifetime

В присланном Simulator-прогоне тест `testCancelNavigationAllowsNextNavigation` упал при следующей загрузке с `InvalidTransition { phase: idle, targetPhase: failed(deinit) }`. `cancelLoad` отпускал ссылку на `WKNavigation` до вызова `stopLoading()`. Теперь локальная сильная ссылка удерживает navigation до завершения вызова `stopLoading()`. Исправление не проверено повторным CI-прогоном.

Следующий Simulator-прогон выявил тот же lifetime-риск при завершении `.user` на `didCommit` и при отложенном callback после timeout/cancellation: завершение операции не означает завершение WebKit navigation. Активные и заменённые navigation теперь удерживаются до `didFinish`/`didFail`, а тест позднего `didFail` проверяет освобождение только на terminal callback.

После исправления на Simulator прошли `testRecoveryUsesRequestedCompletionMode` и оба `.user` navigation completion теста. Оставшийся `testRecoveryTimeoutDoesNotReturnToLive` получал фактический WebKit `didFail(InvalidTransition)` до timeout; тест теперь подавляет terminal failure callback, чтобы изолированно проверять timeout и сохранение `.processTerminated`.

В отдельном прогоне `testGrantRevokedDuringLoadFailsLoadAndLocksSession` получил `navigationTimedOut` вместо `grantInvalid`: WebKit callback не пришёл до таймаута. Timeout теперь перепроверяет доступ и возвращает ошибку доступа при истёкшем grant; тест использует подавление `didFinish`, чтобы пройти именно по этой ветке.

В Simulator-прогоне от 2026-12-28 упали `testCancelNavigationAllowsNextNavigation` и `testRecoveryTimeoutDoesNotReturnToLive` с `InvalidTransition { phase: idle, targetPhase: failed(deinit) }`. Тестовые флаги подавления terminal callback преждевременно возвращали управление до `releaseNavigation`; теперь callback сначала освобождает завершённый `WKNavigation`, затем при необходимости подавляется обработка результата. Исправление ожидает повторного Simulator-прогона.

Повторный Simulator-прогон подтвердил `testCancelNavigationAllowsNextNavigation`, но завершился с 2 сбоями из 136: `.user` completion и recovery timeout всё ещё получили `InvalidTransition ... failed(deinit)`. Тест `.user` теперь детерминированно подаёт `didCommit`, не полагаясь на реальную загрузку WebKit; освобождение terminal `WKNavigation` удерживает объект до следующего main-actor тика, чтобы не деинициализировать его внутри callback. Recovery timeout нуждается в повторной проверке на Simulator.

Исправление lifecycle после повторного сбоя: отмена, таймаут и завершение процесса переводят навигацию из active-состояния в явный retained/retired набор до вызова `stopLoading()`. `didCommit` теперь валидируется до изменения URL/epoch и игнорирует навигации, которые больше не активны. `close()` не очищает navigation-retention до завершения `stopLoading()`. Таймауты ожидания регистрации тестов увеличены с 5 до 15 секунд для медленного запуска WebKit Simulator.

Повторная проверка закрытия адаптера выявила и устранила вечное retention: `retiredNavigations` очищается после вызова `stopLoading()`, но локальная сильная ссылка сохраняется до завершения вызова закрытия. Добавлена тестовая проверка, что после `close()` retained-навигаций не остаётся.

# R4: Web Content Process Recovery Lifecycle — build passed

| Компонент | Изменение | Статус |
|---|---|---|
| Состояние `.recovering` | Отдельно от `.live`; обычные операции отклоняются с `recoveryInProgress` | Реализовано в исходниках |
| Обычные navigate/reload после termination | Не сбрасывают `.processTerminated`; восстановление доступно только через `recoverByReloading()` | Реализовано в исходниках |
| Recovery completion | `.user` возвращается в `.live` на `didCommit`, `.agent` — на `didFinish`; timeout/cancellation возвращают `.processTerminated`, terminal-состояния вроде `.grantInvalid` сохраняются | Реализовано в исходниках |
| Termination callback | Инвалидирует epoch, завершает pending operation и игнорирует повторные уведомления | Реализовано в исходниках |
| Recovery tests | Проверяют запрет обхода, timeout, cancellation, сохранение сессии и гонку commit/termination | Добавлены; сборочная проверка прошла, результат тестов отдельно не зафиксирован |
| Реальное завершение Web Content Process | Не покрыто симуляционным callback | Не проверено |

# R6.1–R6.2: Document/Frame Identity & Origin Isolation

| Компонент | Изменение | Статус |
|---|---|---|
| Frame identity | Валидатор отклоняет любой `frameID`, кроме `.main`, до остальных проверок; `probe` независимо повторяет frame-проверку fail-closed | Реализовано в исходниках; сохранено без дублирования |
| Origin identity | `BrowserOrigin` использует `URL.host`, нормализует IDN, IPv4/IPv6, регистр scheme/host и стандартные порты; неоднозначные числовые IPv4 отклоняются | Реализовано в исходниках |
| Ссылка и текущий документ | Origin включён в `BrowserElementReference` и `BrowserTabContext`; валидатор сверяет его с URL snapshot/current context, а `probe` — с текущим URL WebKit | Реализовано в исходниках |
| Codable integrity | JSON-декодирование принимает только канонический HTTP(S) tuple origin | Реализовано в исходниках |
| Opaque/unsupported origin | `about:blank` и неподдерживаемые схемы не получают web-origin; валидатор отказывает в выдаче `ValidatedTarget` | Реализовано в исходниках |
| Regression tests | Существующие frame spoofing/origin mismatch tests сохранены; добавлены девять тестов нормализации и Codable | Добавлены; полный пакет требует CI проверки |
| Capability enforcement | `executeDOMAction` остаётся `.unsupported`; эти изменения не включают выполнение действий | Сохранено |

`PersonalProfileGrant` по-прежнему разрешает использование профиля для задачи, но не наделяет сайт полномочиями. `WKContentWorld` остаётся изоляцией пространства скриптов, а не границей безопасности между сайтами.

# R5: Navigation Admission & Redirect Integrity — implementation pending CI

| Компонент | Изменение | Статус |
|---|---|---|
| Action/response admission | Общая WebKit-независимая политика проверяет URL действия и ответа; ответ дополнительно требует поддерживаемый MIME type | Реализовано в исходниках |
| Диагностика блокировок | Записываются URL и тип причины, включая отсутствующий URL и неподдерживаемый MIME type | Реализовано в исходниках |
| Redirect callback | Не использует `webView.url` как границу безопасности; URL ответа проверяется отдельно в response policy callback | Реализовано в исходниках; реальные redirect chains не проверены |
| `target=_blank` | Допустимый запрос фиксируется; второй `WKWebView` не создаётся | Реализовано в исходниках |
| Policy unit tests | Проверяют схемы URL, missing URL, MIME type и приоритет причины без запуска WebKit | Добавлены; CI ещё не запускался |
