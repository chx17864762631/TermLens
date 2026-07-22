import AppKit
import SwiftUI

@MainActor
final class BadgePanelController {
    private let panel: NSPanel

    init(onHover: @escaping () -> Void) {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 28, height: 28),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: HoverBadgeView(onHoverBadge: onHover))
    }

    func show(at mouseLocation: NSPoint) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let proposed = NSPoint(x: mouseLocation.x + 8, y: mouseLocation.y - 38)
        let origin = NSPoint(
            x: min(max(proposed.x, visible.minX + 4), visible.maxX - 32),
            y: min(max(proposed.y, visible.minY + 4), visible.maxY - 32)
        )
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
    }

    func hide() { panel.orderOut(nil) }
}

@MainActor
final class ExplanationPanelController {
    private let panel: InteractiveExplanationPanel
    private let session: ExplanationSession
    private var savePassageController: SavePassagePanelController?
    var onRelatedConcept: ((String) -> Void)?
    var onClose: (() -> Void)?

    var frame: NSRect { panel.frame }

    init(session: ExplanationSession) {
        self.session = session
        let savePassageController = SavePassagePanelController(session: session)
        self.savePassageController = savePassageController
        panel = InteractiveExplanationPanel(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 500),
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
        panel.contentView = NSHostingView(rootView: ExplanationView(
            session: session,
            onClose: { [weak self] in
                self?.close()
            },
            onRelatedConcept: { [weak self] concept in
                self?.onRelatedConcept?(concept)
            },
            onSavePassage: { [weak self] in
                guard let self else { return }
                self.session.prepareSavePassage()
                // 弹窗显示由 SwiftUI 监听 showingSavePassageSheet 驱动；
                // 但因为 ExplanationView 在 NSHostingView 中且 panel 非 main window，
                // sheet 行为不稳定，所以这里用独立 panel 承载。
                // 为避免竞态（候选还在检索），延后到下一 runloop 再展示。
                DispatchQueue.main.async {
                    self.savePassageController?.show(anchorFrame: self.panel.frame)
                }
            }
        ))
    }

    func show(for capture: SelectionCapture, adjacentTo parentFrame: NSRect? = nil) {
        session.begin(capture)
        if let parentFrame {
            position(adjacentTo: parentFrame)
        } else {
            position(near: capture.mouseLocation)
        }
        panel.orderFrontRegardless()
    }

    func close(notify: Bool = true) {
        panel.orderOut(nil)
        savePassageController?.close(notify: false)
        if notify { onClose?() }
    }

    func contextForRelatedConcept(_ concept: String) -> String {
        session.contextForRelatedConcept(concept)
    }

    private func position(near point: NSPoint) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size

        var x = point.x + 12
        if x + size.width > visible.maxX { x = point.x - size.width - 12 }

        var y = point.y - size.height - 18
        if y < visible.minY { y = point.y + 18 }

        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func position(adjacentTo parentFrame: NSRect) {
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(parentFrame) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size

        var x = parentFrame.maxX + 10
        if x + size.width > visible.maxX {
            x = parentFrame.minX - size.width - 10
        }
        let y = min(
            max(parentFrame.maxY - size.height, visible.minY + 8),
            visible.maxY - size.height - 8
        )
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private final class InteractiveExplanationPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class TermLensCoordinator {
    private let settings: SettingsStore
    private let selectionMonitor = SelectionMonitor()
    private let badgeController: BadgePanelController
    private let explanationController: ExplanationPanelController
    private var childControllers: [ExplanationPanelController] = []
    private var pendingCapture: SelectionCapture?

    init(settings: SettingsStore) {
        self.settings = settings
        let session = ExplanationSession(settings: settings)
        explanationController = ExplanationPanelController(session: session)

        var hoverAction: (() -> Void)?
        badgeController = BadgePanelController { hoverAction?() }
        hoverAction = { [weak self] in
            guard let self, let capture = self.pendingCapture else { return }
            self.badgeController.hide()
            self.explanationController.show(for: capture)
        }

        selectionMonitor.onSelection = { [weak self] capture in
            Task { @MainActor in
                guard let self else { return }
                self.pendingCapture = capture
                self.closeChildPanels()
                self.explanationController.close(notify: false)
                self.badgeController.show(at: capture.mouseLocation)
            }
        }
        selectionMonitor.onSelectionCleared = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.pendingCapture = nil
                self.badgeController.hide()
                self.explanationController.close(notify: false)
                self.closeChildPanels()
            }
        }

        configureRelatedNavigation(for: explanationController, isRoot: true)
    }

    func start() { selectionMonitor.start() }
    func stop() { selectionMonitor.stop() }

    private func configureRelatedNavigation(
        for controller: ExplanationPanelController,
        isRoot: Bool
    ) {
        controller.onRelatedConcept = { [weak self, weak controller] concept in
            guard let self, let controller else { return }
            self.openRelatedConcept(concept, from: controller)
        }
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            if isRoot {
                self.closeChildPanels()
            } else if let controller {
                self.childControllers.removeAll { $0 === controller }
            }
        }
    }

    private func openRelatedConcept(
        _ concept: String,
        from parent: ExplanationPanelController
    ) {
        if childControllers.count >= 4 {
            childControllers.removeFirst().close(notify: false)
        }

        let session = ExplanationSession(settings: settings)
        let child = ExplanationPanelController(session: session)
        configureRelatedNavigation(for: child, isRoot: false)
        childControllers.append(child)

        let capture = SelectionCapture(
            text: concept,
            surroundingText: parent.contextForRelatedConcept(concept),
            mouseLocation: NSPoint(x: parent.frame.maxX, y: parent.frame.maxY)
        )
        child.show(for: capture, adjacentTo: parent.frame)
    }

    private func closeChildPanels() {
        childControllers.forEach { $0.close(notify: false) }
        childControllers.removeAll()
    }
}
