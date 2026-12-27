// BrowserAdapterState и BrowserAdapterError находятся в BrowserModels.swift.
#if canImport(WebKit)
import Foundation
import WebKit

/// Честная декларация: ничего из перечисленного не подтверждено испытаниями.
/// Исполнитель действий (B2) не реализован. Фоновое исполнение не проверялось (BROWSER-10).
public enum WKBrowserAdapterInfo {
    public static let capabilities = BrowserAdapterCapabilities(
        adapter: .wkWebView,
        levels: [
            .navigate: .unverified,
            .inspectDOM: .unverified,
            .captureSnapshot: .unverified,
            .executeDOMAction: .unsupported,
            .backgroundPageExecution: .unverified
        ])
}

@MainActor
public final class WKBrowserAdapter: NSObject, WKNavigationDelegate, WKUIDelegate {
    // MARK: Состояние

    /// Публичен только для встраивания в интерфейс; тесты и внутренние операции используют швы ниже.
    public let webView: WKWebView
    public let tabID: BrowserTabID
    public let sessionConfiguration: BrowserSessionConfiguration

    public private(set) var documentEpoch = DocumentEpoch(rawValue: 0)
    public private(set) var state: BrowserAdapterState = .live
    public private(set) var lastCommittedURL: URL?
    public private(set) var blockedNavigations: [URL] = []
    public private(set) var popupRequests: [URL] = []
    public private(set) var lastNavigationError: String?

    /// Допустимый диапазон таймаута загрузки.
    public static let minLoadTimeout: Duration = .milliseconds(100)
    public static let maxLoadTimeout: Duration = .seconds(300)

    private let taskID: String?
    private let loadTimeout: Duration
    private let clock: @MainActor () -> Date
    private let isolatedWorld = WKContentWorld.world(name: "com.nanocubit.ipaos.browser.snapshot.v2")

    /// Связывает текущую эпоху с реальным экземпляром документа (nonce страницы).
    private var boundNonce: DocumentNonce?

    private struct PendingLoad {
        let id: UUID
        let continuation: CheckedContinuation<Void, Error>
        let timeout: Task<Void, Never>
    }
    private var pendingLoad: PendingLoad?
    private var activeNavigation: WKNavigation?

    // Тестовые швы (доступны через @testable import).
    internal var testHookLoadRegistered: (@MainActor () -> Void)?
    internal var cancelScheduler: (@escaping @MainActor @Sendable () -> Void) -> Void = { work in
        Task { @MainActor in work() }
    }

    #if DEBUG
    /// Имитирует пропажу колбэка didFinish (для проверки таймаута).
    internal var testSuppressFinish = false
    #endif

    public var currentContext: BrowserTabContext? {
        boundNonce.map { BrowserTabContext(tabID: tabID, documentEpoch: documentEpoch, documentNonce: $0) }
    }

    // MARK: Создание

    /// Профиль обязателен (значения по умолчанию нет). Для .personal требуется действующий grant на эту задачу.
    public init(
        tabID: BrowserTabID = BrowserTabID(),
        configuration: BrowserSessionConfiguration,
        taskID: String? = nil,
        loadTimeout: Duration = .seconds(60),
        clock: @escaping @MainActor () -> Date = { Date() }
    ) throws {
        guard loadTimeout >= Self.minLoadTimeout, loadTimeout <= Self.maxLoadTimeout else {
            throw BrowserAdapterError.invalidLoadTimeout
        }
        self.tabID = tabID
        self.sessionConfiguration = configuration
        self.taskID = taskID
        self.loadTimeout = loadTimeout
        self.clock = clock

        let controller = WKUserContentController()
        let wkConfiguration = WKWebViewConfiguration()
        wkConfiguration.websiteDataStore = try configuration.makeDataStore(taskID: taskID, now: clock())
        wkConfiguration.userContentController = controller
        self.webView = WKWebView(frame: .zero, configuration: wkConfiguration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self

        // Фреймы пока не поддержаны: скрипт ставится только в главный фрейм.
        controller.addUserScript(WKUserScript(
            source: DOMSnapshotScript.installer,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: isolatedWorld))
    }

    // MARK: Привилегированные операции

    /// Любая операция, использующая сессию, проходит через эту обёртку: проверка до и после.
    /// Будущий исполнитель действий (B2) обязан пользоваться ею же.
    private func privileged<T>(_ body: () async throws -> T) async throws -> T {
        try requireUsable()
        let result = try await body()
        try requireUsable()
        return result
    }

    private func requireUsable() throws {
        do { try sessionConfiguration.validate(forTaskID: taskID, at: clock()) }
        catch { state = .grantInvalid }      // доступ прекращён; данные хранилища не удаляются
        switch state {
        case .live: return
        case .processTerminated: throw BrowserAdapterError.processTerminated
        case .epochExhausted: throw BrowserAdapterError.epochExhausted
        case .grantInvalid: throw BrowserAdapterError.grantInvalid
        }
    }

    /// Отзыв доступа относится ко всей сессии, а не к одной навигации: ожидающая загрузка завершается ошибкой сразу.
    private func usableOrFailPending() -> Bool {
        do { try requireUsable(); return true }
        catch {
            if let id = pendingLoad?.id { cancelLoad(id: id, error: error) }
            return false
        }
    }

    private func advanceEpoch() {
        boundNonce = nil
        if let next = documentEpoch.successor() { documentEpoch = next } else { state = .epochExhausted }
    }

    // MARK: Навигация

    public func navigate(to url: URL) async throws {
        try await privileged {
            guard BrowserURLPolicy.isAllowed(url) else { throw BrowserAdapterError.unsupportedURLScheme }
            try await performLoad { self.webView.load(URLRequest(url: url)) }
        }
    }

    public func loadHTMLString(_ html: String, baseURL: URL? = nil) async throws {
        try await privileged {
            if let baseURL, !BrowserURLPolicy.isAllowed(baseURL) { throw BrowserAdapterError.unsupportedURLScheme }
            try await performLoad { self.webView.loadHTMLString(html, baseURL: baseURL) }
        }
    }

    /// После гибели Web Content Process: перезагрузка создаёт процесс заново; эпоха сменится на commit.
    /// Использует общий механизм загрузки: ожидание завершения, таймаут, идентификатор, отмена.
    /// Возвращается после завершения перезагрузки; при неудаче сессия остаётся в состоянии .processTerminated.
    public func recoverByReloading() async throws {
        guard state == .processTerminated else { return }
        state = .live
        do {
            try await privileged { try await performLoad { self.webView.reload() } }
        } catch {
            if state == .live { state = .processTerminated }
            throw error
        }
    }

    private func performLoad(_ start: () -> WKNavigation?) async throws {
        guard pendingLoad == nil else { throw BrowserAdapterError.navigationInProgress }
        let loadID = UUID()
        let schedule = cancelScheduler
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                let timeout = Task { [loadTimeout] in
                    try? await Task.sleep(for: loadTimeout)
                    guard !Task.isCancelled else { return }
                    self.cancelLoad(id: loadID, error: BrowserAdapterError.navigationTimedOut)
                }
                pendingLoad = PendingLoad(id: loadID, continuation: c, timeout: timeout)
                activeNavigation = start()
                testHookLoadRegistered?()
                if activeNavigation == nil {
                    finishLoad(id: loadID, .failure(BrowserAdapterError.navigationRejected))
                } else if Task.isCancelled {          // отмена пришла до регистрации
                    cancelLoad(id: loadID, error: CancellationError())
                }
            }
        } onCancel: {
            schedule { self.cancelLoad(id: loadID, error: CancellationError()) }
        }
    }

    /// Отложенная отмена действует только на ту загрузку, для которой создана.
    private func cancelLoad(id: UUID, error: Error) {
        guard pendingLoad?.id == id else { return }
        if webView.isLoading { webView.stopLoading() }
        finishLoad(id: id, .failure(error))
    }

    private func finishLoad(id: UUID, _ result: Result<Void, Error>) {
        guard let pending = pendingLoad, pending.id == id else { return }
        pending.timeout.cancel()
        pendingLoad = nil
        activeNavigation = nil
        pending.continuation.resume(with: result)
    }

    // MARK: Снимок и проверка элемента

    public func takeSnapshot() async throws -> BrowserSnapshot {
        try await privileged {
            let before = documentEpoch
            let snapshotID = SnapshotID()
            let json = try await fetchSnapshotJSON(snapshotID)
            try requireUsable()
            guard documentEpoch == before else { throw BrowserAdapterError.navigationRaced }
            let payload = try BrowserSnapshotPayload.decode(json)
            let nonce = DocumentNonce(rawValue: payload.documentNonce)
            if let bound = boundNonce, bound != nonce {
                // Документ заменился без замеченного commit: эпоха была догадкой Swift, nonce — факт.
                advanceEpoch()
                throw BrowserAdapterError.documentReplaced
            }
            boundNonce = nonce
            return try payload.makeSnapshot(id: snapshotID, tabID: tabID, documentEpoch: before)
        }
    }

    /// Только чтение: состояние элемента на странице. Это ещё НЕ исполнитель действий (B2).
    public func probe(_ target: ValidatedTarget) async throws -> LiveElementProbe {
        try await privileged {
            let before = documentEpoch
            guard target.reference.tabID == tabID,
                  target.reference.documentEpoch == before,
                  target.documentNonce == boundNonce else { throw BrowserAdapterError.staleTarget }
            let json = try await callPageScript(
                "return globalThis.__ipaosProbe ? globalThis.__ipaosProbe(snapshotId, localId) : null;",
                arguments: [
                    "snapshotId": target.snapshotID.rawValue.uuidString,
                    "localId": target.reference.localID.rawValue
                ])
            try requireUsable()
            guard documentEpoch == before else { throw BrowserAdapterError.navigationRaced }
            guard let result = try? JSONDecoder().decode(LiveElementProbe.self, from: json) else {
                throw BrowserAdapterError.invalidSnapshotPayload
            }
            guard result.documentNonce == boundNonce else {
                advanceEpoch()
                throw BrowserAdapterError.documentReplaced
            }
            return result
        }
    }

    private func fetchSnapshotJSON(_ id: SnapshotID) async throws -> Data {
        try await callPageScript(
            "return globalThis.__ipaosSnapshot ? globalThis.__ipaosSnapshot(snapshotId) : null;",
            arguments: ["snapshotId": id.rawValue.uuidString])
    }

    /// Единственная точка вызова скрипта в изолированном мире. Аргументы передаются как значения,
    /// строки JavaScript не собираются конкатенацией.
    private func callPageScript(_ body: String, arguments: [String: Any]) async throws -> Data {
        let guarded = """
        if (globalThis.__ipaosInstallError) return "ERR:" + globalThis.__ipaosInstallError;
        \(body)
        """
        let raw = try await webView.callAsyncJavaScript(
            guarded, arguments: arguments, in: nil, contentWorld: isolatedWorld)
        guard let text = raw as? String else { throw BrowserAdapterError.snapshotScriptUnavailable }
        if text.hasPrefix("ERR:") {
            throw BrowserAdapterError.snapshotScriptInstallFailed(String(text.dropFirst(4)))
        }
        return Data(text.utf8)
    }

    // MARK: WKNavigationDelegate

    /// Эпоха продвигается на КАЖДЫЙ commit, кто бы его ни инициировал (ссылка, скрипт страницы, наша загрузка).
    /// Идентичность навигации ограничивает только завершение нашей ожидающей загрузки.
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        lastCommittedURL = webView.url
        advanceEpoch()
        if state == .epochExhausted, navigation === activeNavigation, let id = pendingLoad?.id {
            finishLoad(id: id, .failure(BrowserAdapterError.epochExhausted))
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if DEBUG
        guard !testSuppressFinish else { return }
        #endif
        guard navigation === activeNavigation, let id = pendingLoad?.id else { return }
        do { try requireUsable(); finishLoad(id: id, .success(())) }
        catch { finishLoad(id: id, .failure(error)) }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        lastNavigationError = error.localizedDescription
        guard navigation === activeNavigation, let id = pendingLoad?.id else { return }
        finishLoad(id: id, .failure(error))
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        lastNavigationError = error.localizedDescription
        guard navigation === activeNavigation, let id = pendingLoad?.id else { return }
        finishLoad(id: id, .failure(error))
    }

    /// Дополнительная страховка, НЕ граница безопасности: webView.url в этот момент может не отражать целевой адрес редиректа.
    /// Основные границы: политика действий и политика ответа. Поведение цепочек серверных редиректов не проверено (Unresolved).
    public func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        guard !BrowserURLPolicy.isAllowed(webView.url) else { return }
        if let url = webView.url { blockedNavigations.append(url) }
        webView.stopLoading()
        if navigation === activeNavigation, let id = pendingLoad?.id {
            finishLoad(id: id, .failure(BrowserAdapterError.blockedByPolicy))
        }
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        state = .processTerminated
        advanceEpoch()
        // Гибель процесса законно относится к любой ожидающей загрузке.
        if let id = pendingLoad?.id { finishLoad(id: id, .failure(BrowserAdapterError.processTerminated)) }
    }

    /// Политика действий: только разрешённые схемы и только при действующем доступе.
    /// У действия нет WKNavigation, поэтому ожидающую загрузку здесь не завершаем:
    /// её завершат колбэки с идентичностью или таймаут.
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard usableOrFailPending() else { return .cancel }
        let url = navigationAction.request.url
        if BrowserURLPolicy.isAllowed(url) { return .allow }
        if let url { blockedNavigations.append(url) }
        return .cancel
    }

    /// Вторая граница: URL ответа и возможность показать тип содержимого (загрузки файлов в v0.1 не поддерживаются).
    /// Риск первого запуска: если для loadHTMLString response.url окажется nil, тесты упадут. Это нужно заметить, а не обходить.
    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard usableOrFailPending() else { return .cancel }       // доступ мог быть отозван, пока шёл запрос
        guard BrowserURLPolicy.isAllowed(navigationResponse.response.url), navigationResponse.canShowMIMEType else {
            if let url = navigationResponse.response.url { blockedNavigations.append(url) }
            return .cancel
        }
        return .allow
    }

    // MARK: WKUIDelegate

    /// target=_blank / window.open: пока только фиксируем запрос и НЕ создаём вкладку.
    /// Unresolved: OAuth-входы через popup требуют сохранения opener и отдельной проверки.
    public func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url, BrowserURLPolicy.isAllowed(url) { popupRequests.append(url) }
        return nil
    }

    // MARK: Тестовые швы

    #if DEBUG
    internal func rawSnapshotJSONForTesting() async throws -> Data {
        try await fetchSnapshotJSON(SnapshotID())
    }

    /// Имитирует вызов делегата о гибели процесса; настоящую гибель Web Content Process не воспроизводит.
    internal func simulateProcessTerminationForTesting() { webViewWebContentProcessDidTerminate(webView) }

    internal func evaluateInPageWorldForTesting(_ js: String) async throws {
        _ = try await webView.evaluateJavaScript(js, in: nil, in: .page)
    }
    #endif
}
#endif
