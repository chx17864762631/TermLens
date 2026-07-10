import AppKit
import SwiftUI

@MainActor
final class SettingsStore: ObservableObject {
    @Published private(set) var accessibilityTrusted: Bool = AXIsProcessTrusted()
    @Published var providers: [ProviderConfiguration] {
        didSet { persist() }
    }
    @Published var activeProviderID: UUID? {
        didSet { persist() }
    }
    @Published var vaultPath: String {
        didSet {
            persist()
            let path = vaultPath
            Task { await KnowledgeRetriever.shared.prewarm(vaultPath: path) }
        }
    }
    @Published var notesRoot: String {
        didSet { persist() }
    }

    private let defaults: UserDefaults
    private var isLoading = true

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: "providers"),
           let saved = try? JSONDecoder().decode([ProviderConfiguration].self, from: data),
           !saved.isEmpty {
            providers = saved
        } else {
            providers = [ProviderConfiguration()]
        }

        activeProviderID = defaults.string(forKey: "activeProviderID").flatMap(UUID.init(uuidString:))
        vaultPath = defaults.string(forKey: "vaultPath") ?? ""
        notesRoot = defaults.string(forKey: "notesRoot") ?? "TermLens"
        if activeProviderID == nil || !providers.contains(where: { $0.id == activeProviderID }) {
            activeProviderID = providers.first?.id
        }
        isLoading = false
        persist()
        let initialVaultPath = vaultPath
        Task { await KnowledgeRetriever.shared.prewarm(vaultPath: initialVaultPath) }
    }

    var activeProvider: ProviderConfiguration? {
        guard let activeProviderID else { return providers.first }
        return providers.first(where: { $0.id == activeProviderID }) ?? providers.first
    }

    func addProvider() -> UUID {
        let provider = ProviderConfiguration(name: "新 Provider")
        providers.append(provider)
        activeProviderID = provider.id
        return provider.id
    }

    func deleteProvider(_ id: UUID) {
        guard providers.count > 1 else { return }
        providers.removeAll { $0.id == id }
        SecureStore.deleteAPIKey(for: id)
        if activeProviderID == id {
            activeProviderID = providers.first?.id
        }
    }

    func updateProvider(_ id: UUID, _ update: (inout ProviderConfiguration) -> Void) {
        guard let index = providers.firstIndex(where: { $0.id == id }) else { return }
        update(&providers[index])
    }

    func apiKey(for id: UUID) -> String {
        SecureStore.apiKey(for: id)
    }

    func setAPIKey(_ key: String, for id: UUID) throws {
        try SecureStore.setAPIKey(key, for: id)
        objectWillChange.send()
    }

    func chooseVault() {
        let panel = NSOpenPanel()
        panel.title = "选择 Obsidian Vault"
        panel.message = "请选择包含 .obsidian 文件夹的知识库根目录。"
        panel.prompt = "选择知识库"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            vaultPath = url.path
        }
    }

    func refreshAccessibilityStatus() {
        accessibilityTrusted = AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        _ = SelectionMonitor.requestAccessibilityPermission()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshAccessibilityStatus()
        }
    }

    private func persist() {
        guard !isLoading else { return }
        if let data = try? JSONEncoder().encode(providers) {
            defaults.set(data, forKey: "providers")
        }
        defaults.set(activeProviderID?.uuidString, forKey: "activeProviderID")
        defaults.set(vaultPath, forKey: "vaultPath")
        defaults.set(notesRoot, forKey: "notesRoot")
    }
}
