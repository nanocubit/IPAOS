import Combine
import Foundation
import IPAOSBrowserEngine
import WebKit

@MainActor
final class BrowserTabModel: ObservableObject, Identifiable {
    let adapter: WKBrowserAdapter

    var id: UUID {
        adapter.tabID.rawValue
    }

    @Published private(set) var url: URL?
    @Published private(set) var title = "Новая вкладка"
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var errorMessage: String?

    private var observations: [NSKeyValueObservation] = []
    private var isClosed = false

    init(session: BrowserSession) throws {
        adapter = try WKBrowserAdapter(session: session)
        configureWebView()
        observeWebView()
        synchronizeFromWebView()
    }

    private func configureWebView() {
        let webView = adapter.webView
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
    }

    private func observeWebView() {
        let webView = adapter.webView
        observations.append(
            webView.observe(\.url, options: [.initial, .new]) { [weak self] _, change in
                let value = change.newValue ?? nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.url = self.normalizedURL(value)
                    self.refreshTitle()
                }
            }
        )
        observations.append(
            webView.observe(\.title, options: [.initial, .new]) { [weak self] _, change in
                let value = change.newValue ?? nil
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.updateTitle(value)
                }
            }
        )
        observations.append(
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.isLoading = value
                }
            }
        )
        observations.append(
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.canGoBack = value
                }
            }
        )
        observations.append(
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.canGoForward = value
                }
            }
        )
    }

    private func normalizedURL(_ value: URL?) -> URL? {
        guard let value, value.absoluteString != "about:blank" else { return nil }
        return value
    }

    private func synchronizeFromWebView() {
        let webView = adapter.webView
        url = normalizedURL(webView.url)
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        refreshTitle()
    }

    private func refreshTitle() {
        updateTitle(adapter.webView.title)
    }

    private func updateTitle(_ value: String?) {
        let candidate = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        title = candidate.isEmpty ? (url?.host ?? "Новая вкладка") : candidate
    }

    func navigate(to destination: URL) async {
        guard !isClosed else { return }
        errorMessage = nil
        do {
            try await adapter.navigate(to: destination, mode: .user)
            synchronizeFromWebView()
        } catch is CancellationError {
            synchronizeFromWebView()
        } catch let error as BrowserAdapterError where error == .navigationSuperseded {
            synchronizeFromWebView()
        } catch {
            synchronizeFromWebView()
            errorMessage = localizedMessage(for: error)
        }
    }

    func goBack() {
        guard !isClosed else { return }
        errorMessage = nil
        _ = adapter.goBack()
    }

    func goForward() {
        guard !isClosed else { return }
        errorMessage = nil
        _ = adapter.goForward()
    }

    func reload() {
        guard !isClosed else { return }
        errorMessage = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.adapter.reload(mode: .user)
                self.synchronizeFromWebView()
            } catch is CancellationError {
                self.synchronizeFromWebView()
            } catch let error as BrowserAdapterError where error == .navigationSuperseded {
                self.synchronizeFromWebView()
            } catch {
                self.errorMessage = self.localizedMessage(for: error)
            }
        }
    }

    func stopLoading() {
        guard !isClosed else { return }
        adapter.cancelNavigation()
    }

    func reportAddressError(_ message: String) {
        errorMessage = message
    }

    func clearError() {
        errorMessage = nil
    }

    private func localizedMessage(for error: Error) -> String {
        if let adapterError = error as? BrowserAdapterError {
            switch adapterError {
            case .unsupportedURLScheme:
                return "Этот тип адреса не поддерживается."
            case .blockedByPolicy:
                return "Переход заблокирован политикой браузера."
            case .processTerminated:
                return "Процесс отображения страницы завершился. Повторите загрузку."
            case .recoveryInProgress:
                return "Вкладка ещё восстанавливается. Повторите операцию позже."
            case .epochExhausted:
                return "Исчерпан счётчик версий документа."
            case .grantInvalid:
                return "Разрешение на использование профиля недействительно или истекло."
            case .adapterClosed:
                return "Вкладка уже закрыта."
            case .navigationInProgress:
                return "Предыдущая навигация ещё выполняется."
            case .navigationSuperseded:
                return "Предыдущая загрузка заменена новой."
            case .navigationRejected:
                return "WebKit не принял запрос навигации."
            case .navigationTimedOut:
                return "Истекло время ожидания загрузки."
            case .navigationRaced:
                return "Документ изменился во время операции."
            case .documentReplaced:
                return "Документ был заменён во время операции."
            case .snapshotScriptUnavailable:
                return "Скрипт чтения страницы недоступен."
            case .snapshotScriptInstallFailed(let details):
                return details.map { "Не удалось установить скрипт страницы: \($0)" }
                    ?? "Не удалось установить скрипт страницы."
            case .invalidSnapshotPayload:
                return "Получены некорректные данные страницы."
            case .staleTarget:
                return "Ссылка на элемент устарела."
            case .invalidLoadTimeout:
                return "Задано недопустимое время ожидания."
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return "Нет подключения к интернету."
            case .cannotFindHost:
                return "Не удалось найти сервер."
            case .cannotConnectToHost:
                return "Не удалось подключиться к серверу."
            case .timedOut:
                return "Сервер не ответил вовремя."
            case .secureConnectionFailed,
                 .serverCertificateUntrusted,
                 .serverCertificateHasBadDate,
                 .serverCertificateHasUnknownRoot:
                return "Не удалось установить защищённое соединение."
            default:
                return "Ошибка сети: \(urlError.localizedDescription)"
            }
        }
        return error.localizedDescription
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        adapter.close()
    }
}
