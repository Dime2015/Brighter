import AppKit
import SwiftUI

private func installSignalSafetyHandlers() {
    let handler: @convention(c) (Int32) -> Void = { sig in
        EDREngine.restoreSystemGammaImmediately()
        signal(sig, SIG_DFL)
        raise(sig)
    }
    signal(SIGTERM, handler)
    signal(SIGINT, handler)
    atexit {
        EDREngine.restoreSystemGammaImmediately()
    }
}

@MainActor
final class BrighterAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var hudController: BrightnessHUDController!
    private var settingsWindowController: BrighterSettingsWindowController!
    private var ipcServer: BrighterIPCServer!
    private var backgroundActivity: NSObjectProtocol?
    private var globalClickMonitor: Any?
    private let controller = BrighterController.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalSafetyHandlers()
        NSApp.setActivationPolicy(.accessory)

        // Prevent macOS from silently killing or App-Napping this windowless menu bar daemon overnight,
        // while still allowing the MacBook to enter normal idle system sleep with zero battery penalty.
        let pi = ProcessInfo.processInfo
        pi.disableAutomaticTermination("Brighter continuously monitors brightness keys and display state")
        pi.disableSuddenTermination()
        backgroundActivity = pi.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Brighter hardware brightness key monitor"
        )
        BrighterLogger.info("Brighter launched (v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"), accessibility=\(BrightnessKeyInterceptor.isAccessibilityTrusted))")
        if let appIcon = Bundle.main.image(forResource: "AppIcon") {
            NSApp.applicationIconImage = appIcon
        }

        hudController = BrightnessHUDController(controller: controller)
        settingsWindowController = BrighterSettingsWindowController(controller: controller)
        ipcServer = BrighterIPCServer()
        ipcServer.start()
        setupPopover()
        setupStatusItem()

        controller.onHUDTrigger = { [weak self] screen, _ in
            self?.hudController.show(on: screen)
        }
        controller.onStatusIconUpdate = { [weak self] in
            self?.updateStatusItemIcon()
        }
        updateStatusItemIcon()

        if !controller.isAccessibilityGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                self?.showPopover()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        BrighterLogger.flushSync("applicationWillTerminate called; cleaning up EDR & IPC")
        if let activity = backgroundActivity {
            ProcessInfo.processInfo.endActivity(activity)
            backgroundActivity = nil
        }
        ipcServer?.stop()
        controller.shutdownAndRestore()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "Brighter — 内置 XDR 屏幕亮度控制"
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem?.button else { return }
        button.image = MenuBarSunIconRenderer.render(for: controller.currentZone)
    }

    private func setupPopover() {
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(controller: controller) { [weak self] in
                self?.closePopover()
                self?.settingsWindowController.show()
            }
        )
        self.popover = pop
    }

    @objc private func handleStatusItemClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        controller.refreshConflictingApps()
        controller.refreshAccessibilityAndStartTap(promptIfNeeded: false)
        controller.refreshLaunchAtLoginStatus()

        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor in
                    self?.closePopover()
                }
            }
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let primary = controller.primaryDisplay
        let titleNits = primary.map { $0.targetNits <= 0.5 ? "OFF" : "\(Int(round($0.targetNits))) nits" } ?? "Brighter"
        let titleItem = NSMenuItem(title: "Brighter · \(titleNits) (\(controller.currentZone.displayBadge))", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        let awakeLabel = controller.stayAwakeState.isActive
            ? "防休眠：\(controller.stayAwakeState.badgeTitle) (\(controller.stayAwakeFormattedRemaining)) → 下一步"
            : "防休眠息屏切换 (\(controller.preferences.stayAwakeHotkey.displayString))"
        menu.addItem(makeActionItem(awakeLabel, action: #selector(menuCycleStayAwake)))
        menu.addItem(.separator())

        menu.addItem(makeActionItem("全黑灭屏 (0 nits)", action: #selector(menuBlackout)))
        menu.addItem(makeActionItem("600 nits 原生 SDR 满亮", action: #selector(menuSDRMax)))
        menu.addItem(makeActionItem("XDR 舒适目标 (\(Int(round(controller.preferences.jumpXDRNits))) nits)", action: #selector(menuCustomXDR)))
        menu.addItem(makeActionItem("满血 XDR 天花板", action: #selector(menuMaxXDR)))

        menu.addItem(.separator())
        menu.addItem(makeActionItem("打开设置…", action: #selector(menuOpenSettings), keyEquivalent: ","))

        let loginItem = NSMenuItem(title: "开机自启", action: #selector(menuToggleLaunchAtLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = controller.launchAtLogin ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(makeActionItem("退出 Brighter", action: #selector(menuQuit), keyEquivalent: "q"))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeActionItem(_ title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    @objc private func menuCycleStayAwake() { controller.cycleStayAwake(showHUD: true) }
    @objc private func menuBlackout() { controller.jumpToBlackout(showHUD: true) }
    @objc private func menuSDRMax() { controller.jumpToSDRMax(showHUD: true) }
    @objc private func menuCustomXDR() { controller.jumpToCustomXDR(showHUD: true) }
    @objc private func menuMaxXDR() { controller.jumpToMaxXDR(showHUD: true) }
    @objc private func menuOpenSettings() { settingsWindowController.show() }
    @objc private func menuToggleLaunchAtLogin() { controller.setLaunchAtLogin(!controller.launchAtLogin) }
    @objc private func menuQuit() {
        controller.shutdownAndRestore()
        NSApp.terminate(nil)
    }
}

@main
enum BrighterMain {
    static func main() {
        // Handle CLI invocations (`brighter status`, `brighter config set ...`, etc.) without launching a GUI instance.
        if let exitCode = BrighterCLI.runIfCLI(arguments: CommandLine.arguments) {
            exit(exitCode)
        }

        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if let existing = running.first {
                existing.activate()
                return
            }
        }

        let app = NSApplication.shared
        let delegate = BrighterAppDelegate()
        app.delegate = delegate
        app.run()
    }
}
