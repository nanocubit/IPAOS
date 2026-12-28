// BrowserAdapterState and BrowserAdapterError are declared in BrowserModels.swift.
#if canImport(WebKit)
import Foundation
import WebKit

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
    public let webView: WKWebView
    public let tabID: BrowserTabID
    public let session: BrowserSession
    public var sessionConfiguration: BrowserSessionConfiguration {
        session.configuration
    }

    public private(set) var documentEpoch = DocumentEpoch(rawValue: 0)
    public private(set) var state: BrowserAdapterState = .live
    public private(set) var lastCommittedURL: URL?
    public private(set) var blockedNavigations: [URL] = []
    public private(set) var navigationBlockEvents: [BrowserNavigationBlockEvent] = []
    public private(set) var popupRequests: [URL] = []
    public private(set) var lastNavigationError: String?

    public static let minLoadTimeout: Duration = .milliseconds(100)
    public static let maxLoadTimeout: Duration = .seconds(300)

    private let loadTimeout: Duration
    private let clock: @MainActor () -> Date
    private let isolatedWorld = WKContentWorld.world(
        name: "com.nanocubit.ipaos.browser.snapshot.v2")
    private var boundNonce: DocumentNonce?

    private struct PendingLoad {
        let id: UUID
        let mode: BrowserNavigationMode
        let allowsRecovery: Bool
        let continuation: CheckedContinuation<Void, Error>
        let timeout: Task<Void, Never>?
    }

    private var pendingLoad: PendingLoad?
    private var activeNavigation: WKNavigation?
    private var retiredNavigations: [WKNavigation] = []

    internal var testHookLoadRegistered: (@MainActor () -> Void)?
    internal var cancelScheduler: (@escaping @MainActor @Sendable () -> Void) -> Void = { work in
        Task { @MainActor in work() }
    }

    #if DEBUG
    internal var testSuppressFinish = false
    internal var testSuppressCommit = false
    internal var testSuppressNavigationFailures = false
    internal var activeNavigationForTesting: WKNavigation? {
        activeNavigation
    }
    internal var retiredNavigationCountForTesting: Int {
        retiredNavigations.count
    }
    #endif

    internal var usesSessionDataStoreForTesting: Bool {
        webView.configuration.websiteDataStore === session.websiteDataStore
    }

    public var currentContext: BrowserTabContext? {
        boundNonce.map {
            BrowserTabContext(
                tabID: tabID,
                documentEpoch: documentEpoch,
                documentNonce: $0,
                origin: currentOrigin)
        }
    }

    private var currentOrigin: BrowserOrigin? {
        guard let url = webView.url ?? lastCommittedURL else {
            return nil
        }
        return BrowserOrigin(url: url)
    }

    public init(
        tabID: BrowserTabID = BrowserTabID(),
        session: BrowserSession,
        loadTimeout: Duration = .seconds(60),
        clock: @escaping @MainActor () -> Date = { Date() }
    ) throws {
        guard loadTimeout >= Self.minLoadTimeout, loadTimeout <= Self.maxLoadTimeout else {
            throw BrowserAdapterError.invalidLoadTimeout
        }
        try session.validate(at: clock())
        self.tabID = tabID
        self.session = session
        self.loadTimeout = loadTimeout
        self.clock = clock

        let controller = WKUserContentController()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = session.websiteDataStore
        configuration.userContentController = controller
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self

        controller.addUserScript(WKUserScript(
            source: DOMSnapshotScript.installer,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true,
            in: isolatedWorld))
    }

    /// Compatibility initializer. Use a shared BrowserSession for tabs in one session.
    public convenience init(
        tabID: BrowserTabID = BrowserTabID(),
        configuration: BrowserSessionConfiguration,
        taskID: String? = nil,
        loadTimeout: Duration = .seconds(60),
        clock: @escaping @MainActor () -> Date = { Date() }
    ) throws {
        guard loadTimeout >= Self.minLoadTimeout, loadTimeout <= Self.maxLoadTimeout else {
            throw BrowserAdapterError.invalidLoadTimeout
        }
        let session = try BrowserSession(
            configuration: configuration,
            taskID: taskID,
            clock: clock)
        try self.init(
            tabID: tabID,
            session: session,
            loadTimeout: loadTimeout,
            clock: clock)
    }

    private func requireUsable(allowRecovery: Bool = false) throws {
        switch state {
        case .closed:
            throw BrowserAdapterError.adapterClosed
        case .processTerminated:
            throw BrowserAdapterError.processTerminated
        case .recovering:
            guard allowRecovery else {
                throw BrowserAdapterError.recoveryInProgress
            }
        case .epochExhausted:
            throw BrowserAdapterError.epochExhausted
        case .grantInvalid:
            throw BrowserAdapterError.grantInvalid
        case .live:
            break
        }

        do {
            try session.validate(at: clock())
        } catch {
            state = .grantInvalid
            throw BrowserAdapterError.grantInvalid
        }
    }

    private func usableOrFailPending(allowRecovery: Bool = false) -> Bool {
        do {
            try requireUsable(allowRecovery: allowRecovery)
            return true
        } catch {
            if let id = pendingLoad?.id {
                cancelLoad(id: id, error: error)
            }
            return false
        }
    }

    private func recordNavigationBlock(
        url: URL?,
        reason: BrowserNavigationBlockReason
    ) {
        navigationBlockEvents.append(
            BrowserNavigationBlockEvent(url: url, reason: reason))
        if let url {
            blockedNavigations.append(url)
        }
    }

    public func close() {
        guard state != .closed else { return }
        state = .closed
        let navigation = activeNavigation

        if let id = pendingLoad?.id {
            cancelLoad(id: id, error: BrowserAdapterError.adapterClosed)
        } else if webView.isLoading {
            if let navigation {
                retireNavigation(navigation)
            }
            withExtendedLifetime(navigation) {
                webView.stopLoading()
            }
        }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllUserScripts()
        boundNonce = nil
        retiredNavigations.removeAll()
        withExtendedLifetime(navigation) {}
    }

    private func advanceEpoch() {
        boundNonce = nil
        if let next = documentEpoch.successor() {
            documentEpoch = next
        } else {
            state = .epochExhausted
        }
    }

    public func navigate(to url: URL, mode: BrowserNavigationMode = .agent) async throws {
        try await privileged {
            guard BrowserURLPolicy.isAllowed(url) else {
                throw BrowserAdapterError.unsupportedURLScheme
            }
            try await performLoad(mode: mode) {
                self.webView.load(URLRequest(url: url))
            }
        }
    }

    public func loadHTMLString(
        _ html: String,
        baseURL: URL? = nil,
        mode: BrowserNavigationMode = .agent
    ) async throws {
        try await privileged {
            if let baseURL, !BrowserURLPolicy.isAllowed(baseURL) {
                throw BrowserAdapterError.unsupportedURLScheme
            }
            try await performLoad(mode: mode) {
                self.webView.loadHTMLString(html, baseURL: baseURL)
            }
        }
    }

    public func reload(mode: BrowserNavigationMode = .agent) async throws {
        try await privileged {
            try await performLoad(mode: mode) {
                self.webView.reload()
            }
        }
    }

    public func recoverByReloading(mode: BrowserNavigationMode = .agent) async throws {
        guard state == .processTerminated else {
            try requireUsable()
            return
        }
        state = .recovering
        do {
            try requireUsable(allowRecovery: true)
            try await performLoad(mode: mode, allowRecovery: true) {
                self.webView.reload()
            }
            guard state == .live else {
                if state == .recovering {
                    state = .processTerminated
                }
                throw BrowserAdapterError.processTerminated
            }
        } catch {
            if state == .recovering {
                state = .processTerminated
            }
            throw error
        }
    }

    public func cancelNavigation() {
        guard let id = pendingLoad?.id else { return }
        cancelLoad(id: id, error: CancellationError())
    }

    private func performLoad(
        mode: BrowserNavigationMode,
        allowRecovery: Bool = false,
        _ start: () -> WKNavigation?
    ) async throws {
        try requireUsable(allowRecovery: allowRecovery)
        if let previousID = pendingLoad?.id {
            cancelLoad(id: previousID, error: BrowserAdapterError.navigationSuperseded)
        }

        let loadID = UUID()
        let schedule = cancelScheduler
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let timeout = Task { [loadTimeout] in
                    try? await Task.sleep(for: loadTimeout)
                    guard !Task.isCancelled else { return }
                    let timeoutError: Error
                    do {
                        try self.requireUsable(allowRecovery: allowRecovery)
                        timeoutError = BrowserAdapterError.navigationTimedOut
                    } catch {
                        timeoutError = error
                    }
                    self.cancelLoad(
                        id: loadID,
                        error: timeoutError)
                }

                pendingLoad = PendingLoad(
                    id: loadID,
                    mode: mode,
                    allowsRecovery: allowRecovery,
                    continuation: continuation,
                    timeout: timeout)
                if let previousNavigation = activeNavigation {
                    retireNavigation(previousNavigation)
                }
                activeNavigation = start()
                testHookLoadRegistered?()
                if activeNavigation == nil {
                    finishLoad(id: loadID, .failure(BrowserAdapterError.navigationRejected))
                } else if Task.isCancelled {
                    cancelLoad(id: loadID, error: CancellationError())
                }
            }
        } onCancel: {
            schedule {
                self.cancelLoad(id: loadID, error: CancellationError())
            }
        }
    }

    private func cancelLoad(id: UUID, error: Error) {
        guard pendingLoad?.id == id else { return }
        let navigation = activeNavigation
        finishLoad(id: id, .failure(error))
        if let navigation {
            retireNavigation(navigation)
        }
        withExtendedLifetime(navigation) {
            webView.stopLoading()
        }
    }

    private func finishLoad(id: UUID, _ result: Result<Void, Error>) {
        guard let pending = pendingLoad, pending.id == id else { return }
        pending.timeout?.cancel()
        pendingLoad = nil
        pending.continuation.resume(with: result)
    }

    private func retireNavigation(_ navigation: WKNavigation) {
        if !retiredNavigations.contains(where: { $0 === navigation }) {
            retiredNavigations.append(navigation)
        }
        if activeNavigation === navigation {
            activeNavigation = nil
        }
    }

    private func releaseNavigation(_ navigation: WKNavigation) {
        retiredNavigations.removeAll { $0 === navigation }
        if activeNavigation === navigation {
            activeNavigation = nil
        }
    }

    @discardableResult
    public func goBack() -> Bool {
        guard (try? requireUsable()) != nil, webView.canGoBack else { return false }
        return webView.goBack() != nil
    }

    @discardableResult
    public func goForward() -> Bool {
        guard (try? requireUsable()) != nil, webView.canGoForward else { return false }
        return webView.goForward() != nil
    }

    private func privileged<T>(_ body: () async throws -> T) async throws -> T {
        try requireUsable()
        let result = try await body()
        try requireUsable()
        return result
    }

    public func takeSnapshot() async throws -> BrowserSnapshot {
        try await privileged {
            let before = documentEpoch
            let snapshotID = SnapshotID()
            let json = try await fetchSnapshotJSON(snapshotID)
            try requireUsable()
            guard documentEpoch == before else {
                throw BrowserAdapterError.navigationRaced
            }
            let payload = try BrowserSnapshotPayload.decode(json)
            let nonce = DocumentNonce(rawValue: payload.documentNonce)
            if let bound = boundNonce, bound != nonce {
                advanceEpoch()
                throw BrowserAdapterError.documentReplaced
            }
            boundNonce = nonce
            return try payload.makeSnapshot(id: snapshotID, tabID: tabID, documentEpoch: before)
        }
    }

    public func probe(_ target: ValidatedTarget) async throws -> LiveElementProbe {
        try await privileged {
            let before = documentEpoch
            guard target.reference.tabID == tabID,
                  target.reference.documentEpoch == before,
                  target.documentNonce == boundNonce,
                  target.reference.frameID == .main,
                  let currentOrigin,
                  target.reference.origin == currentOrigin else {
                throw BrowserAdapterError.staleTarget
            }
            let json = try await callPageScript(
                "return globalThis.__ipaosProbe ? globalThis.__ipaosProbe(snapshotId, localId) : null;",
                arguments: [
                    "snapshotId": target.snapshotID.rawValue.uuidString,
                    "localId": target.reference.localID.rawValue
                ])
            try requireUsable()
            guard documentEpoch == before else {
                throw BrowserAdapterError.navigationRaced
            }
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

    private func callPageScript(_ body: String, arguments: [String: Any]) async throws -> Data {
        let guarded = """
        if (globalThis.__ipaosInstallError) return "ERR:" + globalThis.__ipaosInstallError;
        \(body)
        """
        let raw = try await webView.callAsyncJavaScript(
            guarded,
            arguments: arguments,
            in: nil,
            contentWorld: isolatedWorld)
        guard let text = raw as? String else {
            throw BrowserAdapterError.snapshotScriptUnavailable
        }
        if text.hasPrefix("ERR:") {
            throw BrowserAdapterError.snapshotScriptInstallFailed(String(text.dropFirst(4)))
        }
        return Data(text.utf8)
    }

    #if DEBUG
    internal func rawSnapshotJSONForTesting() async throws -> Data {
        try await fetchSnapshotJSON(SnapshotID())
    }

    internal func simulateProcessTerminationForTesting() {
        webViewWebContentProcessDidTerminate(webView)
    }

    internal func evaluateInPageWorldForTesting(_ js: String) async throws {
        _ = try await webView.evaluateJavaScript(js, in: nil, in: .page)
    }
    #endif

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard state != .closed else { return }
        guard let navigation,
              navigation === activeNavigation,
              let pending = pendingLoad else { return }
        #if DEBUG
        guard !testSuppressCommit else { return }
        #endif
        lastCommittedURL = webView.url
        advanceEpoch()
        if state == .epochExhausted {
            finishLoad(id: pending.id, .failure(BrowserAdapterError.epochExhausted))
        } else if pending.mode == .user {
            if state == .recovering {
                state = .live
            }
            finishLoad(id: pending.id, .success(()))
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard state != .closed else { return }
        guard let navigation else { return }
        defer { releaseNavigation(navigation) }
        #if DEBUG
        guard !testSuppressFinish else { return }
        #endif
        guard navigation === activeNavigation,
              let pending = pendingLoad,
              pending.mode == .agent else {
            return
        }
        do {
            try requireUsable(allowRecovery: true)
            if state == .recovering {
                state = .live
            }
            finishLoad(id: pending.id, .success(()))
        } catch {
            finishLoad(id: pending.id, .failure(error))
        }
    }

    public func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        guard state != .closed else { return }
        guard let navigation else { return }
        defer { releaseNavigation(navigation) }
        #if DEBUG
        guard !testSuppressNavigationFailures else { return }
        #endif
        lastNavigationError = error.localizedDescription
        guard navigation === activeNavigation, let id = pendingLoad?.id else { return }
        finishLoad(id: id, .failure(error))
    }

    public func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        guard state != .closed else { return }
        guard let navigation else { return }
        defer { releaseNavigation(navigation) }
        #if DEBUG
        guard !testSuppressNavigationFailures else { return }
        #endif
        lastNavigationError = error.localizedDescription
        guard navigation === activeNavigation, let id = pendingLoad?.id else { return }
        finishLoad(id: id, .failure(error))
    }

    public func webView(
        _ webView: WKWebView,
        didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!
    ) {
        guard state != .closed else { return }
        // The redirect callback does not provide a reliable final response URL.
        // Navigation response admission is enforced in decidePolicyFor response.
    }

    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard state != .closed else { return }
        guard state != .epochExhausted else { return }
        guard state != .processTerminated else { return }
        state = .processTerminated
        advanceEpoch()
        if let id = pendingLoad?.id {
            finishLoad(id: id, .failure(BrowserAdapterError.processTerminated))
        }
        if let navigation = activeNavigation {
            retireNavigation(navigation)
        }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard usableOrFailPending(allowRecovery: pendingLoad?.allowsRecovery == true) else {
            return .cancel
        }
        let url = navigationAction.request.url
        switch BrowserNavigationPolicy.evaluateAction(url: url) {
        case .allow:
            return .allow
        case .cancel(let reason):
            recordNavigationBlock(url: url, reason: reason)
            return .cancel
        }
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard usableOrFailPending(allowRecovery: pendingLoad?.allowsRecovery == true) else {
            return .cancel
        }
        let url = navigationResponse.response.url
        switch BrowserNavigationPolicy.evaluateResponse(
            url: url,
            canShowMIMEType: navigationResponse.canShowMIMEType
        ) {
        case .allow:
            return .allow
        case .cancel(let reason):
            recordNavigationBlock(url: url, reason: reason)
            return .cancel
        }
    }

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard state != .closed else { return nil }
        let url = navigationAction.request.url
        switch BrowserNavigationPolicy.evaluateAction(url: url) {
        case .allow:
            if let url {
                popupRequests.append(url)
            }
        case .cancel(let reason):
            recordNavigationBlock(url: url, reason: reason)
        }
        // Popups are recorded, but this adapter never creates a second WKWebView.
        return nil
    }
}
#endif
