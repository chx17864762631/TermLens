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

    var body: some View {
        VStack(spacing: 0) {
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
        HStack(spacing: 10) {
            saveStatus
            Spacer()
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
        if session.loadState == .streaming { return "已显示首段 · 正在补充完整解释…" }
        var parts: [String] = []
        if !session.elapsedText.isEmpty { parts.append(session.elapsedText) }
        if session.retrievalCount > 0 { parts.append("参考本地知识库 \(session.retrievalCount) 条") }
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
