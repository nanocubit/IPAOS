# iPAOS — iPhone Agent OS

Нативное SwiftUI-приложение (v0.3), проверяющее один канал исполнения:

```
iPAOS → Shortcuts (x-callback-url) → Ask ChatGPT / Ask Claude → ipaos://result → iPAOS (+ done/cancelled/failed от системы Shortcuts)
```

v0.3 превращает передачу текста из v0.2 в полноценный протокол: корреляция задач, защита колбэков от подделки, два независимых подтверждения и персистентный журнал доказательств.

**Статус:** компиляция подтверждена зелёной сборкой Codemagic (workflow `ios-ipaos`, mac_mini_m2, unsigned Simulator build). Установка на iPhone и device-тесты протокола пока не выполнялись. Приложение не получает произвольный доступ к интерфейсам других приложений.

## Структура репозитория

```
iPAOS.xcodeproj/                нативный Xcode-проект + shared scheme
iPAOS/App/iPAOSApp.swift        точка входа; onOpenURL → AgentRuntime
iPAOS/App/ContentView.swift     UI: задание, состояние, результат, журнал
iPAOS/Core/AgentRuntime.swift   TaskState, dispatch, колбэки, watchdog 180 c, RFC 3986
iPAOS/Core/Provider.swift       ChatGPT / Claude: expectedAction, имена команд
iPAOS/Core/EventLedger.swift    персистентный evidence-ledger.jsonl (JSON Lines)
iPAOS/Info.plist                полный набор ключей + URL scheme ipaos
codemagic.yaml                  CI: unsigned Simulator build (mac_mini_m2)
PROJECT_STATUS.md               чек-лист готовности v0.3
research/                       исследовательские пакеты R-программы iPAOS
```

## research/

Каталог исследовательских пакетов программы R2.2b. Первый пакет — **AXFreefallA4**: исполняемая реконструкция механизмов Accessibility проекта Freefall (`walidboulanouar/freefall`, pin `a85dec9`, MIT), 13 исходников и 48 тестов реконструкции; статус NOT EXECUTED, находки классифицированы Observed / Reconstructed / Assumption / Unresolved. Границы утверждений — в [research/R2.2b_A4_Freefall/AXFreefallA4/docs/A4_DETERMINATIONS.md](research/R2.2b_A4_Freefall/AXFreefallA4/docs/A4_DETERMINATIONS.md).

## Что нового в v0.3

- **task_id (one-time nonce)** для каждой задачи: dispatch и callback строго коррелированы; колбэки с чужим или отсутствующим task отклоняются (`CALLBACK_REJECTED`) — защита от спуфинга `ipaos://` любым процессом или веб-страницей.
- **x-callback-url**: Shortcuts сама открывает `x-success` (`done`), `x-cancel`, `x-error` по факту завершения шортката. Факт завершения подтверждает платформа, а не последний шаг команды (инвариант Driver Independence).
- **Диагностическая матрица**: result + done = успех; done без result = шорткат дошёл до конца, но канал исполнения не вернул текст (например, Ask ChatGPT недоступен в регионе); cancelled / failed / timeout — явные состояния вместо вечного «handoff accepted».
- **Состояние задачи и watchdog 180 с**: машина состояний TaskState, индикатор ожидания, кнопка «Прервать ожидание».
- **Персистентный журнал доказательств**: `Documents/evidence-ledger.jsonl`, append-only JSON Lines. События переживают перезапуск приложения — первая реализация Event Ledger.
- **Исправлен Info.plist**: добавлено стандартное ядро ключей (`CFBundleExecutable`, `CFBundleIdentifier`, `CFBundleShortVersionString` и др.). Без него при `GENERATE_INFOPLIST_FILE = NO` приложение не устанавливается (missing or invalid CFBundleExecutable) — это был блокер v0.2.
- **Side-канал буфера обмена** для длинных ответов: `ipaos://result?task=…&via=clipboard&len=…`.
- **Strict RFC 3986-кодирование** всех параметров x-callback-url, включая вложенные URL: URLComponents не кодирует `?` и `/` внутри значений query, поэтому кодирование выполнено явно.

Задачи выполняются по одной (single-flight): кнопка отправки заблокирована, пока активная задача не завершится, не будет отменена или не истечёт watchdog.

## Протокол v0.3

```
iPAOS                        Shortcuts                    ChatGPT / Claude
  | x-callback-url run-shortcut  |                            |
  |   name=iPAOS ChatGPT          |                            |
  |   input=text&text={"schema":1,"task":"T","prompt":"..."}   |
  |   x-success=ipaos://done?task=T                            |
  |   x-cancel=ipaos://cancelled?task=T                        |
  |   x-error=ipaos://failed?task=T                            |
  |----------------------------------------------------------->|
  |                               |  Get Dictionary from Input |
  |                               |  Ask ChatGPT(prompt) ----->|
  |                               |<---------- ответ           |
  | ipaos://result?task=T&status=ok&text=<URL-encoded>          |
  |<------------------------------|  (последний шаг команды)   |
  | ipaos://done?task=T           |  (сама Shortcuts, после завершения всех шагов)
  |<------------------------------|                            |
```

iPAOS сливает оба колбэка по task:

| Что пришло | Событие | Диагноз |
|---|---|---|
| `result`, затем `done` | `RESULT_RECEIVED`, `TASK_COMPLETED` | Полный успех |
| `done` без `result` | `DONE_WITHOUT_RESULT` | Шорткат выполнился, но текст не вернул: сломан канал исполнения (например, действие Ask ChatGPT недоступно), не транспорт |
| `cancelled` | `TASK_CANCELLED` | Выполнение отменено |
| `failed` (опц. `errorMessage`) | `TASK_FAILED` | Шорткат упал |
| ничего за 180 с | `RESULT_TIMEOUT` | Шорткат не запустился или завис; если текст был получен — шорткат без последнего шага Open URL |
| чужой/пустой task | `CALLBACK_REJECTED` | Спуфинг или команда старого формата — доказательство не принимается |

## Сборка и установка на iPhone

1. Откройте `iPAOS.xcodeproj` в Xcode (актуальная версия, Mac App Store).
2. Target `iPAOS` → **Signing & Capabilities**: выберите свою Team (Personal Team допустима) и включите Automatically manage signing.
3. Измените Bundle Identifier `com.example.ipaos` на уникальный, например `com.<ваш-домен>.ipaos`.
4. Подключите iPhone кабелем, подтвердите Trust This Computer; при необходимости включите Developer Mode (Settings → Privacy & Security → Developer Mode).
5. Выберите iPhone как Run Destination и нажмите Run.

Минимальная версия iOS — 17.0. Callback URL scheme `ipaos` зарегистрирован в `Info.plist`; версия 0.3.0 подставляется из `MARKETING_VERSION`.

### Облачная проверка компиляции (Codemagic)

`codemagic.yaml` выполняет unsigned Simulator build: workflow `ios-ipaos`, инстанс mac_mini_m2, лимит 30 минут; артефакт — `.app` для Simulator. `iPAOS.xcodeproj` лежит в корне репозитория, поэтому конфигурация работает как есть:

1. Откройте [codemagic.io](https://codemagic.io) → **Sign in with GitHub** → **Add application** → выберите репозиторий `IPAOS`.
2. Тип проекта — **Other**; Codemagic найдёт `codemagic.yaml` и предложит workflow `ios-ipaos`.
3. Ветка — `main`, запуск сборки. Бесплатные 250 минут mac_mini_m2 в месяц покрывают этот workflow с запасом.
4. Успешная сборка ≠ установка на iPhone: она проверяет компиляцию. Для установки на устройство отдельно настраивается Apple signing (Personal Team, профили живут 7 дней).

## Настройка команд Shortcuts (протокол v0.3)

Создайте команду с именем **iPAOS ChatGPT** (для Claude — второй командой **iPAOS Claude**, отличие только в действии):

1. **Получить входные данные Shortcut** (Receive [Text] input from / Get Shortcut Input) — тип входа: Текст.
2. **Получить словарь из входных данных** (Get Dictionary from Input). Входная строка — JSON-конверт вида `{"schema":1,"prompt":"...","task":"UUID"}`.
3. **Получить значение словаря** — ключ `task` → действие **Установить переменную** (Set Variable), имя `TaskID`.
4. **Получить значение словаря** — ключ `prompt`. Это текст задания для модели.
5. Действие **Ask ChatGPT** с этим текстом.
6. Получить результат действия.
7. Сформировать URL `ipaos://result` одним из способов:
   - Действие **URL** с query-параметрами (если версия Shortcuts позволяет добавлять параметры структурно): `task` = переменная `TaskID`, `status` = `ok`, `text` = ответ — кодирование выполнится само;
   - либо действие **Текст**: `ipaos://result?task=<TaskID>&status=ok&text=`, затем действие **URL Encode** (Encode URL) над ответом, затем добавить закодированный ответ к тексту.
8. **Open URLs** (Открыть URL).

Названия действий и их доступность зависят от версии iOS, региона и аккаунта. Если действия Get Dictionary from Input или Ask ChatGPT не отображаются, этот канал на устройстве пока не подтверждён.

**Не запускайте команду из самого приложения Shortcuts для проверки**: без x-callback-параметров колбэк не содержит task и iPAOS корректно отклонит его с `CALLBACK_REJECTED`. Проверяйте только кнопкой в iPAOS.

### Опционально: канал буфера обмена для длинных ответов

URL с ответом в несколько тысяч символов может упереться в лимиты действия Open URLs. Надёжная ветка: после шага 6 посчитать символы (действие **Count** → Characters) → **If** длина больше 4000 → **Copy to Clipboard** → URL `ipaos://result?task=<TaskID>&status=ok&via=clipboard&len=<Count>` → Open URLs; иначе обычные шаги 7–8. iPAOS прочитает буфер при возврате в приложение; iOS 16+ покажет штатный запрос доступа к буферу обмена.

## Первый тест

1. Откройте iPAOS, выберите ChatGPT, проверьте имя команды `iPAOS ChatGPT`.
2. Нажмите «Передать в AI-приложение».
3. Журнал покажет `DISPATCH_PREPARED`, `DISPATCH_OPENED`, `SHORTCUTS_HANDOFF_ACCEPTED` — пока только факт передачи.
4. Откроется Shortcuts и выполнит команду; при необходимости подтвердите запуск.
5. iPAOS получит `ipaos://result` (текст) и затем `ipaos://done` (подтверждение Shortcuts).
6. Успех: `RESULT_RECEIVED`, затем `TASK_COMPLETED`, состояние «завершена (result + done)», ответ на экране.

`SHORTCUTS_HANDOFF_ACCEPTED`, как и раньше, означает только приём открытия URL — не ответ модели.

## Безопасность

- `task` — одноразовый nonce: принимаются только колбэки по активной задаче; повторные, поздние и подделанные отклоняются.
- Не передавайте пароли, токены, платёжные данные: промпт уходит в ChatGPT/Claude, колбэки проходят через URL и (в clipboard-ветке) через буфер обмена.
- Журнал доказательств хранится локально в Documents приложения.
- Репозиторий публичный: не коммитьте сертификаты, ключи, токены и Apple ID — для этой сборки они не требуются.

## Ограничения v0.3

- x-callback-url в некоторых версиях iOS ведёт себя нестандартно: возможна пауза до возврата в Shortcuts, потеря `x-success` при сворачивании. Watchdog 180 с закрывает зависшие задачи — фактическое поведение фиксируйте в журнале и сообщайте для корректировки протокола.
- Не реализовано: автоматическое создание команд, обнаружение установленных приложений, API-каналы моделей, OCR/screenshot capture, фоновое выполнение, автоматическая проверка истинности ответа (Oracle).

## История версий

- **v0.3** — task-корреляция (nonce), x-callback-url с платформенным подтверждением, TaskState + watchdog, персистентный Event Ledger, clipboard side-channel, фиксы Info.plist, strict RFC 3986.
- **v0.2** — полноценный Xcode project, shared scheme, codemagic workflow.
- **v0.1** — первый срез: Shortcuts → Ask ChatGPT/Claude → `ipaos://result`.
