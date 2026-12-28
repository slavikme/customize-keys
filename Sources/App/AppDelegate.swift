import AppKit
import KeysCore
import ServiceManagement
import SwiftUI
import UserNotifications

enum LoginItems { static func open() { SMAppService.openSystemSettingsLoginItems() } }

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private let model = AppModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var toast: NSPanel?
    private var toastTask: Task<Void, Never>?
    private var helper: NSPanel?
    private var helperPermission: Permission?
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.menu()
        setUpStatusItem()
        UNUserNotificationCenter.current().delegate = self
        model.showToast = { [weak self] in self?.showToast($0, symbol: $1) }
        model.onPermissionGranted = { [weak self] _ in self?.closeHelper(); self?.showWindow() }
        model.start()
        observeModel()
        if model.showsOnboarding { showWindow() }
        // Quit cleanly when asked from outside too, so the keyboard always goes back to normal.
        for number in [SIGINT, SIGTERM] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return false }

    // MARK: Window

    func showWindow(_ page: Page? = nil) {
        if let page { model.page = page }
        popover.performClose(nil)
        if window == nil {
            let new = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 700), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                               backing: .buffered, defer: false)
            new.title = AppInfo.name
            new.titlebarAppearsTransparent = true
            new.titleVisibility = .hidden
            new.isReleasedWhenClosed = false
            new.delegate = self
            let host = NSHostingView(rootView: MainView(model: model))
            host.sizingOptions = [.minSize]
            new.contentView = host
            new.center()
            window = new
        }
        // A Dock icon and menus while the window is open, and only the menu bar icon otherwise.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refreshLighting() }

    /// Typing goes to another window then, such as the color panel.
    func windowDidResignKey(_ notification: Notification) { model.stopListening() }

    func applicationDidResignActive(_ notification: Notification) { model.stopListening() }

    func windowDidChangeOcclusionState(_ notification: Notification) { model.isWindowVisible = window?.occlusionState.contains(.visible) == true }

    func windowWillClose(_ notification: Notification) { model.isWindowVisible = false; NSApp.setActivationPolicy(.accessory) }

    // MARK: Menu bar

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.setAccessibilityLabel(AppInfo.name)
        statusItem = item
        popover.behavior = .transient
        let host = NSHostingController(rootView: MenuBarView(model: model) { [weak self] in self?.showWindow($0) })
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Keeps the menu bar icon and helper window in step with the model.
    private func observeModel() {
        withObservationTracking {
            let hasIssue = model.problem != nil || !model.missingPermissions.isEmpty
            statusItem?.button?.image = Self.statusImage(hasIssue: hasIssue)
            statusItem?.button?.appearsDisabled = model.config.settings.paused
            statusItem?.button?.toolTip = hasIssue ? "\(AppInfo.name) needs your attention" : AppInfo.name
            if let permission = model.waitingFor { showHelper(permission) } else { closeHelper() }
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeModel() }
        }
    }

    /// A keycap with an asterisk: the same mark as the app icon, drawn to match the menu bar.
    static func statusImage(hasIssue: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let cap = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 3.25, width: 14.5, height: 13), xRadius: 3.6, yRadius: 3.6)
            cap.lineWidth = 1.5
            cap.stroke()
            let base = NSBezierPath()
            base.move(to: NSPoint(x: 4.5, y: 1.2))
            base.line(to: NSPoint(x: 13.5, y: 1.2))
            base.lineWidth = 1.5
            base.lineCapStyle = .round
            base.stroke()
            if hasIssue {
                NSBezierPath(roundedRect: NSRect(x: 8.2, y: 9, width: 1.6, height: 4.6), xRadius: 0.8, yRadius: 0.8).fill()
                NSBezierPath(ovalIn: NSRect(x: 8.05, y: 5.7, width: 1.9, height: 1.9)).fill()
            } else {
                for turn in 0..<3 {
                    let angle = Double(turn) * .pi / 3 + .pi / 2, arm = NSBezierPath()
                    arm.move(to: NSPoint(x: 9 + cos(angle) * 3.4, y: 9.75 + sin(angle) * 3.4))
                    arm.line(to: NSPoint(x: 9 - cos(angle) * 3.4, y: 9.75 - sin(angle) * 3.4))
                    arm.lineWidth = 1.5
                    arm.lineCapStyle = .round
                    arm.stroke()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: Floating panels

    private static func panel(_ view: some View, clickable: Bool) -> NSPanel {
        let host = NSHostingView(rootView: view)
        host.setFrameSize(host.fittingSize)
        let panel = NSPanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = !clickable
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    private static func place(_ panel: NSPanel, bottom: CGFloat) {
        guard let screen = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: screen.midX - panel.frame.width / 2, y: screen.minY + bottom))
        panel.orderFrontRegardless()
    }

    private func showToast(_ text: String, symbol: String) {
        toast?.close()
        let panel = Self.panel(Toast(text: text, symbol: symbol), clickable: false)
        Self.place(panel, bottom: 80)
        toast = panel
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(min(6, 1.6 + Double(text.count) / 25)))
            if !Task.isCancelled { panel.close() }
        }
    }

    private func showHelper(_ permission: Permission) {
        guard helper == nil || helperPermission != permission else { return }
        closeHelper()
        let panel = Self.panel(PermissionHelper(permission: permission) { [weak self] in self?.model.stopWaiting() }, clickable: true)
        panel.hasShadow = true
        Self.place(panel, bottom: 40)
        helper = panel
        helperPermission = permission
    }

    private func closeHelper() { helper?.close(); helper = nil }

    // MARK: Notifications

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { showWindow(.keys) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner] }

    // MARK: Menus

    @objc private func openSettings() { showWindow(.settings) }
    @objc private func openHelp() { showWindow(.help) }

    private static func menu() -> NSMenu {
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""), menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            return item
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        let main = NSMenu()
        main.addItem(submenu(AppInfo.name, [
            item("About \(AppInfo.name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
            item("Settings…", #selector(openSettings), ","), .separator(),
            item("Hide \(AppInfo.name)", #selector(NSApplication.hide(_:)), "h"), .separator(),
            item("Quit \(AppInfo.name)", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        main.addItem(submenu("Window", [
            item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
        ]))
        main.addItem(submenu("Help", [item("\(AppInfo.name) Help", #selector(openHelp), "?")]))
        return main
    }
}
