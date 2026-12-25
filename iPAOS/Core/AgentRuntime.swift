import Foundation
import Combine
import UIKit

/// Состояние одной задачи канала Shortcuts.
enum TaskState: String, Codable {
    case prepared           // задача создана, URL ещё не открыт
    case handedOff          // iOS приняла открытие x-callback-url
    case resultReceived     // получен ipaos://result
    case completed          // result + done: полный успех
    case completedNoPayload // done без result: шорткат дошёл до конца, но текст не вернул
    case failed             // Shortcuts открыла x-error
    case cancelled          // Shortcuts открыла x-cancel
    case timedOut           // истёк watchdog
    case aborted            // ожидание прервано вручную в iPAOS
}

struct ActiveTask {
    let id: String          // UUID, one-time nonce
    let provider: Provider
    let shortcutName: String
    let promptChars: Int
    var state: TaskState
    var startedAt: Date
}

/// Строгое кодирование по RFC 3986.
///
/// URLComponents не кодирует `?` и `/` внутри значений query, а в параметры
/// x-success / x-cancel / x-error вкладываются целые URL (ipaos://done?task=...),
/// поэтому все значения кодируются вручную: каждый байт вне unreserved-набора
/// переводится в percent-encoding. Это гарантирует, что вложенные URL и текст
/// задания доедут до Shortcuts без искажений.
enum RFC3986 {
    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}

/// JSON-конверт, передаваемый в команду Shortcuts как текстовый input.
/// Шорткат разбирает его действием Get Dictionary from Input и достаёт
/// `prompt` для модели и `task` для обязательного возврата в колбэке.
struct JSONEnvelope: Codable {
    let schema: Int
    let task: String
    let prompt: String

    init(task: String, prompt: String) {
        self.schema = 1
        self.task = task
        self.prompt = prompt
    }

    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self),
              let string = String(data: data, encoding: .utf8), !string.isEmpty else {
            return ""
        }
        return string
    }
}

@MainActor
final class AgentRuntime: ObservableObject {
    /// Сколько секунд ждём result/done, прежде чем пометить задачу таймаутом.
    static let watchdogInterval: TimeInterval = 180

    @Published private(set) var lastResult: String?
    @Published private(set) var lastTaskState: TaskState?
    @Published private(set) var pendingTask: ActiveTask?
    @Published private(set) var events: [EvidenceEvent] = []

    private let ledger = EventLedger()
    private var watchdog: DispatchWorkItem?

    init() {
        events = ledger.readLast()
        if !events.isEmpty {
            append("LEDGER_RESTORED", "Восстановлено \(events.count) событий из evidence-ledger.jsonl.")
        }
    }

    // MARK: Dispatch

    func dispatch(prompt: String, provider: Provider, shortcutName: String) {
        let cleanPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrompt.isEmpty else { return }
        guard pendingTask == nil else {
            append("DISPATCH_REJECTED", "Уже есть активная задача; дождитесь её завершения или прервите ожидание.")
            return
        }

        let taskID = UUID().uuidString
        let task = ActiveTask(id: taskID,
                              provider: provider,
                              shortcutName: shortcutName,
                              promptChars: cleanPrompt.count,
                              state: .prepared,
                              startedAt: Date())
        pendingTask = task
        lastTaskState = .prepared
        append("DISPATCH_PREPARED",
               "provider=\(provider.title); shortcut=\(shortcutName); prompt_chars=\(task.promptChars); task=\(taskID)")

        let envelope = JSONEnvelope(task: taskID, prompt: cleanPrompt)
        guard !envelope.json.isEmpty else {
            append("DISPATCH_ERROR", "Не удалось сериализовать JSON-конверт задания.")
            pendingTask = nil
            return
        }

        // x-callback-url: сама Shortcuts откроет x-success / x-cancel / x-error
        // по факту завершения шортката — независимо от его последнего шага.
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "x-callback-url"
        components.path = "/run-shortcut"
        components.percentEncodedQuery = [
            "name=\(RFC3986.encode(shortcutName))",
            "input=text",
            "text=\(RFC3986.encode(envelope.json))",
            "x-success=\(RFC3986.encode("ipaos://done?task=\(taskID)"))",
            "x-cancel=\(RFC3986.encode("ipaos://cancelled?task=\(taskID)"))",
            "x-error=\(RFC3986.encode("ipaos://failed?task=\(taskID)"))"
        ].joined(separator: "&")

        guard let url = components.url else {
            append("DISPATCH_ERROR", "Не удалось построить Shortcuts URL.")
            pendingTask = nil
            return
        }

        append("DISPATCH_OPENED", "Открываю \(provider.title) через x-callback-url (команда «\(shortcutName)»).")
        UIApplication.shared.open(url) { [weak self] success in
            Task { @MainActor in
                guard let self else { return }
                if success {
                    self.updatePending { $0.state = .handedOff }
                    self.lastTaskState = .handedOff
                    self.append("SHORTCUTS_HANDOFF_ACCEPTED",
                                "iOS приняла открытие. Это не означает, что модель ответила: ожидаем result и done по task=\(taskID).")
                    self.startWatchdog(taskID: taskID)
                } else {
                    self.append("SHORTCUTS_HANDOFF_FAILED",
                                "iOS не смогла открыть Shortcuts URL. Проверьте, что установлено приложение «Команды».")
                    self.finishTask(state: .failed,
                                    eventKind: "TASK_FAILED",
                                    detail: "Открытие Shortcuts не состоялось (task=\(taskID)).")
                }
            }
        }
    }

    // MARK: Callback handling

    func handleCallback(_ url: URL) {
        guard url.scheme?.lowercased() == "ipaos" else {
            append("CALLBACK_IGNORED", "Не iPAOS URL: \(url.absoluteString)")
            return
        }
        let host = url.host?.lowercased() ?? ""
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let status = items.first(where: { $0.name == "status" })?.value

        guard let taskID = items.first(where: { $0.name == "task" })?.value else {
            append("CALLBACK_REJECTED",
                   "ipaos://\(host) без параметра task. Обновите команды Shortcuts до протокола v0.3 (JSON-конверт с task).")
            return
        }
        guard let pending = pendingTask, pending.id == taskID else {
            append("CALLBACK_REJECTED",
                   "ipaos://\(host): task=\(taskID) не совпадает с активной задачей \(pendingTask?.id ?? "—"). Колбэк отклонён (защита от подделки и поздних ответов).")
            return
        }

        switch host {
        case "result":
            if lastTaskState == .resultReceived {
                append("RESULT_DUPLICATE", "Повторный ipaos://result по task=\(taskID); игнорирую.")
            } else {
                handleResultCallback(items: items, status: status)
            }
        case "done":
            if lastTaskState == .resultReceived {
                finishTask(state: .completed,
                           eventKind: "TASK_COMPLETED",
                           detail: "Текст получен и подтверждён завершением шортката: result + done по task=\(taskID).")
            } else {
                finishTask(state: .completedNoPayload,
                           eventKind: "DONE_WITHOUT_RESULT",
                           detail: "Шорткат завершился (done), но текст не вернул — например, действие \(pending.provider.expectedAction) недоступно в этой версии/регионе. Сломан канал исполнения, не транспорт (task=\(taskID)).")
            }
        case "cancelled":
            finishTask(state: .cancelled,
                       eventKind: "TASK_CANCELLED",
                       detail: "Shortcuts сообщила об отмене выполнения (x-cancel), task=\(taskID).")
        case "failed":
            let message = items.first(where: { $0.name == "errorMessage" })?.value
            finishTask(state: .failed,
                       eventKind: "TASK_FAILED",
                       detail: "Shortcuts сообщила об ошибке шортката (x-error), task=\(taskID)\(message.map { "; \($0)" } ?? "").")
        default:
            append("CALLBACK_IGNORED", "Неизвестный endpoint ipaos://\(host).")
        }
    }

    private func handleResultCallback(items: [URLQueryItem], status: String?) {
        let via = items.first(where: { $0.name == "via" })?.value
        let declaredLen = items.first(where: { $0.name == "len" })?.value

        if via == "clipboard" {
            guard let clipboardText = UIPasteboard.general.string, !clipboardText.isEmpty else {
                append("RESULT_CLIPBOARD_EMPTY",
                       "Колбэк via=clipboard, но буфер обмена пуст. Скопируйте ответ в шорткате и повторите.")
                return
            }
            acceptResult(text: clipboardText, source: "буфер обмена", declaredLen: declaredLen)
            return
        }

        guard let text = items.first(where: { $0.name == "text" })?.value, !text.isEmpty else {
            append("RESULT_EMPTY",
                   "ipaos://result пришёл без текста ответа; status=\(status ?? "unspecified").")
            return
        }
        acceptResult(text: text, source: "URL", declaredLen: nil)
    }

    private func acceptResult(text: String, source: String, declaredLen: String?) {
        var note = ""
        if let declaredLen, let expected = Int(declaredLen), expected != text.count {
            note = " (в колбэке заявлено \(expected) символов, в тексте \(text.count); сверка не сошлась, принимаю как есть)"
        }
        updatePending { $0.state = .resultReceived }
        lastResult = text
        lastTaskState = .resultReceived
        append("RESULT_RECEIVED",
               "Получено \(text.count) символов из \(source)\(note). Ожидаем done для подтверждения завершения.")
    }

    // MARK: Watchdog / abort

    private func startWatchdog(taskID: String) {
        watchdog?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, let pending = self.pendingTask, pending.id == taskID else { return }
                let seconds = Int(Self.watchdogInterval)
                switch pending.state {
                case .prepared, .handedOff:
                    self.finishTask(state: .timedOut,
                                    eventKind: "RESULT_TIMEOUT",
                                    detail: "За \(seconds) c не получено ни result, ни done (task=\(taskID)). Шорткат, вероятно, не запустился или завис.")
                case .resultReceived:
                    self.finishTask(state: .timedOut,
                                    eventKind: "RESULT_TIMEOUT",
                                    detail: "Текст получен, но done не пришёл за \(seconds) c (task=\(taskID)). Возможно, шорткат без последнего шага Open URL.")
                default:
                    break
                }
            }
        }
        watchdog = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.watchdogInterval, execute: item)
    }

    func abortPending() {
        guard let pending = pendingTask else { return }
        watchdog?.cancel()
        append("TASK_ABORTED",
               "Ожидание прервано в iPAOS, task=\(pending.id). Поздние колбэки этой задачи будут отклонены.")
        pendingTask = nil
        lastTaskState = .aborted
    }

    // MARK: Ledger

    func clearEvents() {
        events.removeAll()
        ledger.clear()
        append("LEDGER_CLEARED", "Журнал очищен; evidence-ledger.jsonl перезаписан.")
    }

    // MARK: Private helpers

    private func updatePending(_ mutate: (inout ActiveTask) -> Void) {
        guard var task = pendingTask else { return }
        mutate(&task)
        pendingTask = task
    }

    private func finishTask(state: TaskState, eventKind: String, detail: String) {
        watchdog?.cancel()
        append(eventKind, detail)
        lastTaskState = state
        pendingTask = nil
    }

    private func append(_ kind: String, _ detail: String) {
        let event = EvidenceEvent(kind: kind, detail: detail, task: pendingTask?.id)
        events.append(event)
        ledger.append(event)
    }
}
