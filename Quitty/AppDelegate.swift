
//
//  AppDelegate.swift
//  Quitty
//
//  A modern replacement for SwiftQuit, compatible with macOS Tahoe (16+)
//  Automatically quits macOS apps when their last window is closed.
//
//  Uses raw AXObserver APIs directly (no Swindler/AXSwift library dependencies)
//  which broke on macOS Tahoe.
//

import Cocoa
import ServiceManagement
import Sparkle
import Aptabase

// Interceptor for Aptabase network requests to log them in the UI
class AnalyticsNetworkInterceptor: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        if let host = request.url?.host,
           (host == "appstats.ct106.cc" || host == "aptabase.com" || host.hasSuffix(".aptabase.com")),
           URLProtocol.property(forKey: "Handled", in: request) == nil {
            return true
        }
        return false
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }
    
    override func startLoading() {
        let newRequest = (request as NSURLRequest).mutableCopy() as! NSMutableURLRequest
        URLProtocol.setProperty(true, forKey: "Handled", in: newRequest)
        
        let urlStr = request.url?.absoluteString ?? "Unknown URL"
        var paramsStr = "None"
        if let body = request.httpBody ?? request.httpBodyStream?.readAllData() {
            paramsStr = String(data: body, encoding: .utf8) ?? "Binary"
        }
        
        Settings.shared.log("🚀 Aptabase Request: \(urlStr)")
        Settings.shared.log("📦 Params: \(paramsStr)")
        
        URLSession.shared.dataTask(with: newRequest as URLRequest) { [weak self] data, response, error in
            if let error = error {
                Settings.shared.log("❌ Aptabase Error: \(error.localizedDescription)")
                self?.client?.urlProtocol(self!, didFailWithError: error)
                return
            }
            if let response = response as? HTTPURLResponse {
                Settings.shared.log("✅ Aptabase Response Code: \(response.statusCode)")
                if let data = data, let responseText = String(data: data, encoding: .utf8), !responseText.isEmpty {
                    Settings.shared.log("📄 Aptabase Result: \(responseText)")
                }
                self?.client?.urlProtocol(self!, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data = data {
                self?.client?.urlProtocol(self!, didLoad: data)
            }
            self?.client?.urlProtocolDidFinishLoading(self!)
        }.resume()
    }
    
    override func stopLoading() {}
}

extension InputStream {
    func readAllData() -> Data {
        self.open()
        defer { self.close() }
        var data = Data()
        let bufferSize = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while self.hasBytesAvailable {
            let read = self.read(buffer, maxLength: bufferSize)
            if read < 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

@main
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    static func main() {
        // Enforce single instance
        let bundleID = Bundle.main.bundleIdentifier ?? "com.ct106.quitty"
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        
        if runningApps.count > 1 {
            // Send notification to existing instance to show its window
            DistributedNotificationCenter.default().postNotificationName(
                NSNotification.Name(bundleID + ".ShowMainWindow"),
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            
            // Activate the existing instance
            if let existingApp = runningApps.first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
                existingApp.activate(options: .activateIgnoringOtherApps)
            }
            
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    var statusItem: NSStatusItem?
    var settingsWindowController: SettingsWindowController?
    let windowWatcher = WindowWatcher()
    private var watcherStarted = false
    private var purgeTimer: Timer?
    private var isAptabaseInitialized = false
    
    // Sparkle updater
    let updaterController: SPUStandardUpdaterController
    
    override init() {
        // Initialize Sparkle
        updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        URLProtocol.registerClass(AnalyticsNetworkInterceptor.self)
        Settings.shared.log("applicationDidFinishLaunching started")
        
        // Initialize Aptabase if configuration exists
        if let url = Bundle.main.url(forResource: "analytics", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let appKey = config["AptabaseAppKey"] as? String, !appKey.isEmpty {
            
            let host = config["AptabaseHost"] as? String
            NSLog("QuittyDebug: Found analytics configuration")
            Aptabase.shared.initialize(appKey: appKey, with: InitOptions(host: host))
            isAptabaseInitialized = true
            NSLog("QuittyDebug: Aptabase initialized")
            
            let defaults = UserDefaults.standard
            if !defaults.bool(forKey: "hasPromptedForAnalytics") {
                let alert = NSAlert()
                alert.messageText = Settings.shared.localizedString("analytics_prompt_title")
                alert.informativeText = Settings.shared.localizedString("analytics_prompt_desc")
                alert.addButton(withTitle: Settings.shared.localizedString("btn_agree"))
                alert.addButton(withTitle: Settings.shared.localizedString("btn_decline"))
                
                let response = alert.runModal()
                Settings.shared.isAnalyticsEnabled = (response == .alertFirstButtonReturn)
                defaults.set(true, forKey: "hasPromptedForAnalytics")
                NSLog("QuittyDebug: analytics prompt answered: \(Settings.shared.isAnalyticsEnabled)")
            }
            
            NSLog("QuittyDebug: isAnalyticsEnabled: \(Settings.shared.isAnalyticsEnabled)")
            if Settings.shared.isAnalyticsEnabled {
                NSLog("QuittyDebug: Tracking app_launched")
                Aptabase.shared.trackEvent("app_launched")
                Aptabase.shared.flush()
                NSLog("QuittyDebug: Flushed Aptabase")
            }
            
            // Kickstart Aptabase polling which might not start if the app doesn't become active (LSUIElement)
            NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            
            // Also explicitly schedule a flush timer just to be safe
            Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { _ in
                NSLog("QuittyDebug: Periodic flush timer triggered")
                if Settings.shared.isAnalyticsEnabled {
                    Aptabase.shared.flush()
                }
            }
        } else {
            NSLog("QuittyDebug: analytics.json not found or empty.")
            Settings.shared.log("analytics.json not found or empty. Telemetry disabled.")
        }

        // Setup menu bar icon first so the app is always visible
        setupMenuBar()
        Settings.shared.log("setupMenuBar done, statusItem.isVisible = \(statusItem?.isVisible ?? false)")

        // Show settings on first launch or if not launch-hidden or if not authorized
        let settings = Settings.shared
        let isAuthorized = AXIsProcessTrusted()
        print("launchHidden = \(settings.launchHidden), isAuthorized = \(isAuthorized), menubarIconEnabled = \(settings.menubarIconEnabled)")
        
        if !settings.launchHidden || !isAuthorized {
            Settings.shared.log("Showing settings window (launchHidden: \(settings.launchHidden), authorized: \(isAuthorized))...")
            DispatchQueue.main.async {
                self.showSettings()
            }
        }

        if isAuthorized {
            startWatcher()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                if AXIsProcessTrusted() {
                    self?.startWatcher()
                    Settings.shared.objectWillChange.send()
                }
            }
        }

        // Listen for settings updates (like language change) to refresh menu
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSettingsUpdate),
            name: Settings.didUpdateNotification,
            object: nil
        )

        // Listen for internal "ShowMainWindow" signal from other launch attempts
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(showSettings),
            name: NSNotification.Name((Bundle.main.bundleIdentifier ?? "com.ct106.quitty") + ".ShowMainWindow"),
            object: nil
        )

        setupDailyPurgeTimer()
        setupDailyUpdateCheck()
    }

    @objc private func handleSettingsUpdate() {
        setupMenuBar()
        windowWatcher.refreshAllApps()
    }

    func startWatcher() {
        guard !watcherStarted else { return }
        windowWatcher.start()
        watcherStarted = true
        Settings.shared.log("windowWatcher started")
    }

    func applicationWillTerminate(_ notification: Notification) {
        windowWatcher.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showSettings()
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        let authorized = AXIsProcessTrusted()
        
        // Retry starting watcher if not already started
        if !watcherStarted && authorized {
            Settings.shared.log("Permissions granted! Starting watcher...")
            startWatcher()
        }
        
        Settings.shared.objectWillChange.send()
    }

    // MARK: - Accessibility Permissions
    private var requestedAccessibility = false
    private var presentedAccessibilityGuide = false

    private func requestAccessibility(in window: NSWindow) {
        guard !AXIsProcessTrusted() else { return }
        if !requestedAccessibility {
            requestedAccessibility = true
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }

        if #available(macOS 27.3, *) {
            presentAccessibilityGuide(in: window)
        } else {
            // Give older systems time to present the native prompt.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak window] in
                guard let window else { return }
                self?.presentAccessibilityGuide(in: window)
            }
        }
    }

    private func presentAccessibilityGuide(in window: NSWindow) {
        // A visible settings window can lose focus while the system handles the request.
        guard window.isVisible, !presentedAccessibilityGuide, !AXIsProcessTrusted() else { return }
        presentedAccessibilityGuide = true
        let settings = Settings.shared
        let alert = NSAlert()
        alert.messageText = settings.localizedString("alert_perm_title")
        alert.informativeText = settings.accessibilityGuidance
        let primary = alert.addButton(withTitle: settings.localizedString("btn_open_settings"))
        alert.addButton(withTitle: settings.localizedString("btn_ignore"))
        alert.beginSheetModal(for: window) { _ in
            Settings.shared.objectWillChange.send()
        }
        // Intercept the first click so NSAlert keeps the instructions visible.
        primary.target = self
        primary.action = #selector(AppDelegate.openSettingsFromGuide(_:))
    }

    @objc private func openSettingsFromGuide(_ button: NSButton) {
        button.title = Settings.shared.localizedString("btn_done")
        button.action = #selector(finishAccessibilityGuide(_:))
        Self.openAccessibilitySettings()
    }

    @objc private func finishAccessibilityGuide(_ button: NSButton) {
        guard let sheet = button.window else { return }
        sheet.sheetParent?.endSheet(sheet, returnCode: .alertFirstButtonReturn)
    }

    static func openAccessibilitySettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
    }

    // MARK: - Menu Bar

    func setupMenuBar() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        }
        
        if let button = statusItem?.button {
            button.title = "" // Only icon in menu bar
            
            let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .light)
            if let image = NSImage(systemSymbolName: "xmark.app", accessibilityDescription: "Quitty")?
                .withSymbolConfiguration(config) {
                image.isTemplate = true
                button.image = image
            }
        }

        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu

        // Apply visibility from settings
        statusItem?.isVisible = Settings.shared.menubarIconEnabled
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        
        // --- 1. Running Apps Section ---
        let runningApps = NSWorkspace.shared.runningApplications
            .filter { app in
                app.activationPolicy == .regular && app.processIdentifier != ProcessInfo.processInfo.processIdentifier
            }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

        if !runningApps.isEmpty {
            let headerItem = NSMenuItem(title: Settings.shared.localizedString("menu_running_apps"), action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            menu.addItem(headerItem)

            for app in runningApps {
                guard let appName = app.localizedName, let bundleID = app.bundleIdentifier else { continue }
                
                let appItem = NSMenuItem(title: appName, action: nil, keyEquivalent: "")
                let path = app.bundleURL?.path
                if let appPath = path {
                    let icon = NSWorkspace.shared.icon(forFile: appPath)
                    icon.size = NSSize(width: 16, height: 16)
                    appItem.image = icon
                } else {
                    let icon = NSWorkspace.shared.icon(forFileType: "app")
                    icon.size = NSSize(width: 16, height: 16)
                    appItem.image = icon
                }
                
                let submenu = NSMenu()

                let isProtected = Settings.shared.shouldProtectApp(
                    bundlePath: path,
                    bundleID: bundleID,
                    activationPolicy: app.activationPolicy
                )
                if !isProtected {
                    let quitItem = NSMenuItem(title: Settings.shared.localizedString("menu_quit_now"), action: #selector(quitRunningApp(_:)), keyEquivalent: "")
                    quitItem.representedObject = NSNumber(value: app.processIdentifier)
                    quitItem.target = self
                    submenu.addItem(quitItem)
                }
                
                if Settings.shared.shouldQuitApp(bundlePath: path ?? "", bundleID: bundleID, activationPolicy: app.activationPolicy) {
                    let cantQuitItem = NSMenuItem(title: Settings.shared.localizedString("menu_feedback_cant_quit"), action: #selector(feedbackCantQuit(_:)), keyEquivalent: "")
                    cantQuitItem.representedObject = NSNumber(value: app.processIdentifier)
                    cantQuitItem.target = self
                    submenu.addItem(cantQuitItem)
                }
                
                let isInList = Settings.shared.excludedApps.contains(bundleID) || (path.map { Settings.shared.excludedApps.contains($0) } ?? false)
                
                let listActionTitle = isInList 
                    ? Settings.shared.localizedString("menu_remove_from_list")
                    : Settings.shared.localizedString("menu_add_to_list")
                
                let listItem = NSMenuItem(title: listActionTitle, action: #selector(toggleAppInList(_:)), keyEquivalent: "")
                
                var appInfo = ["id": bundleID]
                if let p = path { appInfo["path"] = p }
                listItem.representedObject = appInfo
                listItem.target = self
                submenu.addItem(listItem)
                
                appItem.submenu = submenu
                menu.addItem(appItem)
            }
            menu.addItem(NSMenuItem.separator())
        }
        
        // --- 2. Recently Quit Section ---
        // Deduplicate history by bundleID, keeping only the most recent entry
        var seenBundleIDs = Set<String>()
        var history: [TerminationRecord] = []
        for record in FeedbackEngine.shared.history {
            if !seenBundleIDs.contains(record.bundleID) {
                history.append(record)
                seenBundleIDs.insert(record.bundleID)
            }
            if history.count >= 10 { break }
        }
        
        if !history.isEmpty {
            let headerItem = NSMenuItem(title: Settings.shared.localizedString("menu_recently_quit"), action: nil, keyEquivalent: "")
            headerItem.isEnabled = false
            menu.addItem(headerItem)

            for record in history {
                let appItem = NSMenuItem(title: record.appName, action: nil, keyEquivalent: "")
                var icon = FeedbackEngine.shared.appIcon(for: record)
                icon.size = NSSize(width: 16, height: 16)
                icon = icon.grayscaled()
                appItem.image = icon
                
                let submenu = NSMenu()
                
                let reopenItem = NSMenuItem(title: Settings.shared.localizedString("menu_reopen"), action: #selector(reopenApp(_:)), keyEquivalent: "")
                reopenItem.representedObject = record.bundleID
                submenu.addItem(reopenItem)

                let feedbackItem = NSMenuItem(title: Settings.shared.localizedString("menu_feedback_reopen"), action: #selector(feedbackFalseQuit(_:)), keyEquivalent: "")
                feedbackItem.representedObject = record.id
                feedbackItem.target = self
                submenu.addItem(feedbackItem)
                
                appItem.submenu = submenu
                menu.addItem(appItem)
            }
            menu.addItem(NSMenuItem.separator())
        }
        
        menu.addItem(NSMenuItem(title: Settings.shared.localizedString("menu_settings"), action: #selector(showSettings), keyEquivalent: ","))
        
        // Add "Check for Updates"
        let checkUpdateItem = NSMenuItem(title: Settings.shared.localizedString("menu_check_updates"), action: #selector(manualCheckForUpdates(_:)), keyEquivalent: "")
        checkUpdateItem.target = self
        menu.addItem(checkUpdateItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: Settings.shared.localizedString("menu_quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func feedbackFalseQuit(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let record = FeedbackEngine.shared.history.first(where: { $0.id == id }) else { return }
        
        FeedbackEngine.shared.reportFalseQuit(recordID: id)
        showFeedbackResult(for: record.appName, action: .reopen(bundleID: record.bundleID))
    }

    @objc private func reopenApp(_ sender: NSMenuItem) {
        guard let bundleID = sender.representedObject as? String else { return }
        reopenApp(bundleID: bundleID)
    }

    private func reopenApp(bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitRunningApp(_ sender: NSMenuItem) {
        guard let pid = (sender.representedObject as? NSNumber)?.int32Value else { return }
        quitRunningApp(pid: pid)
    }

    private func quitRunningApp(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid),
              !Settings.shared.shouldProtectApp(
                bundlePath: app.bundleURL?.path,
                bundleID: app.bundleIdentifier,
                activationPolicy: app.activationPolicy
              ) else { return }
        app.terminate()
    }

    @objc private func feedbackCantQuit(_ sender: NSMenuItem) {
        guard let pid = (sender.representedObject as? NSNumber)?.int32Value,
              let app = NSRunningApplication(processIdentifier: pid) else { return }
        
        let bundleID = app.bundleIdentifier ?? ""
        let appName = app.localizedName ?? "Unknown"
        
        FeedbackEngine.shared.reportCantQuit(bundleID: bundleID, appName: appName, pid: pid)
        showFeedbackResult(for: appName, action: .quit(pid: pid))
    }

    private enum FeedbackAction {
        case quit(pid: pid_t)
        case reopen(bundleID: String)
    }

    private func showFeedbackResult(for appName: String, action: FeedbackAction) {
        let alert = NSAlert()
        alert.messageText = Settings.shared.localizedString("alert_feedback_title")
        alert.informativeText = String(format: Settings.shared.localizedString("alert_feedback_msg"), appName)
        switch action {
        case .quit:
            alert.addButton(withTitle: Settings.shared.localizedString("menu_quit_now"))
        case .reopen:
            alert.addButton(withTitle: Settings.shared.localizedString("menu_reopen"))
        }
        alert.addButton(withTitle: Settings.shared.localizedString("btn_ok"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        switch action {
        case .quit(let pid):
            quitRunningApp(pid: pid)
        case .reopen(let bundleID):
            reopenApp(bundleID: bundleID)
        }
    }

    @objc private func toggleAppInList(_ sender: NSMenuItem) {
        guard let appInfo = sender.representedObject as? [String: String],
              let bundleID = appInfo["id"] else { return }
        let path = appInfo["path"]
        
        var list = Settings.shared.excludedApps
        
        let idIndex = list.firstIndex(of: bundleID)
        let pathIndex = path.flatMap { list.firstIndex(of: $0) }
        
        if idIndex != nil || pathIndex != nil {
            let alert = NSAlert()
            alert.messageText = Settings.shared.localizedString("alert_remove_app_title")
            alert.informativeText = Settings.shared.localizedString("alert_remove_app_msg")
            alert.alertStyle = .warning
            alert.addButton(withTitle: Settings.shared.localizedString("menu_remove_from_list"))
            alert.addButton(withTitle: Settings.shared.localizedString("btn_cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }

            list.removeAll { $0 == bundleID || (path != nil && $0 == path) }
        } else {
            // Add it (prefer bundleID)
            list.append(bundleID)
        }
        
        Settings.shared.excludedApps = list
    }

    // MARK: - Settings Window

    @objc func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        guard let window = settingsWindowController?.window else { return }
        if !window.isVisible {
            presentedAccessibilityGuide = false
        }
        settingsWindowController?.showWindow(self)
        requestAccessibility(in: window)
    }

    func hideMenuBarIcon() {
        statusItem?.isVisible = false
    }

    func showMenuBarIcon() {
        statusItem?.isVisible = true
    }

    // MARK: - Daily Resource Purge

    private func setupDailyPurgeTimer() {
        purgeTimer?.invalidate()
        
        let calendar = Calendar.current
        let now = Date()
        
        // Target: Midnight (00:00:00)
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = 0
        components.minute = 0
        components.second = 0
        
        guard var purgeDate = calendar.date(from: components) else { return }
        
        // If it's already past midnight, schedule for the next day
        if purgeDate <= now {
            purgeDate = calendar.date(byAdding: .day, value: 1, to: purgeDate)!
        }
        
        let interval = purgeDate.timeIntervalSince(now)
        Settings.shared.log("Scheduled daily resource purge at 00:00 (in \(Int(interval/3600))h \(Int(interval.truncatingRemainder(dividingBy: 3600)/60))m)")
        
        purgeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            self?.performDailyPurge()
        }
    }

    private func performDailyPurge() {
        Settings.shared.log("Starting scheduled daily resource purge...")

        // This heartbeat intentionally does not follow the anonymous analytics preference.
        // It records one event at midnight while Quitty is running.
        if isAptabaseInitialized {
            Aptabase.shared.trackEvent("app_daily_active")
            Aptabase.shared.flush()
        }
        
        // 1. Tell the watcher to rebuild everything
        windowWatcher.purgeResources()
        
        // 2. Clear old logs in Settings to free memory
        Settings.shared.logs.removeAll()
        Settings.shared.clearWatcherDiagnostics()
        
        // 3. Suggest to the system to reclaim memory
        autoreleasepool {
            // Swift's autoreleasepool combined with the internal re-scans in WindowWatcher 
            // should be enough to drop major resource handles.
        }
        
        // 4. Schedule for the next day
        setupDailyPurgeTimer()
        
        Settings.shared.log("Daily resource purge completed successfully.")
    }

    // MARK: - Updates

    @objc func manualCheckForUpdates(_ sender: Any?) {
        updaterController.checkForUpdates(sender)
    }

    private var updateCheckTimer: Timer?

    private func setupDailyUpdateCheck() {
        // Trigger a background check every 24 hours
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Settings.shared.log("Running automatic daily update check")
            self?.updaterController.updater.checkForUpdatesInBackground()
        }
        
        // Also do an initial check shortly after launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [weak self] in
            Settings.shared.log("Running initial background update check")
            self?.updaterController.updater.checkForUpdatesInBackground()
        }
    }
}

extension NSImage {
    func grayscaled() -> NSImage {
        guard let cgImage = self.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return self }
        let ciImage = CIImage(cgImage: cgImage)
        
        guard let filter = CIFilter(name: "CIColorControls") else { return self }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(0.0, forKey: kCIInputSaturationKey)
        
        guard let outputCIImage = filter.outputImage else { return self }
        
        let rep = NSCIImageRep(ciImage: outputCIImage)
        let nsImage = NSImage(size: self.size)
        nsImage.addRepresentation(rep)
        return nsImage
    }
}
