# Quitty

[English] | [简体中文](README_zh.md)

**Quitty** is a lightweight, modern macOS utility that automatically terminates applications when their last window is closed. It is designed to be a robust, high-performance, and macOS Tahoe-compatible alternative to older tools like SwiftQuit.

[![Download Quitty](https://img.shields.io/badge/Download-Latest%20Release-blue?style=for-the-badge&logo=apple)](https://github.com/chentao1006/quitty/releases/latest)

```bash
brew install --cask chentao1006/tap/quitty
```

## 🚀 Key Features

-   **Automatic Termination**: Quits apps instantly (or with a delay) when you close their last window.
-   **macOS Tahoe Ready**: Uses raw Accessibility API (`AXObserver`) for maximum compatibility with macOS 16.
-   **Smart Filtering**:
    *   **Include Mode**: Only quit applications in your specific list.
    *   **Exclude Mode**: Quit all applications except for those you want to keep running.
-   **Configurable Delay**: Set a custom grace period (0-5 seconds) before an app is terminated.
-   **Launch at Login**: Seamlessly starts with your Mac.
-   **Adaptive Learning Engine**: Quitty learns from your feedback. If an app stays open or quits incorrectly, you can report it to help the engine adapt to that app's specific window behavior.
-   **iCloud Sync**: Automatically sync your settings and learned app rules across all your Macs via your iCloud account.
-   **Crowdsourced Improvement**: Optionally report issues to contribute to a better universal detection engine for all users.

## 🛠 Installation

### 1. Download Latest Release (Recommended)
Download the latest version as a DMG file from the [Releases Page](https://github.com/chentao1006/Quitty/releases). 
Simply open `Quitty.dmg` and drag **Quitty** to your `Applications` folder.

### 2. Homebrew Cask
You can also install Quitty with Homebrew:

```bash
brew install --cask chentao1006/tap/quitty
```

Or tap the repository first:

```bash
brew tap chentao1006/tap
brew install --cask quitty
```

### 3. Build from Source
You can also build and install Quitty directly from source using the provided script.

1.  Clone this repository to your local machine.
2.  Open Terminal and navigate to the project directory.
3.  Run the installation script:
    ```bash
    chmod +x build_and_install.sh
    ./build_and_install.sh
    ```
4.  The script will compile the project in Release mode and install `Quitty.app` to your `/Applications` folder.

## 📦 Release

`release.sh` builds the DMG, creates the GitHub release, then updates the `quitty` cask in the shared public tap `chentao1006/homebrew-tap`.

The tap is shared by multiple projects, so `release-to-brew.sh` writes the Quitty cask and keeps the tap README generic.

```bash
./release.sh 1.2.3
```

Useful release options:

```bash
SKIP_HOMEBREW_RELEASE=1 ./release.sh 1.2.3
SKIP_BREW_PUSH=1 ./release-to-brew.sh dist/Quitty.dmg 1.2.3
RUN_BREW_AUDIT=1 ./release-to-brew.sh dist/Quitty.dmg 1.2.3
```

## 📖 Usage & Setup

### 1. App-control permission
Quitty needs permission to observe other apps' window events. On macOS 27.3 or later, add Quitty in **System Settings → Privacy & Security → System & App Protection Override**.
- Choose individual apps for limited authorization (allow them at any time if you want unattended automation). Quitty leaves other apps alone.
- To automatically manage every eligible app, including future installations, macOS requires a broader all-app grant. This also permits actions beyond Quitty's own needs. Review the system warnings and decide whether this scope is appropriate for you.
- On earlier macOS versions, enable Quitty under **Accessibility** instead. No separate full disk, photos, browser, screen recording or keyboard permission is required.
- You can adjust permissions at any time; Quitty skips inaccessible apps and never interprets an unavailable window list as zero. See [Apple's guidance](https://support.apple.com/en-us/149699).

### 2. Configuration
Open the Settings window from the menu bar icon (the "X" icon).
-   **General**: Toggle "Launch at Login" and adjust the "Quit Delay".
-   **App List**: 
    -   Choose between **Include Mode** (Quit Only These) or **Exclude Mode** (Quit All Except These).
    -   Add apps by clicking the `+` button and selecting them from your Applications folder.
-   **Data**: Enable "File Sync" to keep your app list and settings in a JSON file on your iCloud Drive or Dropbox.

## 🔍 How It Works (Technical Overview)

Unlike some tools that rely on high-level frameworks which broke in recent macOS updates, Quitty uses a direct approach:
1.  It monitors `NSWorkspace` notifications for app launches and terminations.
2.  For each target app, it attaches a raw C-based `AXObserver` to the process.
3.  It listens for the `AXWindowClosed` notification.
4.  When triggered, it performs a non-blocking check of the app's current window list.
5.  If the count is zero (excluding drawers and sheets), it checks against a **learned ghost size list** and an **adaptive sensitivity multiplier** derived from your feedback.
6.  If both checks pass, it schedules a termination via `NSRunningApplication.terminate()`.

## ⚠️ Important Notes

-   **System Apps**: Quitty is hard-coded to ignore critical system processes (Finder, Dock, Spotlight, Control Center, etc.) to ensure system stability.
-   **Safety First**: If the Accessibility API fails to return a valid window count, Quitty will abort the quit process rather than risk "killing" an app that might still have active windows.
-   **Development Tools**: It is recommended to add IDEs (like Xcode, VS Code) to the exclusion list to prevent unexpected closures during compilation or background tasks.

## 🛡 Privacy

Quitty includes lightweight anonymous usage analytics using the Aptabase SDK to help improve the app. This feature collects content-free product events, including launches, daily activity, permissions, feature and settings actions, auto-quit requests and outcomes, backup operations and feedback. It never includes application names, bundle IDs, process identifiers, file paths, window titles, log contents or raw errors. In updated official builds, these events are sent over HTTPS to the developer-operated AppStats service at `appstats.ct106.cc`; older builds continue to use Aptabase.
- **No personally identifiable information (PII)** is collected.
- You can **opt-out at any time** by unchecking "Share anonymous usage data..." in `Settings > About`.

## 📝 Notes

Due to macOS security mechanisms and the fact that each app may use its own window management and technical implementation, Quitty cannot guarantee to fully quit every application in all scenarios. We always follow a conservative principle to avoid quitting apps that are still in use, but 100% accuracy cannot be guaranteed. If you encounter apps that cannot be quit or are quit incorrectly, please submit an issue ([submit here](https://github.com/chentao1006/quitty/issues)) and I will try to investigate when possible. Thank you for your understanding and support!

## 🛡 License

This project is provided "as is" under the MIT License.
