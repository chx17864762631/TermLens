import SwiftUI

struct HoverBadgeView: View {
    let onHoverBadge: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(TermLensTheme.ink)
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.5)
            Image(systemName: "text.magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TermLensTheme.accentSoft)
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { onHoverBadge() }
        }
        .accessibilityLabel("解释选中文本")
    }
}

struct ExplanationView: View {
    @ObservedObject var session: ExplanationSession
    let onClose: () -> Void
    let onRelatedConcept: (String) -> Void
    var onSavePassage: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            translationBar
            header
            Divider().overlay(TermLensTheme.hairline)
            content
            Divider().overlay(TermLensTheme.hairline)
            footer
        }
        .frame(width: 430, height: 500)
        .background(TermLensTheme.panel)
        .foregroundStyle(TermLensTheme.ink)
    }

    @ViewBuilder
    private var translationBar: some View {
        if let explanation = session.explanation, !explanation.translation.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "character.book.closed")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(TermLensTheme.accent)
                    Text("译文")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(TermLensTheme.accent)
                    Spacer(minLength: 0)
                }
                Text(explanation.translation)
                    .font(.system(size: 12))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TermLensTheme.accentSoft)
            .overlay(
                Rectangle()
                    .fill(TermLensTheme.accent.opacity(0.25))
                    .frame(height: 0.5),
                alignment: .bottom
            )
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(TermLensTheme.accent)
                .frame(width: 4, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.explanation?.title ?? session.capture?.text ?? "正在识别")
                    .font(.system(size: 20, weight: .semibold, design: .serif))
                    .lineLimit(1)
                    .textSelection(.enabled)
                Text(session.explanation?.domain ?? "就地解释")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(TermLensTheme.secondaryInk)
                    .textCase(.uppercase)
            }

            Spacer()
            if session.isComplete {
                Button {
                    session.copyExplanation()
                } label: {
                    Image(systemName: session.copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(session.copied ? TermLensTheme.accent : TermLensTheme.secondaryInk)
                .accessibilityLabel(session.copied ? "已复制" : "复制全部解释")
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .foregroundStyle(TermLensTheme.secondaryInk)
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(TermLensTheme.canvas)
    }

    @ViewBuilder
    private var content: some View {
        switch session.loadState {
        case .idle, .loading:
            loadingView
        case .streaming:
            if let explanation = session.explanation {
                explanationContent(explanation)
            } else {
                loadingView
            }
        case .failed(let message):
            errorView(message)
        case .loaded:
            if let explanation = session.explanation {
                explanationContent(explanation)
            } else {
                errorView("没有可显示的解释。")
            }
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.small)
                .tint(TermLensTheme.accent)
            Text(session.phaseText)
                .font(.system(size: 13))
                .foregroundStyle(TermLensTheme.secondaryInk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(TermLensTheme.panel)
    }

    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 20))
                .foregroundStyle(TermLensTheme.warning)
            Text("暂时无法解释")
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(TermLensTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
            Text("可从菜单栏打开设置，检查模型名称、Provider 地址和 API Key。")
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.secondaryInk)
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func explanationContent(_ value: Explanation) -> some View {
        // 纯文本回退：模型没返回 JSON 时把原始文本展示出来。
        if !value.textFallback.isEmpty && value.passageSummary.isEmpty && value.definition.isEmpty && value.oneLine == String(value.textFallback.prefix(80)) {
            return AnyView(
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        sectionLabel("模型原始回复")
                        Text(value.textFallback)
                            .font(.system(size: 13))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("模型未返回结构化 JSON，已退化为纯文本展示。")
                            .font(.system(size: 10))
                            .foregroundStyle(TermLensTheme.secondaryInk)
                    }
                    .padding(18)
                }
            )
        }

        switch value.mode {
        case .passage:
            return AnyView(passageContent(value))
        case .term:
            return AnyView(termContent(value))
        }
    }

    private func passageContent(_ value: Explanation) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !value.passageSummary.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        sectionLabel("整段分析")
                        Text(value.passageSummary)
                            .font(.system(size: 13))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !value.termBreakdown.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("术语拆解（\(value.termBreakdown.count)）")
                        VStack(spacing: 6) {
                            ForEach(Array(value.termBreakdown.enumerated()), id: \.element.id) { index, entry in
                                termBreakdownRow(index: index, entry: entry)
                            }
                        }
                    }
                }

                if !value.relatedConcepts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("可继续深挖")
                        FlowLayout(spacing: 6) {
                            ForEach(value.relatedConcepts, id: \.self) { concept in
                                Button {
                                    onRelatedConcept(concept)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(concept)
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(TermLensTheme.accentSoft)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("在新窗口解释“\(concept)”")
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func termBreakdownRow(index: Int, entry: TermEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.term)
                            .font(.system(size: 12, weight: .semibold))
                        if !entry.translated.isEmpty && entry.translated != entry.term {
                            Text(entry.translated)
                                .font(.system(size: 11))
                                .foregroundStyle(TermLensTheme.accent)
                        }
                    }
                    if !entry.gloss.isEmpty {
                        Text(entry.gloss)
                            .font(.system(size: 11))
                            .foregroundStyle(TermLensTheme.secondaryInk)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if entry.isLoadingDetail {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                } else {
                    Button {
                        session.loadDetail(for: index)
                    } label: {
                        Image(systemName: entry.isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(TermLensTheme.secondaryInk)
                    .accessibilityLabel(entry.isExpanded ? "收起深入分析" : "展开深入分析")
                }
            }
            if entry.isExpanded, !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.system(size: 11))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TermLensTheme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func termContent(_ value: Explanation) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(value.oneLine)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .lineSpacing(3)
                    .textSelection(.enabled)

                explanationSection("它是什么", value.definition)
                explanationSection("为什么重要", value.whyItMatters)
                explanationSection("放到当前语境里", value.inContext)
                explanationSection("一个例子", value.example)

                if !value.relatedConcepts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("相关概念")
                        FlowLayout(spacing: 6) {
                            ForEach(value.relatedConcepts, id: \.self) { concept in
                                Button {
                                    onRelatedConcept(concept)
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(concept)
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(TermLensTheme.accentSoft)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help("在新窗口解释“\(concept)”")
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func explanationSection(_ title: String, _ text: String) -> some View {
        Group {
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    sectionLabel(title)
                    Text(text)
                        .font(.system(size: 13))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(0.5)
            .foregroundStyle(TermLensTheme.accent)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            saveStatus
            Spacer()
            if session.canSavePassage {
                Button {
                    onSavePassage?()
                } label: {
                    Image(systemName: passageSaveIcon)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(passageSaveForeground)
                .background(TermLensTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(TermLensTheme.hairline, lineWidth: 1)
                )
                .disabled(!canConfirmPassage)
                .accessibilityLabel(passageSaveAccessibilityLabel)
                .help("把整段原文保存为笔记（可新建或并入已有笔记）")
            }
            Button {
                session.save()
            } label: {
                Label(saveButtonTitle, systemImage: saveButtonIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(canSave ? TermLensTheme.ink : TermLensTheme.hairline)
                    .foregroundStyle(canSave ? Color.white : TermLensTheme.secondaryInk)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .accessibilityLabel("保存解释到 Obsidian")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(TermLensTheme.canvas)
    }

    private var passageSaveIcon: String {
        if case .saved = session.passageSaveState { return "checkmark" }
        return "square.and.arrow.down.on.square"
    }

    private var passageSaveForeground: Color {
        if case .saved = session.passageSaveState { return TermLensTheme.accent }
        return TermLensTheme.secondaryInk
    }

    private var canConfirmPassage: Bool {
        if case .saving = session.passageSaveState { return false }
        return true
    }

    private var passageSaveAccessibilityLabel: String {
        if case .saved(let message) = session.passageSaveState { return message }
        return "将整段文字保存为笔记"
    }

    @ViewBuilder
    private var saveStatus: some View {
        switch session.saveState {
        case .idle:
            Text(resultMetadata)
                .foregroundStyle(TermLensTheme.secondaryInk)
        case .saving:
            Text("正在检索知识库…")
                .foregroundStyle(TermLensTheme.secondaryInk)
        case .saved(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .foregroundStyle(TermLensTheme.accent)
        case .duplicate(let message, _):
            Button(message) { session.openDuplicate() }
                .buttonStyle(.plain)
                .foregroundStyle(TermLensTheme.warning)
                .lineLimit(1)
        case .failed(let message):
            Text(message)
                .foregroundStyle(Color.red.opacity(0.8))
                .lineLimit(1)
        }
    }

    private var resultMetadata: String {
        // 后台正在检索/增强时优先提示阶段状态，避免和 elapsedText 互相覆盖。
        if !session.phaseText.isEmpty {
            return session.phaseText
        }
        if session.loadState == .streaming { return "已显示首段 · 正在补充完整解释…" }
        var parts: [String] = []
        if !session.elapsedText.isEmpty { parts.append(session.elapsedText) }
        if session.retrievalCount > 0 && !session.didEnhanceWithLocalKnowledge {
            parts.append("参考本地知识库 \(session.retrievalCount) 条")
        }
        return parts.isEmpty ? "保存前会先检索重复词条" : parts.joined(separator: " · ")
    }

    private var canSave: Bool {
        guard session.loadState == .loaded, session.saveState != .saving else { return false }
        if case .saved = session.saveState { return false }
        return true
    }

    private var saveButtonTitle: String {
        if case .saved = session.saveState { return "已保存" }
        return "存入知识库"
    }

    private var saveButtonIcon: String {
        if case .saved = session.saveState { return "checkmark" }
        return "bookmark"
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: width, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
