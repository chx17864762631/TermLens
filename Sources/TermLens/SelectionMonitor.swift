import AppKit
import ApplicationServices

final class SelectionMonitor {
    var onSelection: ((SelectionCapture) -> Void)?
    var onSelectionCleared: (() -> Void)?

    private var globalMouseMonitor: Any?
    private var mouseDownLocation: NSPoint?

    func start() {
        stop()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            DispatchQueue.main.async {
                self?.handleMouseEvent(event)
            }
        }
    }

    func stop() {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        globalMouseMonitor = nil
        mouseDownLocation = nil
    }

    deinit { stop() }

    private func handleMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            mouseDownLocation = NSEvent.mouseLocation
            onSelectionCleared?()
        case .leftMouseUp:
            let mouseUpLocation = NSEvent.mouseLocation
            let mouseDownLocation = mouseDownLocation ?? mouseUpLocation
            self.mouseDownLocation = nil

            guard Self.isSelectionGesture(
                from: mouseDownLocation,
                to: mouseUpLocation,
                clickCount: event.clickCount,
                modifierFlags: event.modifierFlags
            ) else { return }
            scheduleCapture(at: mouseUpLocation)
        default:
            break
        }
    }

    static func isSelectionGesture(
        from mouseDown: NSPoint,
        to mouseUp: NSPoint,
        clickCount: Int,
        modifierFlags: NSEvent.ModifierFlags
    ) -> Bool {
        let distance = hypot(mouseUp.x - mouseDown.x, mouseUp.y - mouseDown.y)
        return distance >= 4 || clickCount >= 2 || modifierFlags.contains(.shift)
    }

    private func scheduleCapture(at mouseLocation: NSPoint, delay: TimeInterval = 0.12) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            if var capture = Self.readAccessibilitySelection() {
                capture = SelectionCapture(
                    text: capture.text,
                    surroundingText: capture.surroundingText,
                    mouseLocation: mouseLocation
                )
                self.onSelection?(capture)
                return
            }
            Self.readSelectionUsingClipboard(mouseLocation: mouseLocation) { [weak self] capture in
                guard let capture else { return }
                self?.onSelection?(capture)
            }
        }
    }

    static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func readAccessibilitySelection() -> SelectionCapture? {
        let system = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        ) == .success,
        let focusedValue else { return nil }

        let focused = unsafeBitCast(focusedValue, to: AXUIElement.self)
        var selectedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            focused,
            kAXSelectedTextAttribute as CFString,
            &selectedValue
        ) == .success,
        let text = selectedValue as? String else { return nil }

        let selectedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedText.isEmpty, selectedText.count <= 4_000 else { return nil }
        if let rangeLength = selectedRangeLength(from: focused), rangeLength <= 0 {
            return nil
        }

        let directContext = surroundingText(from: focused, selected: selectedText)
        let context = directContext.isEmpty
            ? contextNearMouse(selected: selectedText)
            : directContext

        return SelectionCapture(
            text: selectedText,
            surroundingText: context,
            mouseLocation: NSEvent.mouseLocation
        )
    }

    private static func readSelectionUsingClipboard(
        mouseLocation: NSPoint,
        completion: @escaping (SelectionCapture?) -> Void
    ) {
        guard AXIsProcessTrusted() else {
            completion(nil)
            return
        }

        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot.capture(from: pasteboard)
        let sentinel = "__TERMLENS_SELECTION_\(UUID().uuidString)__"
        pasteboard.clearContents()
        pasteboard.setString(sentinel, forType: .string)

        postCopyShortcut()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            let copied = pasteboard.string(forType: .string)
            snapshot.restore(to: pasteboard)

            guard let copied else {
                completion(nil)
                return
            }
            let text = copied.trimmingCharacters(in: .whitespacesAndNewlines)
            guard copied != sentinel, !text.isEmpty, text.count <= 4_000 else {
                completion(nil)
                return
            }
            completion(SelectionCapture(
                text: text,
                surroundingText: contextNearMouse(selected: text),
                mouseLocation: mouseLocation
            ))
        }
    }

    private static func contextNearMouse(selected: String) -> String {
        guard let location = CGEvent(source: nil)?.location else { return "" }
        let system = AXUIElementCreateSystemWide()
        var positionedElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            system,
            Float(location.x),
            Float(location.y),
            &positionedElement
        ) == .success,
        let positionedElement else { return "" }

        var candidates: [String] = []
        var current: AXUIElement? = positionedElement
        var ancestors: [AXUIElement] = []

        for _ in 0..<7 {
            guard let element = current else { break }
            ancestors.append(element)
            candidates.append(contentsOf: textAttributes(of: element))
            current = parent(of: element)
        }

        if let containing = candidates.first(where: { contains($0, selected: selected) }) {
            return contextWindow(in: containing, around: selected)
        }

        for ancestor in ancestors.prefix(4) {
            var remainingNodes = 80
            let nearbyText = collectDescendantText(
                from: ancestor,
                depth: 0,
                remainingNodes: &remainingNodes
            )
            if contains(nearbyText, selected: selected) {
                return contextWindow(in: nearbyText, around: selected)
            }
        }

        let fallback = candidates
            .map(cleanContext)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return String(fallback.prefix(1_200))
    }

    private static func textAttributes(of element: AXUIElement) -> [String] {
        [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap { attribute in
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
                return nil
            }
            if let string = value as? String { return string }
            if let attributed = value as? NSAttributedString { return attributed.string }
            return nil
        }
    }

    private static func parent(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXParentAttribute as CFString,
            &value
        ) == .success,
        let value else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXChildrenAttribute as CFString,
            &value
        ) == .success,
        let values = value as? [Any] else { return [] }
        return values.map { unsafeBitCast($0 as AnyObject, to: AXUIElement.self) }
    }

    private static func collectDescendantText(
        from element: AXUIElement,
        depth: Int,
        remainingNodes: inout Int
    ) -> String {
        guard depth <= 3, remainingNodes > 0 else { return "" }
        remainingNodes -= 1

        var pieces = textAttributes(of: element)
        for child in children(of: element) {
            guard remainingNodes > 0 else { break }
            pieces.append(collectDescendantText(
                from: child,
                depth: depth + 1,
                remainingNodes: &remainingNodes
            ))
        }
        return pieces.map(cleanContext).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func contains(_ text: String, selected: String) -> Bool {
        text.range(of: selected, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func contextWindow(in text: String, around selected: String) -> String {
        let cleaned = cleanContext(text)
        guard let range = cleaned.range(
            of: selected,
            options: [.caseInsensitive, .diacriticInsensitive]
        ) else { return String(cleaned.prefix(1_200)) }

        let nsText = cleaned as NSString
        let nsRange = NSRange(range, in: cleaned)
        let start = max(0, nsRange.location - 520)
        let end = min(nsText.length, nsRange.location + nsRange.length + 520)
        return nsText.substring(with: NSRange(location: start, length: end - start))
    }

    private static func cleanContext(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func selectedRangeLength(from element: AXUIElement) -> CFIndex? {
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &rangeValue
        ) == .success,
        let rangeValue else { return nil }

        var range = CFRange()
        guard AXValueGetValue(unsafeBitCast(rangeValue, to: AXValue.self), .cfRange, &range) else {
            return nil
        }
        return range.length
    }

    private static func postCopyShortcut() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: false) else { return }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private static func surroundingText(from element: AXUIElement, selected: String) -> String {
        var value: CFTypeRef?
        var rangeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
              let fullText = value as? String,
              AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
              let rangeValue else { return "" }

        var range = CFRange()
        guard AXValueGetValue(unsafeBitCast(rangeValue, to: AXValue.self), .cfRange, &range),
              range.location >= 0, range.length >= 0 else { return "" }

        let nsText = fullText as NSString
        guard range.location <= nsText.length else { return "" }
        let start = max(0, range.location - 220)
        let end = min(nsText.length, range.location + range.length + 220)
        let context = nsText.substring(with: NSRange(location: start, length: end - start))
        return context == selected ? "" : context
    }
}

private struct PasteboardSnapshot {
    struct Item {
        let values: [(NSPasteboard.PasteboardType, Data)]
    }

    let items: [Item]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let items = (pasteboard.pasteboardItems ?? []).map { item in
            Item(values: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }
        return PasteboardSnapshot(items: items)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restoredItems: [NSPasteboardItem] = items.map { snapshot in
            let item = NSPasteboardItem()
            for (type, data) in snapshot.values {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }
}
