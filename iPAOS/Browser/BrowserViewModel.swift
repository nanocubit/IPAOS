import Combine
import Foundation
import IPAOSBrowserEngine

@MainActor
final class BrowserViewModel: ObservableObject {
    @Published private(set) var tabs: [BrowserTabModel] = []
    @Published private(set) var selectedTabID: UUID?
    @Published var addressText = ""
    @Published private(set) var startupError: String?

    private var session: BrowserSession?
    private var selectedTabObservation: AnyCancellable?
    private var isEditingAddress = false
    private let searchURL: (String) throws -> URL

    var selectedTab: BrowserTabModel? {
        guard let selectedTabID else { return nil }
        return tabs.first { $0.id == selectedTabID }
    }

    init(
        searchURL: @escaping (String) throws -> URL = { _ in
            throw BrowserAddressResolverError.searchUnavailable
        }
    ) {
        self.searchURL = searchURL
        do {
            let configuration = BrowserSessionConfiguration(profile: .ephemeral)
            session = try BrowserSession(configuration: configuration)
            addTab()
        } catch {
            startupError = "Не удалось создать браузерную сессию: \(error.localizedDescription)"
        }
    }

    func addTab() {
        guard let session else {
            startupError = "Браузерная сессия недоступна."
            return
        }
        do {
            let tab = try BrowserTabModel(session: session)
            tabs.append(tab)
            selectTab(tab.id)
            startupError = nil
        } catch {
            startupError = "Не удалось создать вкладку: \(error.localizedDescription)"
        }
    }

    func selectTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        selectedTabID = id
        isEditingAddress = false
        addressText = tab.url?.absoluteString ?? ""
        observeSelectedTab(tab)
    }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let wasSelected = selectedTabID == id
        let tab = tabs.remove(at: index)
        tab.close()
        if wasSelected {
            selectedTabObservation = nil
        }
        if tabs.isEmpty {
            selectedTabID = nil
            addTab()
            return
        }
        if wasSelected {
            selectTab(tabs[min(index, tabs.count - 1)].id)
        }
    }

    func beginAddressEditing() {
        isEditingAddress = true
    }

    func updateAddressText(_ value: String) {
        isEditingAddress = true
        addressText = value
    }

    func cancelAddressEditing() {
        isEditingAddress = false
        addressText = selectedTab?.url?.absoluteString ?? ""
    }

    func submitAddress() {
        guard let tab = selectedTab else { return }
        let submittedValue = addressText
        isEditingAddress = false
        do {
            let destination = try BrowserAddressResolver.resolve(
                submittedValue,
                searchURL: searchURL)
            addressText = destination.absoluteString
            Task { @MainActor [weak self, weak tab] in
                guard let self, let tab else { return }
                await tab.navigate(to: destination)
                self.refreshAddress(for: tab)
            }
        } catch {
            tab.reportAddressError(error.localizedDescription)
        }
    }

    func navigate(to destination: URL) {
        guard let tab = selectedTab else { return }
        isEditingAddress = false
        addressText = destination.absoluteString
        Task { @MainActor [weak self, weak tab] in
            guard let self, let tab else { return }
            await tab.navigate(to: destination)
            self.refreshAddress(for: tab)
        }
    }

    func goBack() {
        selectedTab?.goBack()
    }

    func goForward() {
        selectedTab?.goForward()
    }

    func reload() {
        selectedTab?.reload()
    }

    func stopLoading() {
        selectedTab?.stopLoading()
    }

    private func observeSelectedTab(_ tab: BrowserTabModel) {
        selectedTabObservation = tab.$url
            .dropFirst()
            .sink { [weak self, weak tab] newURL in
                Task { @MainActor [weak self, weak tab] in
                    guard let self,
                          let tab,
                          self.selectedTabID == tab.id,
                          !self.isEditingAddress else {
                        return
                    }
                    self.addressText = newURL?.absoluteString ?? ""
                }
            }
    }

    private func refreshAddress(for tab: BrowserTabModel) {
        guard selectedTabID == tab.id, !isEditingAddress else { return }
        addressText = tab.url?.absoluteString ?? ""
    }
}
