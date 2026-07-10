import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 0) {
            providerSidebar
            Divider()
            VStack(spacing: 0) {
                if let providerID = selection,
                   store.providers.contains(where: { $0.id == providerID }) {
                    ProviderEditor(store: store, providerID: providerID)
                        .id(providerID)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "network")
                            .font(.system(size: 24))
                            .foregroundStyle(TermLensTheme.secondaryInk)
                        Text("选择一个 Provider")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                vaultSettings
            }
        }
        .frame(minWidth: 720, minHeight: 520)
        .background(TermLensTheme.canvas)
        .onAppear {
            selection = store.activeProviderID ?? store.providers.first?.id
        }
        .onChange(of: selection) { value in
            if let value { store.activeProviderID = value }
        }
    }

    private var providerSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TermLens")
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                Text("解释引擎")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(TermLensTheme.accent)

                Button {
                    if !store.accessibilityTrusted {
                        store.requestAccessibilityPermission()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.accessibilityTrusted ? TermLensTheme.accent : TermLensTheme.warning)
                            .frame(width: 7, height: 7)
                        Text(store.accessibilityTrusted ? "取词解释已运行" : "需要辅助功能权限")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(store.accessibilityTrusted ? TermLensTheme.secondaryInk : TermLensTheme.warning)
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .padding(16)

            List(store.providers, selection: $selection) { provider in
                VStack(alignment: .leading, spacing: 3) {
                    Text(provider.name)
                        .font(.system(size: 13, weight: .medium))
                    Text(provider.model.isEmpty ? "尚未设置模型" : provider.model)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(TermLensTheme.secondaryInk)
                        .lineLimit(1)
                }
                .tag(provider.id)
                .padding(.vertical, 3)
            }
            .scrollContentBackground(.hidden)

            HStack {
                Button {
                    selection = store.addProvider()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加 Provider")

                Button {
                    if let selection { store.deleteProvider(selection) }
                    self.selection = store.activeProviderID
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.plain)
                .disabled(store.providers.count <= 1)
                .accessibilityLabel("删除 Provider")
                Spacer()
            }
            .foregroundStyle(TermLensTheme.secondaryInk)
            .padding(12)
        }
        .frame(width: 210)
        .background(Color(hex: 0xEFF4F2))
    }

    private var vaultSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Obsidian 知识库")
                        .font(.system(size: 12, weight: .semibold))
                    Text(store.vaultPath.isEmpty ? "尚未选择" : store.vaultPath)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(TermLensTheme.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button("选择…") { store.chooseVault() }
            }

            HStack {
                Text("词条目录")
                    .font(.system(size: 11))
                    .foregroundStyle(TermLensTheme.secondaryInk)
                TextField("TermLens", text: $store.notesRoot)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 180)
                Text("解释时本地向量检索；保存时按领域分文件夹")
                    .font(.system(size: 10))
                    .foregroundStyle(TermLensTheme.secondaryInk)
            }
        }
        .padding(16)
        .background(TermLensTheme.panel)
    }
}

private struct ProviderEditor: View {
    @ObservedObject var store: SettingsStore
    let providerID: UUID

    @State private var apiKey = ""
    @State private var keyStatus = ""
    @State private var testStatus = ""
    @State private var isTesting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Provider 配置")
                        .font(.system(size: 24, weight: .semibold, design: .serif))
                    Text("兼容 OpenAI Chat Completions 的服务都可以直接接入。")
                        .font(.system(size: 12))
                        .foregroundStyle(TermLensTheme.secondaryInk)
                }

                settingsField("显示名称", hint: "例如 DeepSeek / 本地 Ollama") {
                    TextField("Provider 名称", text: binding(\.name))
                }

                settingsField("Base URL", hint: "会自动补全 /chat/completions") {
                    TextField("https://api.example.com/v1", text: binding(\.baseURL))
                        .font(.system(size: 12, design: .monospaced))
                }

                settingsField("模型", hint: "使用 Provider 给出的准确模型 ID") {
                    TextField("例如 gpt-4.1-mini 或 deepseek-chat", text: binding(\.model))
                        .font(.system(size: 12, design: .monospaced))
                }

                settingsField("API Key", hint: "只保存在 macOS 钥匙串；本地服务可以留空") {
                    HStack {
                        SecureField("API Key", text: $apiKey)
                            .font(.system(size: 12, design: .monospaced))
                        Button("存入钥匙串") { saveKey() }
                    }
                    if !keyStatus.isEmpty {
                        Text(keyStatus)
                            .font(.system(size: 10))
                            .foregroundStyle(TermLensTheme.accent)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        testConnection()
                    } label: {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("测试解释", systemImage: "bolt")
                        }
                    }
                    .disabled(isTesting || provider.model.isEmpty)

                    Text(testStatus)
                        .font(.system(size: 11))
                        .foregroundStyle(testStatus.hasPrefix("连接成功") ? TermLensTheme.accent : TermLensTheme.secondaryInk)
                }
            }
            .padding(24)
        }
        .background(TermLensTheme.canvas)
        .onAppear { apiKey = store.apiKey(for: providerID) }
    }

    private var provider: ProviderConfiguration {
        store.providers.first(where: { $0.id == providerID }) ?? ProviderConfiguration(id: providerID)
    }

    private func binding(_ keyPath: WritableKeyPath<ProviderConfiguration, String>) -> Binding<String> {
        Binding(
            get: { provider[keyPath: keyPath] },
            set: { newValue in
                store.updateProvider(providerID) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private func settingsField<Content: View>(
        _ title: String,
        hint: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(TermLensTheme.secondaryInk)
            }
            content()
                .textFieldStyle(.roundedBorder)
        }
    }

    private func saveKey() {
        do {
            try store.setAPIKey(apiKey, for: providerID)
            keyStatus = apiKey.isEmpty ? "已清除钥匙串中的密钥" : "已安全保存"
        } catch {
            keyStatus = error.localizedDescription
        }
    }

    private func testConnection() {
        saveKey()
        isTesting = true
        testStatus = "正在请求…"
        let current = provider
        let capture = SelectionCapture(text: "ARR", surroundingText: "一家 SaaS 公司披露 ARR 同比增长 42%。", mouseLocation: .zero)
        Task {
            do {
                let result = try await ExplanationClient.explain(capture: capture, provider: current, apiKey: apiKey)
                testStatus = "连接成功：\(result.title)"
            } catch {
                testStatus = error.localizedDescription
            }
            isTesting = false
        }
    }
}
