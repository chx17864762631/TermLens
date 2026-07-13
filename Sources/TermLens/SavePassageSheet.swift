import AppKit
import SwiftUI

/// 弹窗自动关闭信号：保存成功后由 ExplanationSession 发出。
extension Notification.Name {
    static let termLensPassageSaved = Notification.Name("termLensPassageSaved")
}

/// 「整段保存为笔记」弹窗视图：让用户在「新建独立笔记 / 追加到已有笔记 / 取消」之间选择。
/// 由 ExplanationPanelController 在一个新的小 NSPanel 中承载，避免与悬浮解释面板的层级冲突。
struct SavePassageSheetView: View {
    @ObservedObject var session: ExplanationSession
    let onClose: () -> Void

    @State private var selection: SavePassageChoice = .createNew

    enum SavePassageChoice {
        case createNew
        case appendTo(IndexedNote)
    }

    private func choicesEqual(_ lhs: SavePassageChoice, _ rhs: SavePassageChoice) -> Bool {
        switch (lhs, rhs) {
        case (.createNew, .createNew): return true
        case (.appendTo(let a), .appendTo(let b)): return a.url == b.url
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            previewBlock
            if session.savePassageCandidates.isEmpty {
                emptyCandidatesHint
            } else {
                candidateList
            }
            footer
        }
        .padding(18)
        .frame(width: 420)
        .background(TermLensTheme.panel)
        .foregroundStyle(TermLensTheme.ink)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("将整段文字保存为笔记")
                .font(.system(size: 15, weight: .semibold))
            Text("TermLens 会先检索知识库，让你决定是新建一篇笔记还是并入已有笔记。")
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var previewBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("即将保存")
            Text(previewText)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(4)
                .foregroundStyle(TermLensTheme.secondaryInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(TermLensTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .textSelection(.enabled)
        }
    }

    private var previewText: String {
        let raw = session.capture?.text ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "（无内容）" : String(trimmed.prefix(80)) + (trimmed.count > 80 ? "…" : "")
    }

    private var emptyCandidatesHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("可选目标")
            Text("知识库中没有发现明显相似的笔记，建议直接新建。")
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.secondaryInk)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TermLensTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var candidateList: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel("可选目标")
            VStack(spacing: 4) {
                choiceRow(.createNew, title: "新建独立笔记", icon: "doc.badge.plus", hint: "在 \(settingsNotesRoot)/笔记/ 下新建一篇") {
                    selection = .createNew
                }
                ForEach(Array(session.savePassageCandidates.enumerated()), id: \.offset) { _, note in
                    let choice = SavePassageChoice.appendTo(note)
                    choiceRow(choice, title: "追加到《\(note.title)》", icon: "square.and.arrow.down.on.square", hint: note.aliases.isEmpty ? nil : "别名：\(note.aliases.joined(separator: "、"))") {
                        selection = choice
                    }
                }
            }
        }
    }

    private func choiceRow(
        _ choice: SavePassageChoice,
        title: String,
        icon: String,
        hint: String?,
        onTap: @escaping () -> Void
    ) -> some View {
        let isSelected = choicesEqual(selection, choice)
        return Button(action: onTap) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? TermLensTheme.accent : TermLensTheme.secondaryInk)
                    .font(.system(size: 13))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: icon)
                            .font(.system(size: 10))
                            .foregroundStyle(TermLensTheme.accent)
                        Text(title)
                            .font(.system(size: 12, weight: .medium))
                    }
                    if let hint {
                        Text(hint)
                            .font(.system(size: 10))
                            .foregroundStyle(TermLensTheme.secondaryInk)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? TermLensTheme.accentSoft : TermLensTheme.canvas)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? TermLensTheme.accent : TermLensTheme.hairline, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            passageSaveStatus
            Spacer()
            Button("取消") {
                onClose()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(TermLensTheme.secondaryInk)
            Button {
                confirm()
            } label: {
                Label("保存", systemImage: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(canConfirm ? TermLensTheme.ink : TermLensTheme.hairline)
                    .foregroundStyle(canConfirm ? Color.white : TermLensTheme.secondaryInk)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canConfirm)
        }
    }

    @ViewBuilder
    private var passageSaveStatus: some View {
        switch session.passageSaveState {
        case .idle:
            EmptyView()
        case .saving:
            Text("正在保存…")
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.secondaryInk)
        case .saved(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.accent)
                .lineLimit(1)
        case .duplicate(let message, _):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(TermLensTheme.warning)
                .lineLimit(1)
        case .failed(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(Color.red.opacity(0.8))
                .lineLimit(1)
        }
    }

    private var canConfirm: Bool {
        if case .saving = session.passageSaveState { return false }
        return true
    }

    private var settingsNotesRoot: String {
        "TermLens"
    }

    private func confirm() {
        switch selection {
        case .createNew:
            session.confirmSavePassage(into: nil)
        case .appendTo(let note):
            session.confirmSavePassage(into: note)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(0.5)
            .foregroundStyle(TermLensTheme.accent)
    }
}

@MainActor
final class SavePassagePanelController {
    private var panel: NSPanel?
    private weak var session: ExplanationSession?
    private var cancellableObservation: NSKeyValueObservation?
    private var statusObserver: NSObjectProtocol?

    init(session: ExplanationSession) {
        self.session = session
    }

    func show(anchorFrame: NSRect) {
        close(notify: false)
        guard let session else { return }

        let panel = InteractiveSavePanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 460),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let controller = self
        panel.contentView = NSHostingView(rootView: SavePassageSheetView(
            session: session,
            onClose: { [weak controller] in
                controller?.close()
            }
        ))
        position(panel: panel, anchorFrame: anchorFrame)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        // 监听保存成功后自动关闭弹窗（延迟一点让用户看到「已保存」反馈）。
        statusObserver = NotificationCenter.default.addObserver(
            forName: .termLensPassageSaved,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self?.close()
            }
        }
        _ = controller
    }

    func close(notify: Bool = true) {
        panel?.orderOut(nil)
        panel = nil
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
            self.statusObserver = nil
        }
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
    }

    private func position(panel: NSPanel, anchorFrame: NSRect) {
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchorFrame) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSRect(x: 0, y: 0, width: 420, height: 460).size

        var x = anchorFrame.midX - size.width / 2
        var y = anchorFrame.minY - size.height - 10
        if y < visible.minY + 8 { y = anchorFrame.maxY + 10 }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private final class InteractiveSavePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
