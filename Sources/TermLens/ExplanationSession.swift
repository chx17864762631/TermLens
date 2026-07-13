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

    // 长文本拆解术语的懒加载 & 整段保存为笔记相关状态
    @Published private(set) var retrievedKnowledgeSnapshot: [RetrievedKnowledge] = []
    @Published private(set) var savePassageCandidates: [IndexedNote] = []
    @Published var showingSavePassageSheet = false
    @Published private(set) var passageSaveState: SaveState = .idle

    private let settings: SettingsStore
    private var explanationTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?

    /// 当前是否为长文本模式（便于 UI 判断分支）。
    var isPassageMode: Bool {
        explanation?.mode == .passage
    }

    init(settings: SettingsStore) {
        self.settings = settings
    }

    func begin(_ capture: SelectionCapture) {
        explanationTask?.cancel()
        detailTask?.cancel()
        self.capture = capture
        explanation = nil
        loadState = .loading
        saveState = .idle
        passageSaveState = .idle
        savePassageCandidates = []
        showingSavePassageSheet = false
        phaseText = "正在检索本地知识库…"
        retrievalCount = 0
        elapsedText = ""
        copied = false
        isComplete = false
        retrievedKnowledgeSnapshot = []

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
                    // 缓存命中时也要重建本地知识库快照，供术语深入与整段保存使用。
                    let snapshot = await KnowledgeRetriever.shared.retrieve(
                        selectedText: capture.text,
                        surroundingText: capture.surroundingText,
                        vaultPath: vaultPath
                    )
                    self?.retrievalCount = snapshot.count
                    self?.retrievedKnowledgeSnapshot = snapshot
                    return
                }

                let retrieved = await KnowledgeRetriever.shared.retrieve(
                    selectedText: capture.text,
                    surroundingText: capture.surroundingText,
                    vaultPath: vaultPath
                )
                guard !Task.isCancelled else { return }
                self?.retrievalCount = retrieved.count
                self?.retrievedKnowledgeSnapshot = retrieved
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

    /// 懒加载长文本拆解中某个术语的深度解释，就地填充到 termBreakdown[index].detail。
    func loadDetail(for index: Int) {
        guard var current = explanation else { return }
        guard index >= 0, index < current.termBreakdown.count else { return }
        // 已加载或加载中则不重复触发。
        if current.termBreakdown[index].isLoadingDetail { return }
        if !current.termBreakdown[index].detail.isEmpty {
            current.termBreakdown[index].isExpanded.toggle()
            explanation = current
            return
        }
        current.termBreakdown[index].isLoadingDetail = true
        current.termBreakdown[index].isExpanded = true
        explanation = current

        let entry = current.termBreakdown[index]
        let passage = capture?.text ?? ""
        let knowledge = retrievedKnowledgeSnapshot
        guard let provider = settings.activeProvider else { return }
        let key = settings.apiKey(for: provider.id)

        detailTask?.cancel()
        detailTask = Task { [weak self] in
            do {
                let detail = try await ExplanationClient.deepExplain(
                    term: entry.term,
                    in: passage,
                    knowledge: knowledge,
                    provider: provider,
                    apiKey: key
                )
                guard !Task.isCancelled, let self else { return }
                if var updated = self.explanation,
                   index < updated.termBreakdown.count {
                    updated.termBreakdown[index].detail = detail
                    updated.termBreakdown[index].isLoadingDetail = false
                    updated.termBreakdown[index].isExpanded = true
                    self.explanation = updated
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                if var updated = self.explanation,
                   index < updated.termBreakdown.count {
                    updated.termBreakdown[index].detail = "（深入分析加载失败：\(error.localizedDescription)）"
                    updated.termBreakdown[index].isLoadingDetail = false
                    self.explanation = updated
                }
            }
        }
    }

    /// 折叠某个术语的深度分析（不删除已加载内容，下次展开可复用）。
    func toggleDetail(for index: Int) {
        guard var current = explanation, index >= 0, index < current.termBreakdown.count else { return }
        current.termBreakdown[index].isExpanded.toggle()
        explanation = current
    }

    // MARK: - 整段保存为笔记

    var canSavePassage: Bool {
        guard let capture else { return false }
        // 仅长文本模式提供整段保存入口。
        guard isPassageMode || capture.text.count >= 40 else { return false }
        if case .saving = passageSaveState { return false }
        if case .saved = passageSaveState { return false }
        return isComplete || loadState == .loaded
    }

    /// 弹窗前先检索相似笔记，把候选填到 savePassageCandidates。
    func prepareSavePassage() {
        guard let capture else { return }
        passageSaveState = .saving
        let vaultPath = settings.vaultPath
        let knowledge = retrievedKnowledgeSnapshot
        let text = capture.text

        Task { [weak self] in
            let candidates = await Task.detached(priority: .userInitiated) {
                ObsidianStore.findSimilarNotes(
                    for: text,
                    knowledge: knowledge,
                    vaultPath: vaultPath
                )
            }.value
            self?.savePassageCandidates = candidates
            self?.passageSaveState = .idle
            self?.showingSavePassageSheet = true
        }
    }

    /// 用户在弹窗中确认后调用。`into` 为 nil 表示新建。
    func confirmSavePassage(into note: IndexedNote?) {
        guard let capture else { return }
        passageSaveState = .saving
        let vaultPath = settings.vaultPath
        let notesRoot = settings.notesRoot
        let summary = explanation?.passageSummary ?? ""
        let translation = explanation?.translation ?? ""
        let breakdown = explanation?.termBreakdown ?? []
        let text = capture.text
        let target = note

        Task { [weak self] in
            do {
                let outcome = try await Task.detached(priority: .userInitiated) {
                    try ObsidianStore.savePassage(
                        text: text,
                        passageSummary: summary,
                        translation: translation,
                        termBreakdown: breakdown,
                        into: target,
                        vaultPath: vaultPath,
                        notesRoot: notesRoot
                    )
                }.value
                switch outcome {
                case .created(let url, _):
                    self?.passageSaveState = .saved("已保存为新笔记：\(url.lastPathComponent)")
                case .alreadyExists(let existing):
                    self?.passageSaveState = .saved("已追加到《\(existing.title)》")
                }
                NotificationCenter.default.post(name: .termLensPassageSaved, object: nil)
                self?.showingSavePassageSheet = false
            } catch {
                self?.passageSaveState = .failed(error.localizedDescription)
            }
        }
    }

    func openSavedPassage() {
        // 仅做入口兼容；实际打开由 SaveState 间接驱动。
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
