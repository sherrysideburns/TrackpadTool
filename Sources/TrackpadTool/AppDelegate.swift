import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    /// What the welcome window shows, while it is open.
    private var welcomeModel: WelcomeModel?
    private var tabTestWindow: NSWindow?
    private var tabTestModel: TabTestModel?
    private var reportWindow: NSWindow?
    private var calibrationWindow: NSWindow?
    private var updateWindow: NSWindow?
    private var updateTimer: Timer?
    private var retryTimer: Timer?
    private let popover = NSPopover()
    private let status = StatusWatcher.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        applyDockPolicy()

        // Menu bar icon: click for the gesture dropdown.
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.menuBarImage()
            button.target = self
            button.action = #selector(togglePopover)
        }
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        AppRecency.shared.start()
        handle(permission.update(trusted: AX.isTrusted))
        GestureEngine.shared.reconfigure()

        // Trackpads stop sending touches after sleep.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                GestureEngine.shared.restartAfterWake()
                // macOS may have taken Accessibility away meanwhile.
                self?.checkAccessibility()
            }
        }

        // The click watcher can only start once Accessibility is allowed; retry until then.
        // When Accessibility is allowed again after being taken away, the
        // old watcher no longer receives events: make a new one.
        // macOS announces changes to the Accessibility list; check then, and
        // poll only while we're still waiting for permission.
        wasTrusted = AX.isTrusted
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // The new value takes a moment to arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.checkAccessibility() }
        }
        startAccessibilityPolling()

        // Combo files of earlier versions become tiles (once).
        if !SettingsStore.shared.isFirstLaunch { SettingsStore.shared.moveOldComboFiles() }
        SettingsStore.shared.switchAllModulesOnOnce()

        UpdateChecker.shared.onFound = { [weak self] release, byButton in
            self?.showUpdate(release, byButton: byButton)
        }
        // On first launch this waits until the welcome window is closed.
        if !SettingsStore.shared.isFirstLaunch { startUpdateChecks() }

        if SettingsStore.shared.isFirstLaunch {
            showWelcome(firstLaunch: true)
        } else if !AX.isTrusted {
            openSettings()
        }

        // After a crash or freeze, offer once to send a report.
        if Log.previousSessionEndedUnexpectedly && !SettingsStore.shared.isFirstLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.offerReportAfterCrash() }
        }
    }

    private func offerReportAfterCrash() {
        let alert = NSAlert()
        alert.messageText = "TrackpadTool stopped unexpectedly last time"
        alert.informativeText = "That can be a crash, a freeze or Force Quit. Would you like to send a short report so it can be fixed? You'll see it before anything is sent."
        alert.addButton(withTitle: "Report…")
        alert.addButton(withTitle: "Not now")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { showReport() }
    }

    /// The "Report a problem" window.
    func showReport() {
        if reportWindow == nil {
            let view = ReportView { [weak self] in
                self?.reportWindow?.close()
                self?.reportWindow = nil
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "Report a problem"
            window.isReleasedWhenClosed = false
            window.center()
            reportWindow = window
        }
        Log.breadcrumb("Opened Report a problem")
        NSApp.activate(ignoringOtherApps: true)
        reportWindow?.makeKeyAndOrderFront(nil)
    }

    /// The daily check: shortly after the start, then once an hour and after
    /// the Mac wakes it looks whether one is due.
    private func startUpdateChecks() {
        guard updateTimer == nil else { return }
        let check = { UpdateChecker.shared.checkIfDue() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: check)
        let timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in check() }
        timer.tolerance = 60
        updateTimer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            // The network takes a moment to come back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: check)
        }
    }

    /// The "new version" window. From the daily check it comes to the front
    /// without taking over your typing; from "Check now" it takes focus.
    private func showUpdate(_ release: AppRelease, byButton: Bool) {
        let view = UpdateView(
            release: release,
            currentVersion: UpdateChecker.shared.currentVersion,
            onSkip: { [weak self] in
                UpdateChecker.shared.skip(release.version)
                self?.updateWindow?.close()
            },
            onLater: { [weak self] in self?.updateWindow?.close() },
            onDownload: { [weak self] in
                NSWorkspace.shared.open(release.page)
                self?.updateWindow?.close()
            }
        )
        if let window = updateWindow {
            window.contentViewController = NSHostingController(rootView: view)
        } else {
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "A new version of TrackpadTool"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            updateWindow = window
        }
        if byButton {
            NSApp.activate(ignoringOtherApps: true)
            updateWindow?.makeKeyAndOrderFront(nil)
        } else {
            updateWindow?.orderFrontRegardless()
        }
    }

    /// Force press calibration, in its own window (from Settings or the dropdown).
    func showCalibration() {
        if popover.isShown { popover.performClose(nil) }
        GlassMenuController.shared.close()
        if calibrationWindow == nil {
            let view = ForceCalibrationSheet { [weak self] value in
                if let value = value {
                    let store = SettingsStore.shared
                    store.settings.forceCalibration = value
                    store.settings.forceStrength = .matchMac
                    Log.breadcrumb(String(format: "Force press calibrated: macOS force-clicks at %.0f", value))
                    GlassHUD.shared.show(symbol: "hand.point.up.braille", text: "Force press matches macOS")
                }
                self?.calibrationWindow?.close()
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable]
            window.title = "Calibrate force press"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            calibrationWindow = window
        }
        Log.breadcrumb("Opened force press calibration")
        NSApp.activate(ignoringOtherApps: true)
        calibrationWindow?.makeKeyAndOrderFront(nil)
    }

    /// The hidden "Tab test" window (Option-click on the menu bar icon).
    private func showTabTest() {
        if popover.isShown { popover.performClose(nil) }
        GlassMenuController.shared.close()
        if tabTestWindow == nil {
            let model = TabTestModel()
            let window = NSWindow(contentViewController: NSHostingController(rootView: TabTestView(model: model)))
            window.styleMask = [.titled, .closable, .resizable]
            window.title = "Tab test"
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.setContentSize(NSSize(width: 520, height: 600))
            window.center()
            tabTestModel = model
            tabTestWindow = window
        }
        Log.breadcrumb("Opened the tab test")
        NSApp.activate(ignoringOtherApps: true)
        tabTestWindow?.makeKeyAndOrderFront(nil)
        tabTestModel?.read()
    }

    /// The first-launch window: Accessibility, then how to start.
    func showWelcome(firstLaunch: Bool = false) {
        welcomeWindow?.close()
        welcomeWindow = nil
        let model = WelcomeModel()
        welcomeModel = model
        do {
            let view = WelcomeView(status: status, choosesSetup: firstLaunch, model: model, onChoose: { setup in
                SettingsStore.shared.settings = setup.settings
                Log.breadcrumb("First launch: started with \(setup.title)")
            }) { [weak self] setup in
                if let setup = setup {
                    SettingsStore.shared.settings = setup.settings
                    Log.breadcrumb("First launch: started with \(setup.title)")
                }
                self?.welcomeWindow?.close()
                self?.welcomeWindow = nil
                if firstLaunch {
                    NavigationModel.shared.pane = .combos
                    self?.openSettings()
                }
            }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.title = "Welcome to TrackpadTool"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            welcomeWindow = window
        }
        // Practice mode follows the practice page while its window is in front.
        model.onPracticeChanged = { [weak self] in self?.updatePractising() }
        GestureEngine.shared.onPracticeGesture = { [weak model] gesture in
            guard let model = model, Practice.isSuccess(gesture, accessibilityTrusted: AX.isTrusted) else { return }
            model.swipeWorked = true
        }
        status.watch("welcome", true)
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    /// Clicking the Dock icon opens the settings window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    private var wasTrusted = false

    /// The click watcher can only start once Accessibility is allowed, and
    /// needs to be made again after it was taken away and allowed again.
    private func checkAccessibility() {
        let trusted = AX.isTrusted
        let change = permission.update(trusted: trusted)
        if change == .cameBack {
            // Logged once below, in handle(_:).
            GestureEngine.shared.restartClickWatcher()
        } else if trusted && (!wasTrusted || GestureEngine.shared.clickTapFailed) {
            Log.info("Accessibility allowed: restarting the click watcher")
            GestureEngine.shared.restartClickWatcher()
        }
        wasTrusted = trusted
        handle(change)
        // Keep checking for the whole session: macOS can take the permission
        // away while the app runs, and nothing else tells us.
        startAccessibilityPolling()
    }

    private var permission = PermissionWatch()

    /// Says it once when Accessibility goes off (log, icon, notification
    /// bubble) and once when it comes back.
    private func handle(_ change: PermissionWatch.Change?) {
        updateStatusIcon()
        guard let change = change else { return }
        if change == .cameBack {
            Log.info(PermissionWatch.logLine(change))
            PermissionNotice.shared.remove()
        } else {
            Log.warn(PermissionWatch.logLine(change))
            if permission.shouldNotify() { PermissionNotice.shared.show() }
        }
        // Open menus show the notice (or drop it) straight away.
        status.refreshNow()
    }

    /// Every 3 s for as long as the app runs: a cheap AX.isTrusted check, so
    /// a permission taken away while the app runs shows up straight away.
    private func startAccessibilityPolling() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.checkAccessibility()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SettingsStore.shared.saveNow()
        Log.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Double-clicking a .tpt file: open Combo creator and ask to import it.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { $0.pathExtension.lowercased() == "tpt" }) else { return }
        DispatchQueue.main.async {
            NavigationModel.shared.pane = .profiles
            self.openSettings()
            ComboCreatorState.shared.importFile(url)
        }
    }

    /// Dock icon only when "Also show icon in Dock" is on; otherwise menu bar only.
    /// The three-finger hand, drawn as a template so it follows the menu
    /// bar's light or dark look.
    static func menuBarImage() -> NSImage? {
        if let image = NSImage(named: "MenuBarIcon") {
            image.isTemplate = true
            image.size = NSSize(width: 18, height: 18)
            image.accessibilityDescription = "TrackpadTool"
            return image
        }
        return NSImage(systemSymbolName: "hand.raised", accessibilityDescription: "TrackpadTool")
    }

    /// Dimmed while gestures are paused; a small warning mark while
    /// Accessibility is off.
    func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        button.appearsDisabled = !SettingsStore.shared.settings.enabled
        let off = permission.trusted == false
        guard off != iconShowsWarning else { return }
        iconShowsWarning = off
        button.image = off ? Self.menuBarWarningImage() : Self.menuBarImage()
        button.toolTip = off ? "TrackpadTool needs Accessibility permission" : nil
    }

    private var iconShowsWarning = false

    /// The menu bar icon with a warning mark in its corner (still a
    /// template, so it follows the menu bar's light or dark look).
    static func menuBarWarningImage() -> NSImage? {
        guard let base = menuBarImage() else { return nil }
        let badge = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            base.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.6)
            if let badge = badge {
                let b = badge.size
                let spot = NSRect(x: rect.maxX - b.width, y: rect.minY, width: b.width, height: b.height)
                // Clear a ring around the mark so it stands out from the hand.
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                NSBezierPath(ovalIn: spot.insetBy(dx: -1.5, dy: -1.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                badge.draw(in: spot, from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "TrackpadTool, Accessibility permission is off"
        return image
    }

    func applyDockPolicy() {
        NSApp.setActivationPolicy(SettingsStore.shared.settings.showInDock ? .regular : .accessory)
    }

    @objc func togglePopover() {
        guard let button = statusItem.button else { return }
        if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
            showTabTest()
            return
        }
        let glassMenu = GlassMenuController.shared
        if glassMenu.isShown {
            glassMenu.close()
            return
        }
        // Opening a menu looks for trackpads straight away, not at the next 10 s check.
        if !popover.isShown { MultitouchReader.shared.refreshDevicesIfNeeded(now: true) }
        // macOS 26 and later: glass like Control Center (tiles, or in
        // Advanced mode one pane with every gesture). Older macOS: the popover.
        if !popover.isShown && glassAvailable {
            Log.breadcrumb("Opened the glass menu")
            NSApp.activate(ignoringOtherApps: true)
            status.watch("dropdown", true)
            glassMenu.show(below: button, status: status,
                           openSettings: { [weak self] in self?.openSettings() },
                           onClose: { [weak self] in self?.status.watch("dropdown", false) })
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            Log.breadcrumb("Opened the menu bar dropdown")
            NSApp.activate(ignoringOtherApps: true)
            status.watch("dropdown", true)
            // Made when opened, released when closed (memory first).
            if popover.contentViewController == nil {
                let panel = NSHostingController(
                    rootView: MenuBarPanel(status: status, openSettings: { [weak self] in self?.openSettings() })
                        .environmentObject(SettingsStore.shared)
                )
                panel.sizingOptions = .preferredContentSize   // the dropdown grows and shrinks with its list
                popover.contentViewController = panel
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private var settingsCloseToken = 0

    /// A closed Settings window is let go two minutes later (memory first);
    /// opening it again in the meantime keeps it.
    private func releaseSettingsLater() {
        settingsCloseToken += 1
        let token = settingsCloseToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
            guard let self = self, self.settingsCloseToken == token,
                  let window = self.settingsWindow, !window.isVisible else { return }
            window.contentViewController = nil
            self.settingsWindow = nil
        }
    }

    @objc func openSettings() {
        Log.breadcrumb("Opened Settings")
        if popover.isShown { popover.performClose(nil) }
        GlassMenuController.shared.close()
        settingsCloseToken += 1   // keep it: it's open again
        makeSettingsWindow()
        status.watch("settings", true)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    /// The Settings window, made once and kept (hidden while closed).
    private func makeSettingsWindow() {
        if settingsWindow == nil {
            let view = SettingsView().environmentObject(SettingsStore.shared)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = "TrackpadTool"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: view)
            window.setContentSize(NSSize(width: 900, height: 700))
            window.center()
            window.delegate = self
            settingsWindow = window
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            if window === settingsWindow {
                status.watch("settings", false)
                releaseSettingsLater()
            }
            if window === welcomeWindow {
                status.watch("welcome", false)
                // The practice page never outlives its window: gestures work again.
                GestureEngine.shared.setPractising(false)
                GestureEngine.shared.onPracticeGesture = nil
                welcomeModel = nil
                // Not when it only closes to be opened afresh.
                DispatchQueue.main.async {
                    if self.welcomeWindow?.isVisible != true { self.startUpdateChecks() }
                }
            }
            if window === updateWindow { updateWindow = nil }
            if window === calibrationWindow {
                calibrationWindow = nil
                // Force presses work again, whether or not the view noticed it closed.
                ForceCalibration.isActive = false
                DispatchQueue.main.async { GestureEngine.shared.reconfigure() }
            }
            if window === tabTestWindow {
                // The names are forgotten with the window.
                tabTestModel?.close()
                tabTestModel = nil
                window.contentViewController = nil
                tabTestWindow = nil
            }
        }
        DispatchQueue.main.async { self.applyDockPolicy() }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === welcomeWindow { updatePractising() }
    }

    func windowDidResignKey(_ notification: Notification) {
        if (notification.object as? NSWindow) === welcomeWindow { updatePractising() }
    }

    /// Practice mode is on only while the practice page is showing in the front window.
    private func updatePractising() {
        let on = welcomeWindow?.isKeyWindow == true && welcomeModel?.practising != nil
        GestureEngine.shared.setPractising(on)
    }

    func popoverDidClose(_ notification: Notification) {
        status.watch("dropdown", false)
        popover.contentViewController = nil
    }

    @objc func toggleGestures() {
        SettingsStore.shared.settings.enabled.toggle()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    // MARK: Menu bar (shown while the app is in the Dock)

    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About TrackpadTool", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide TrackpadTool", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit TrackpadTool", action: #selector(quit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Paste and Match Style", action: #selector(NSTextView.pasteAsPlainText(_:)), keyEquivalent: "V")
            .keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        // Find (tags are NSFindPanelAction values: 1 = show, 2 = next).
        let find = editMenu.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = 1
        let findNext = editMenu.addItem(withTitle: "Find Next", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "g")
        findNext.tag = 2
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }
}
