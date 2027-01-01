
//
//  Settings.swift
//  Quitty
//

import SwiftUI
import ServiceManagement
import Cocoa

struct WatcherDiagnosticRow: Identifiable {
    let id: String
    let appName: String
    let bundleIdentifier: String?
    let bundlePath: String?
    let totalTrackedMs: Int
    let loadHistory: [Double]
    let axChecks: Int
    let axAverageMs: Int
    let cgChecks: Int
    let cgAverageMs: Int
    let rescueScans: Int
    let notifications: Int
    let duplicateSkips: Int
}

enum LogTone {
    case neutral
    case success
    case warning
    case failure
}

struct LogEntry: Identifiable {
    let id = UUID()
    let timestamp: String
    let message: String
    let tone: LogTone

    var line: String {
        "[\(timestamp)] \(message)"
    }
}

/// Uses only public Accessibility APIs. macOS 27.3 can authorize individual
/// target apps, and AXIsProcessTrusted() alone no longer means all-app access.
/// Never cache a user's authorization: the OS may change it at any moment.
enum AppControlPermission {
    enum Scope { case none, selectedApps, allApps }

    static var scope: Scope {
        if #available(macOS 27.3, *) {
            if canControlAllApps { return .allApps }
            return AXIsProcessTrusted() ? .selectedApps : .none
        }
        return AXIsProcessTrusted() ? .allApps : .none
    }

    private static var canControlAllApps: Bool {
        if #available(macOS 27.3, *) {
            return check(target: kAXTrustedCheckTargetAllApplications as String)
        }
        return AXIsProcessTrusted()
    }

    static func canControl(_ app: NSRunningApplication) -> Bool {
        if #available(macOS 27.3, *) {
            guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else {
                // Without an identity, we cannot infer a scoped grant.
                return canControlAllApps
            }
            return check(target: bundleID)
        }
        return AXIsProcessTrusted()
    }

    @available(macOS 27.3, *)
    private static func check(target: String) -> Bool {
        let targetKey = kAXTrustedCheckOptionTargetBundleIdentifier as String
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        // Advisory check only, with explicit false to avoid a system dialog for
        // every background app. The following AX calls must still succeed.
        return AXIsProcessTrustedWithOptions([targetKey: target, promptKey: false] as CFDictionary)
    }
}

class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard
    private static let logDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    static let didUpdateNotification = Notification.Name("QuittySettingsDidUpdate")
    
    // Captured logs for UI display
    @Published var logs: [LogEntry] = []
    @Published var watcherDiagnostics: [WatcherDiagnosticRow] = []
    @Published var watcherDiagnosticsUpdatedAt: Date?
    var isWatcherDiagnosticsVisible = false
    private let maxLogLines = 100

    func log(_ message: String) {
        print("Quitty: \(message)")
        DispatchQueue.main.async {
            let timestamp = Self.logDateFormatter.string(from: Date())
            let entry = LogEntry(timestamp: timestamp, message: message, tone: Self.inferLogTone(for: message))
            self.logs.append(entry)
            if self.logs.count > self.maxLogLines {
                self.logs.removeFirst()
            }
        }
    }

    var exportedLogsText: String {
        logs.map(\.line).joined(separator: "\n")
    }

    private static func inferLogTone(for message: String) -> LogTone {
        let lowercased = message.lowercased()

        if lowercased.contains("terminating") || lowercased.contains("confirmed 0 windows") || lowercased.contains("completed successfully") {
            return .success
        }

        if lowercased.contains("aborting") || lowercased.contains("aborted") || lowercased.contains("skipped") || lowercased.contains("cancel") || lowercased.contains("postponing") || lowercased.contains("deferring") {
            return .warning
        }

        if lowercased.contains("error") || lowercased.contains("failed") || lowercased.contains("warning - failed") || lowercased.contains("critical") {
            return .failure
        }

        return .neutral
    }

    func updateWatcherDiagnostics(_ diagnostics: [WatcherDiagnosticRow]) {
        DispatchQueue.main.async {
            self.watcherDiagnostics = diagnostics
            self.watcherDiagnosticsUpdatedAt = diagnostics.isEmpty ? nil : Date()
        }
    }

    func clearWatcherDiagnostics() {
        DispatchQueue.main.async {
            self.watcherDiagnostics.removeAll()
            self.watcherDiagnosticsUpdatedAt = nil
        }
    }

    // MARK: - Keys
    private enum Key: String {
        case launchHidden       = "launchHidden"
        case menubarIconEnabled = "menubarIconEnabled"
        case excludeBehaviour   = "excludeBehaviour"
        case excludedApps       = "excludedApps"
        case launchAtLogin      = "launchAtLogin"
        case appLanguage        = "appLanguage"
        case iCloudSyncEnabled  = "iCloudSyncEnabled"
        case quitDelaySeconds   = "quitDelaySeconds"
        case isAnalyticsEnabled = "isAnalyticsEnabled"
    }

    init() {
        setupICloudSync()
    }

    // MARK: - Localization

    func localizedString(_ key: String) -> String {
        let language = appLanguage
        if language == "system" {
            return NSLocalizedString(key, comment: "")
        }
        
        let code = language == "zh" ? "zh-Hans" : language
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return NSLocalizedString(key, tableName: nil, bundle: bundle, value: "", comment: "")
        }
        
        return NSLocalizedString(key, comment: "")
    }

    // MARK: - iCloud Sync Logic

    private func setupICloudSync() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(iCloudStoreDidChange(_:)),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        NSUbiquitousKeyValueStore.default.synchronize()
        
        if iCloudSyncEnabled {
            loadFromICloud()
        }
    }

    @objc private func iCloudStoreDidChange(_ notification: Notification) {
        guard iCloudSyncEnabled else { return }

        // On the initial download, local writes made before it completed were discarded by the system,
        // so merge the app list instead of replacing it and push the result back.
        let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
        let isInitialSync = reason == NSUbiquitousKeyValueStoreInitialSyncChange

        DispatchQueue.main.async {
            self.loadFromICloud(mergingExcludedApps: isInitialSync)
            if isInitialSync {
                self.saveToICloud()
            }
            self.log("iCloud data changed externally, settings updated")
        }
    }

    /// Pushes a single changed setting, so a device never overwrites other keys with stale local values.
    private func pushToICloud(_ key: Key, _ value: Any) {
        guard iCloudSyncEnabled else { return }
        let store = NSUbiquitousKeyValueStore.default
        store.set(value, forKey: key.rawValue)
        store.synchronize()
    }

    func saveToICloud() {
        guard iCloudSyncEnabled else { return }
        let store = NSUbiquitousKeyValueStore.default
        
        store.set(launchHidden, forKey: Key.launchHidden.rawValue)
        store.set(menubarIconEnabled, forKey: Key.menubarIconEnabled.rawValue)
        store.set(excludeBehaviour, forKey: Key.excludeBehaviour.rawValue)
        store.set(excludedApps, forKey: Key.excludedApps.rawValue)
        store.set(appLanguage, forKey: Key.appLanguage.rawValue)
        store.set(quitDelaySeconds, forKey: Key.quitDelaySeconds.rawValue)
        store.set(isAnalyticsEnabled, forKey: Key.isAnalyticsEnabled.rawValue)
        
        store.synchronize()
        log("Settings saved to iCloud")
    }

    func loadFromICloud(mergingExcludedApps: Bool = false) {
        guard iCloudSyncEnabled else { return }
        let store = NSUbiquitousKeyValueStore.default
        
        var changed = false
        
        if let v = store.object(forKey: Key.launchHidden.rawValue) as? Bool {
            if v != launchHidden {
                defaults.set(v, forKey: Key.launchHidden.rawValue)
                changed = true
            }
        }
        if let v = store.object(forKey: Key.menubarIconEnabled.rawValue) as? Bool {
            if v != menubarIconEnabled {
                defaults.set(v, forKey: Key.menubarIconEnabled.rawValue)
                changed = true
            }
        }
        if let v = store.string(forKey: Key.excludeBehaviour.rawValue) {
            if v != excludeBehaviour {
                defaults.set(v, forKey: Key.excludeBehaviour.rawValue)
                changed = true
            }
        }
        if let cloudApps = store.array(forKey: Key.excludedApps.rawValue) as? [String] {
            let localApps = excludedApps
            let v = mergingExcludedApps
                ? localApps + cloudApps.filter { !localApps.contains($0) }
                : cloudApps
            if v != localApps {
                defaults.set(v, forKey: Key.excludedApps.rawValue)
                changed = true
            }
        }
        if let v = store.string(forKey: Key.appLanguage.rawValue) {
            if v != appLanguage {
                defaults.set(v, forKey: Key.appLanguage.rawValue)
                changed = true
            }
        }
        if let v = store.object(forKey: Key.quitDelaySeconds.rawValue) as? Int {
            let clamped = Self.clampQuitDelay(v)
            if clamped != quitDelaySeconds {
                defaults.set(clamped, forKey: Key.quitDelaySeconds.rawValue)
                changed = true
            }
        }
        if let v = store.object(forKey: Key.isAnalyticsEnabled.rawValue) as? Bool {
            if v != isAnalyticsEnabled {
                defaults.set(v, forKey: Key.isAnalyticsEnabled.rawValue)
                changed = true
            }
        }
        
        if changed {
            objectWillChange.send()
            NotificationCenter.default.post(name: Settings.didUpdateNotification, object: nil)
        }
    }

    // MARK: - Import/Export

    func exportToJSON() -> Data? {
        let data: [String: Any] = [
            Key.launchHidden.rawValue: launchHidden,
            Key.menubarIconEnabled.rawValue: menubarIconEnabled,
            Key.excludeBehaviour.rawValue: excludeBehaviour,
            Key.excludedApps.rawValue: excludedApps,
            Key.appLanguage.rawValue: appLanguage,
            Key.quitDelaySeconds.rawValue: quitDelaySeconds,
            Key.isAnalyticsEnabled.rawValue: isAnalyticsEnabled
        ]
        return try? JSONSerialization.data(withJSONObject: data, options: .prettyPrinted)
    }

    func importFromJSON(data: Data) -> Bool {
        do {
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                objectWillChange.send()
                
                if let v = json[Key.launchHidden.rawValue] as? Bool { 
                    defaults.set(v, forKey: Key.launchHidden.rawValue) 
                }
                if let v = json[Key.menubarIconEnabled.rawValue] as? Bool { 
                    defaults.set(v, forKey: Key.menubarIconEnabled.rawValue) 
                }
                if let v = json[Key.excludeBehaviour.rawValue] as? String { 
                    defaults.set(v, forKey: Key.excludeBehaviour.rawValue) 
                }
                if let v = json[Key.excludedApps.rawValue] as? [String] { 
                    defaults.set(v, forKey: Key.excludedApps.rawValue) 
                }
                if let v = json[Key.appLanguage.rawValue] as? String { 
                    defaults.set(v, forKey: Key.appLanguage.rawValue) 
                }
                if let v = json[Key.quitDelaySeconds.rawValue] as? Int {
                    defaults.set(Self.clampQuitDelay(v), forKey: Key.quitDelaySeconds.rawValue)
                }
                if let v = json[Key.isAnalyticsEnabled.rawValue] as? Bool {
                    defaults.set(v, forKey: Key.isAnalyticsEnabled.rawValue)
                }
                
                saveToICloud()
                NotificationCenter.default.post(name: Settings.didUpdateNotification, object: nil)
                return true
            }
        } catch {
            log("Error importing settings: \(error)")
        }
        return false
    }

    // MARK: - Properties

    var launchHidden: Bool {
        get { defaults.object(forKey: Key.launchHidden.rawValue) as? Bool ?? false }
        set { 
            objectWillChange.send()
            let previous = launchHidden
            defaults.set(newValue, forKey: Key.launchHidden.rawValue)
            pushToICloud(.launchHidden, newValue)
            if previous != newValue { QuittyAnalytics.track(newValue ? .launch_hidden_enabled : .launch_hidden_disabled) }
        }
    }

    var menubarIconEnabled: Bool {
        get { defaults.object(forKey: Key.menubarIconEnabled.rawValue) as? Bool ?? true }
        set { 
            objectWillChange.send()
            let previous = menubarIconEnabled
            defaults.set(newValue, forKey: Key.menubarIconEnabled.rawValue)
            pushToICloud(.menubarIconEnabled, newValue)
            if previous != newValue { QuittyAnalytics.track(newValue ? .menu_bar_enabled : .menu_bar_disabled) }
        }
    }

    var excludeBehaviour: String {
        get { defaults.string(forKey: Key.excludeBehaviour.rawValue) ?? "includeApps" }
        set { 
            objectWillChange.send()
            let previous = excludeBehaviour
            defaults.set(newValue, forKey: Key.excludeBehaviour.rawValue)
            pushToICloud(.excludeBehaviour, newValue)
            if previous != newValue { QuittyAnalytics.trackFilterMode(newValue) }
        }
    }

    var excludedApps: [String] {
        get { defaults.stringArray(forKey: Key.excludedApps.rawValue) ?? [] }
        set { 
            objectWillChange.send()
            let previous = Set(excludedApps)
            defaults.set(newValue, forKey: Key.excludedApps.rawValue)
            pushToICloud(.excludedApps, newValue)
            let updated = Set(newValue)
            if !updated.subtracting(previous).isEmpty { QuittyAnalytics.track(.app_list_added) }
            if !previous.subtracting(updated).isEmpty { QuittyAnalytics.track(.app_list_removed) }
        }
    }

    var appLanguage: String {
        get { defaults.string(forKey: Key.appLanguage.rawValue) ?? "system" }
        set { 
            objectWillChange.send()
            let previous = appLanguage
            defaults.set(newValue, forKey: Key.appLanguage.rawValue)
            pushToICloud(.appLanguage, newValue)
            if previous != newValue { QuittyAnalytics.track(.language_changed) }
        }
    }

    var iCloudSyncEnabled: Bool {
        get { defaults.bool(forKey: Key.iCloudSyncEnabled.rawValue) }
        set {
            objectWillChange.send()
            let previous = iCloudSyncEnabled
            defaults.set(newValue, forKey: Key.iCloudSyncEnabled.rawValue)
            if previous != newValue { QuittyAnalytics.track(newValue ? .icloud_sync_enabled : .icloud_sync_disabled) }
            if newValue {
                // Pull what other devices already synced before pushing, otherwise a newly joined
                // device would overwrite the cloud (and every other device) with its own empty list.
                NSUbiquitousKeyValueStore.default.synchronize()
                loadFromICloud(mergingExcludedApps: true)
                saveToICloud()
            }
        }
    }

    var quitDelaySeconds: Int {
        get { Self.clampQuitDelay(defaults.object(forKey: Key.quitDelaySeconds.rawValue) as? Int ?? 10) }
        set {
            objectWillChange.send()
            let previous = quitDelaySeconds
            let clamped = Self.clampQuitDelay(newValue)
            defaults.set(clamped, forKey: Key.quitDelaySeconds.rawValue)
            pushToICloud(.quitDelaySeconds, clamped)
            if previous != clamped { QuittyAnalytics.trackQuitDelay(clamped) }
        }
    }

    var isAnalyticsEnabled: Bool {
        get { defaults.object(forKey: Key.isAnalyticsEnabled.rawValue) as? Bool ?? true }
        set {
            objectWillChange.send()
            defaults.set(newValue, forKey: Key.isAnalyticsEnabled.rawValue)
            pushToICloud(.isAnalyticsEnabled, newValue)
        }
    }


    var launchAtLogin: Bool {
        get { defaults.object(forKey: Key.launchAtLogin.rawValue) as? Bool ?? false }
        set {
            objectWillChange.send()
            let previous = launchAtLogin
            defaults.set(newValue, forKey: Key.launchAtLogin.rawValue)
            updateLaunchAtLogin(enabled: newValue, changed: previous != newValue)
        }
    }

    var accessibilityGuidance: String {
        if #available(macOS 27.3, *) {
            return localizedString("permission_app_control_steps")
        }
        return localizedString("alert_perm_msg")
    }

    var appControlScope: AppControlPermission.Scope { AppControlPermission.scope }

    var isAccessibilityAuthorized: Bool { appControlScope != .none }

    private static func clampQuitDelay(_ value: Int) -> Int {
        min(60, max(0, value))
    }

    // MARK: - Launch At Login

    private func updateLaunchAtLogin(enabled: Bool, changed: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                if changed { QuittyAnalytics.track(enabled ? .launch_at_login_enabled : .launch_at_login_disabled) }
            } catch {
                QuittyAnalytics.track(.launch_at_login_failed)
                print("LaunchAtLogin error: \(error)")
            }
        }
    }

    // MARK: - App Filter Logic

    /// Returns true if an app must never be terminated by Quitty.
    func shouldProtectApp(bundlePath: String?, bundleID: String?, activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        guard let bundlePath else { return true }
        return isProtectedApp(bundlePath: bundlePath, bundleID: bundleID, activationPolicy: activationPolicy)
    }

    /// Returns true if the app at the given bundle path should be auto-quit
    func shouldQuitApp(bundlePath: String, bundleID: String?, activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        if shouldProtectApp(bundlePath: bundlePath, bundleID: bundleID, activationPolicy: activationPolicy) { return false }

        let isInList = excludedApps.contains(bundlePath) || excludedApps.contains(bundleID ?? "")

        if excludeBehaviour == "excludeApps" {
            // Quit everything EXCEPT apps in the list
            return !isInList
        } else {
            // Quit ONLY apps in the list
            return isInList
        }
    }

    /// Returns true if we should even bother watching this app's windows
    func isPotentiallyRelevant(bundlePath: String?, bundleID: String?, activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        guard let path = bundlePath else { return false }
        if shouldProtectApp(bundlePath: path, bundleID: bundleID, activationPolicy: activationPolicy) { return false }

        let isInList = excludedApps.contains(path) || excludedApps.contains(bundleID ?? "")

        if excludeBehaviour == "excludeApps" {
            // In "Exclude from Quitting" mode, we watch everyone NOT in the list
            return !isInList
        } else {
            // In "Only Quit These" mode, we ONLY watch apps in the list
            return isInList
        }
    }

    private func isProtectedApp(bundlePath: String, bundleID: String?, activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        if !isStandaloneApplicationBundle(bundlePath) { return true }
        if let bundleID, Self.protectedSystemBundleIDs.contains(bundleID) { return true }
        if isProtectedSystemApp(bundlePath: bundlePath, activationPolicy: activationPolicy) { return true }

        // Never quit ourselves
        let myBundleID = Bundle.main.bundleIdentifier ?? ""
        if let bid = bundleID, bid == myBundleID { return true }
        
        return false
    }

    private static let protectedSystemBundleIDs: Set<String> = [
        "com.apple.loginwindow",
        "com.apple.SecurityAgent"
    ]

    private func isStandaloneApplicationBundle(_ bundlePath: String) -> Bool {
        let appSuffix = ".app"
        let lowercasedPath = bundlePath.lowercased()
        return lowercasedPath.hasSuffix(appSuffix) &&
               !lowercasedPath.contains(appSuffix + "/")
    }

    private func isProtectedSystemApp(bundlePath: String, activationPolicy: NSApplication.ActivationPolicy) -> Bool {
        let coreServicesPath = "/System/Library/CoreServices/"
        let coreServicesUserAppsPath = coreServicesPath + "Applications/"

        // CoreServices contains desktop, login, and system-service apps. Its
        // Applications subdirectory is deliberately excluded because it holds
        // user-facing utilities such as Keychain Access and Archive Utility.
        if bundlePath.hasPrefix(coreServicesPath) && !bundlePath.hasPrefix(coreServicesUserAppsPath) {
            return true
        }

        let protectedSystemPathPrefixes = [
            "/System/Library/Frameworks/",
            "/System/Library/Input Methods/",
            "/System/Library/PrivateFrameworks/",
            "/Library/Apple/System/"
        ]
        if protectedSystemPathPrefixes.contains(where: { bundlePath.hasPrefix($0) }) {
            return true
        }

        // Siri AI is a system service shipped alongside regular user-facing apps.
        if bundlePath == "/System/Applications/Siri AI.app" { return true }

        guard bundlePath.hasPrefix("/System/") else { return false }

        // System agents and XPC services have no normal app lifecycle for Quitty
        // to manage. Keep regular user-facing system apps eligible.
        return activationPolicy == .accessory || activationPolicy == .prohibited
    }
}
