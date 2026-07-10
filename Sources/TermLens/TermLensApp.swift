import AppKit
import SwiftUI

@main
enum TermLensMain {
    static func main() {
        if CommandLine.arguments.contains("--self-test") {
            do {
                try SelfTest.run()
                print("TermLens self-test passed")
                exit(EXIT_SUCCESS)
            } catch {
                fputs("TermLens self-test failed: \(error)\n", stderr)
                exit(EXIT_FAILURE)
            }
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore()
    private var coordinator: TermLensCoordinator?
    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        configureStatusItem()

        coordinator = TermLensCoordinator(settings: settings)
        coordinator?.start()
        _ = SelectionMonitor.requestAccessibilityPermission()
        showMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        settings.refreshAccessibilityStatus()
        coordinator?.start()
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "text.magnifyingglass", accessibilityDescription: "TermLens")
        item.button?.toolTip = "TermLens · 术语解释"

        let menu = NSMenu()
        let state = NSMenuItem(title: "TermLens 正在后台运行", action: nil, keyEquivalent: "")
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "打开主窗口", action: #selector(showMainWindow), keyEquivalent: "o"))
        menu.addItem(NSMenuItem(title: "请求辅助功能权限", action: #selector(requestPermission), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 TermLens", action: #selector(quit), keyEquivalent: "q"))
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func showMainWindow() {
        if mainWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(store: settings))
            let window = NSWindow(contentViewController: controller)
            window.title = "TermLens"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 720, height: 520))
            window.minSize = NSSize(width: 720, height: 520)
            window.isReleasedWhenClosed = false
            window.center()
            mainWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showMainWindow() }
        return true
    }

    @objc private func requestPermission() {
        settings.requestAccessibilityPermission()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
