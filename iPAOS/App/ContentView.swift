import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var runtime: AgentRuntime
    @State private var prompt = "Сравни два подхода к решению задачи и перечисли риски."
    @State private var shortcutName = "iPAOS ChatGPT"
    @State private var provider: Provider = .chatGPT

    var body: some View {
        NavigationStack {
            Form {
                taskSection
                executionSection
                resultSection
                ledgerSection
                callbackSection
            }
            .navigationTitle("iPAOS v0.3")
        }
    }

    // MARK: Задание

    private var taskSection: some View {
        Section("Задание") {
            TextEditor(text: $prompt)
                .frame(minHeight: 130)
            Picker("Провайдер", selection: $provider) {
                ForEach(Provider.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .onChange(of: provider) { _, newValue in
                if shortcutName.isEmpty
                    || shortcutName == Provider.chatGPT.defaultShortcutName
                    || shortcutName == Provider.claude.defaultShortcutName {
                    shortcutName = newValue.defaultShortcutName
                }
            }
            TextField("Название команды Shortcuts", text: $shortcutName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    // MARK: Исполнение

    private var executionSection: some View {
        Section("Исполнение") {
            if runtime.pendingTask != nil {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(inFlightLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button("Прервать ожидание", role: .destructive) {
                    runtime.abortPending()
                }
            } else {
                Button {
                    runtime.dispatch(prompt: prompt, provider: provider, shortcutName: shortcutName)
                } label: {
                    Label("Передать в AI-приложение", systemImage: "arrow.up.forward.app")
                }
                .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Text("iPAOS открывает Shortcuts по x-callback-url и ждёт два независимых подтверждения: result (текст ответа) и done (факт завершения шортката).")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var inFlightLabel: String {
        switch runtime.lastTaskState {
        case .prepared:
            return "Задача подготовлена…"
        case .handedOff:
            return "Ожидаем ответ от \(runtime.pendingTask?.provider.title ?? "модели")…"
        case .resultReceived:
            return "Текст получен, ждём подтверждение done…"
        default:
            return "Задача в работе…"
        }
    }

    // MARK: Результат

    private var resultSection: some View {
        Section("Последний результат") {
            if let state = runtime.lastTaskState {
                Text("Состояние задачи: \(stateTitle(state))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let result = runtime.lastResult {
                Text(result)
                    .textSelection(.enabled)
            } else {
                Text("Ответ ещё не получен.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func stateTitle(_ state: TaskState) -> String {
        switch state {
        case .prepared: return "подготовлена"
        case .handedOff: return "передана в Shortcuts"
        case .resultReceived: return "текст получен"
        case .completed: return "завершена (result + done)"
        case .completedNoPayload: return "завершена без текста"
        case .failed: return "ошибка"
        case .cancelled: return "отменена"
        case .timedOut: return "таймаут"
        case .aborted: return "прервана вручную"
        }
    }

    // MARK: Журнал

    private var ledgerSection: some View {
        Section("Журнал доказательств") {
            if runtime.events.isEmpty {
                Text("Событий пока нет.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(runtime.events.reversed()) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event.kind).font(.headline)
                        Text(event.detail).font(.subheadline)
                        HStack(spacing: 6) {
                            Text(event.timestamp.formatted(date: .abbreviated, time: .standard))
                            if let task = event.task {
                                Text("task=…\(task.suffix(6))")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
            }
            Button("Очистить журнал", role: .destructive) {
                runtime.clearEvents()
            }
        }
    }

    // MARK: Контракт колбэков

    private var callbackSection: some View {
        Section("Callback") {
            Text("ipaos://result?task=…&status=ok&text=URL_ENCODED")
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Text("ipaos://done|cancelled|failed?task=…")
                .font(.caption.monospaced())
                .textSelection(.enabled)
            Text("done, cancelled и failed открывает сама система Shortcuts по x-callback-url; result — последний шаг вашей команды.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
