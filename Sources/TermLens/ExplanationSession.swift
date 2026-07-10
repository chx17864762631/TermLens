import AppKit
import Foundation

@MainActor
final class ExplanationSession: ObservableObject {
    @Published private(set) var capture: SelectionCapture?
    @Published private(set) var explanation: Explanation?
    @Published private(set) var loadState: ExplanationLoadState = .idle
    @Published private(set) var saveState: SaveState = .idle
    @Published private(set) var phaseText = "正在识别语境…"
    @Published private(set) var retrievalCount = 0
    @Published private(set) var elapsedText = ""
    @Published private(set) var copied = false
    @Published private(set) var isComplete = false

    private let settings: SettingsStore
    private var explanationTask: Task<Void, Never>?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func begin(_ capture: SelectionCapture) {
        explanationTask?.cancel()
        self.capture = capture
        explanation = nil
        loadState = .loading
        saveState = .idle
        phaseText = "正在检索本地知识库…"
        retrievalCount = 0
        elapsedText = ""
        copied = false
        isComplete = false

        guard let provider = settings.activeProvider else {
            loadState = .failed("请先添加一个 Provider。")
            return
        }
        let key = settings.apiKey(for: provider.id)
        let vaultPath = settings.vaultPath
        let cacheKey = ExplanationClient.cacheKey(for: capture, provider: provider)

        explanationTask = Task { [weak self] in
            let startedAt = Date()
            do {
                if let cached = await ExplanationCache.shared.value(for: cacheKey) {
                    guard !Task.isCancelled else { return }
                    self?.explanation = cached
                    self?.elapsedText = "缓存命中"
                    self?.isComplete = true
                    self?.loadState = .loaded
                    return
                }

                let retrieved = await KnowledgeRetriever.shared.retrieve(
                    selectedText: capture.text,
                    surroundingText: capture.surroundingText,
                    vaultPath: vaultPath
                )
                guard !Task.isCancelled else { return }
                self?.retrievalCount = retrieved.count
                self?.phaseText = "正在快速解释…"

                let value = try await ExplanationClient.explain(
                    capture: capture,
                    provider: provider,
                    apiKey: key,
                    retrievedKnowledge: retrieved,
                    onPartial: { [weak self] partial in
                        Task { @MainActor in
                            guard let self, !Task.isCancelled else { return }
                            self.explanation = partial
                            self.loadState = .streaming
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await ExplanationCache.shared.insert(value, for: cacheKey)
                self?.explanation = value
                self?.elapsedText = String(format: "%.1f 秒", Date().timeIntervalSince(startedAt))
                self?.isComplete = true
                self?.loadState = .loaded
            } catch {
                guard !Task.isCancelled else { return }
                self?.loadState = .failed(error.localizedDescription)
            }
        }
    }

    func copyExplanation() {
        guard let explanation else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(explanation.copyableText, forType: .string)
        copied = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            self?.copied = false
        }
    }

    func contextForRelatedConcept(_ concept: String) -> String {
        guard let explanation else { return capture?.surroundingText ?? "" }
        let originalContext = String((capture?.surroundingText ?? "").prefix(900))
        return """
        “\(concept)”来自知识点“\(explanation.title)”的相关概念列表。
        上一层解释：\(explanation.oneLine) \(explanation.definition)
        原始阅读语境：\(originalContext)
        """
    }

    func save() {
        guard let explanation, let capture else { return }
        saveState = .saving
        let vaultPath = settings.vaultPath
        let notesRoot = settings.notesRoot

        Task { [weak self] in
            do {
                let outcome = try await Task.detached(priority: .userInitiated) {
                    try ObsidianStore.save(
                        explanation: explanation,
                        selectedText: capture.text,
                        vaultPath: vaultPath,
                        notesRoot: notesRoot
                    )
                }.value

                switch outcome {
                case .created(let url, let count):
                    self?.saveState = .saved(count == 0 ? "已保存到 Obsidian" : "已保存，并连接 \(count) 条已有笔记")
                    _ = url
                case .alreadyExists(let note):
                    self?.saveState = .duplicate("知识库中已有《\(note.title)》，未重复创建", note.url)
                }
            } catch {
                self?.saveState = .failed(error.localizedDescription)
            }
        }
    }

    func openDuplicate() {
        guard case .duplicate(_, let url) = saveState else { return }
        NSWorkspace.shared.open(url)
    }
}
