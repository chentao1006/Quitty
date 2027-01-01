#!/usr/bin/env python3
"""Offline regression tests for Quitty's production permission and AX-count helpers.
No real AX API, permission prompt, app termination, or user data is used."""
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
settings = (ROOT / 'Quitty/Settings.swift').read_text()
watcher = (ROOT / 'Quitty/WindowWatcher.swift').read_text()
app_delegate = (ROOT / 'Quitty/AppDelegate.swift').read_text()
onboarding = app_delegate.split('private func requestAccessibility(in window:', 1)[1].split('private func presentAccessibilityGuide', 1)[0]
assert 'guard !AXIsProcessTrusted() else { return }' in onboarding
assert '#available(macOS 27.3, *)' not in onboarding, 'Do not skip onboarding on modern macOS'
assert 'if !requestedAccessibility' in onboarding and 'AXIsProcessTrustedWithOptions([key: true]' in onboarding
assert 'presentAccessibilityGuide(in: window)' in onboarding
assert 'com.apple.preference.security?Privacy_Accessibility' in app_delegate
permission = 'enum AppControlPermission {' + settings.split('enum AppControlPermission {', 1)[1].split('\nclass Settings: ObservableObject', 1)[0]
count = 'enum AXWindowCountSafety {' + watcher.split('enum AXWindowCountSafety {', 1)[1].split('\nprivate class ObserverContext', 1)[0]
# Dependency stand-ins implement the public SDK's contract and assert that every
# per-target request is silent. Production helpers are compiled unmodified.
stubs = '''import Foundation
import CoreFoundation
struct NSRunningApplication { let bundleIdentifier: String? }
enum AXError { case success, apiDisabled, noValue, cannotComplete, failure, invalidUIElement }
let kAXTrustedCheckOptionTargetBundleIdentifier = "target" as CFString
let kAXTrustedCheckTargetAllApplications = "all" as CFString
let kAXTrustedCheckOptionPrompt = Unmanaged.passUnretained("prompt" as CFString)
var grants = Set<String>()
var checks: [[String: Any]] = []
func AXIsProcessTrusted() -> Bool { !grants.isEmpty }
func AXIsProcessTrustedWithOptions(_ options: CFDictionary) -> Bool {
    let dict = options as NSDictionary
    precondition(dict["prompt"] as? Bool == false, "Background permission check must never prompt")
    let target = dict["target"] as! String
    checks.append(["target": target])
    return grants.contains("all") || grants.contains(target)
}
'''
tests = '''
@main struct PermissionTests {
    static func main() {
        if #available(macOS 27.3, *) {
            let allowed = NSRunningApplication(bundleIdentifier: "org.example.allowed")
            let other = NSRunningApplication(bundleIdentifier: "org.example.other")
            let unknown = NSRunningApplication(bundleIdentifier: nil)
            grants = []
            precondition(AppControlPermission.scope == .none)
            precondition(!AppControlPermission.canControl(allowed))
            grants = ["org.example.allowed"]
            precondition(AppControlPermission.scope == .selectedApps)
            precondition(AppControlPermission.canControl(allowed))
            precondition(!AppControlPermission.canControl(other))
            precondition(!AppControlPermission.canControl(unknown))
            grants = ["all"]
            precondition(AppControlPermission.scope == .allApps)
            precondition(AppControlPermission.canControl(allowed))
            precondition(AppControlPermission.canControl(other))
            precondition(AppControlPermission.canControl(unknown))
            grants = [] // revoked: must not use prior auth
            precondition(AppControlPermission.scope == .none)
            precondition(!AppControlPermission.canControl(allowed))
            precondition(!checks.isEmpty)
            print("PASS: no grant, limited grant, global/future app grant, revocation and silent preflight")
        } else {
            grants = []
            precondition(AppControlPermission.scope == .none)
            grants = ["all"]
            precondition(AppControlPermission.scope == .allApps)
            precondition(AppControlPermission.canControl(NSRunningApplication(bundleIdentifier: nil)))
            print("PASS: legacy Accessibility grant")
        }
        let alwaysCount: (Int) -> Bool = { _ in true }
        for error in [AXError.apiDisabled, .noValue, .cannotComplete, .failure, .invalidUIElement] {
            // Even an empty or stale returned array must not authorize a quit on failure.
            precondition(AXWindowCountSafety.confirmedCount(result: error, windows: [Int](), isCounted: alwaysCount) == nil)
            precondition(AXWindowCountSafety.confirmedCount(result: error, windows: [1], isCounted: alwaysCount) == nil)
        }
        precondition(AXWindowCountSafety.confirmedCount(result: .success, windows: nil, isCounted: alwaysCount) == nil)
        precondition(AXWindowCountSafety.confirmedCount(result: .success, windows: [], isCounted: alwaysCount) == 0)
        precondition(AXWindowCountSafety.confirmedCount(result: .success, windows: [1, 2], isCounted: alwaysCount) == 2)
        print("PASS: denied, missing, malformed/failed window results cannot be treated as zero; explicit success is required")
    }
}
'''
# Ensure all three AX read paths actually use the tested guard, and both the
# scheduling path and the termination path recheck authorization.
assert watcher.count('AXWindowCountSafety.confirmedCount(') == 3
assert 'guard let windowCount = AXWindowCountSafety.confirmedCount' in watcher
assert 'guard let count = AXWindowCountSafety.confirmedCount' in watcher
assert 'guard AppControlPermission.canControl(app)' in watcher
assert 'private func cancelUncertainQuit' in watcher
assert 'self.finalZeroConfirmations.removeValue(forKey: pid)' in watcher
with tempfile.TemporaryDirectory(prefix='quitty-permission-regression-') as directory:
    swift = Path(directory) / 'PermissionTests.swift'
    binary = Path(directory) / 'PermissionTests'
    swift.write_text(stubs + permission + count + tests)
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
