import SwiftUI
import Cocoa
import UniformTypeIdentifiers

class SettingsViewController: NSHostingController<SettingsView> {
    init() {
        let settings = Settings.shared
        super.init(rootView: SettingsView(settings: settings))
    }
    
    @objc required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
    }
}

private struct LogTextView: NSViewRepresentable {
    let entries: [LogEntry]

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 6)
        textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        textView.textColor = .secondaryLabelColor
        textView.isHorizontallyResizable = true
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let newPlainText = entries.map(\.line).joined(separator: "\n")
        guard context.coordinator.plainText != newPlainText else { return }

        let textView = context.coordinator.textView
        textView?.textStorage?.setAttributedString(Self.attributedLogs(for: entries))
        context.coordinator.plainText = newPlainText

        DispatchQueue.main.async {
            textView?.scrollToEndOfDocument(nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        weak var textView: NSTextView?
        var plainText = ""
    }

    private static func attributedLogs(for entries: [LogEntry]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)

        for (index, entry) in entries.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\n"))
            }

            result.append(NSAttributedString(
                string: entry.line,
                attributes: [
                    .font: font,
                    .foregroundColor: color(for: entry.tone)
                ]
            ))
        }

        return result
    }

    private static func color(for tone: LogTone) -> NSColor {
        switch tone {
        case .success:
            return .systemGreen
        case .warning:
            return .systemOrange
        case .failure:
            return .systemRed
        case .neutral:
            return .secondaryLabelColor
        }
    }
}

// Monterey can crash resolving nested opaque Body metadata while TabView
// enumerates its children. Keep the root and each tab's Body concrete.
struct SettingsView: View {
    @ObservedObject var settings: Settings
    @State private var selectedTab: Int = 0
    
    var body: AnyView {
        AnyView(content)
    }

    private var content: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsView(settings: settings)
                .tabItem {
                    Label(settings.localizedString("tab_general"), systemImage: "gearshape")
                }
                .tag(0)

            AppListSettingsView(settings: settings)
                .tabItem {
                    Label(settings.localizedString("tab_apps"), systemImage: "list.bullet")
                }
                .tag(1)
            
            HistorySettingsView(settings: settings)
                .tabItem {
                    Label(settings.localizedString("tab_history"), systemImage: "clock.arrow.circlepath")
                }
                .tag(2)
            
            DataSettingsView(settings: settings)
                .tabItem {
                    Label(settings.localizedString("tab_data"), systemImage: "externaldrive")
                }
                .tag(3)
            
            AboutSettingsView(settings: settings)
                .tabItem {
                    Label(settings.localizedString("tab_about"), systemImage: "info.circle")
                }
                .tag(4)
        }
        .onChange(of: selectedTab) { tab in
            switch tab {
            case 0: QuittyAnalytics.track(.settings_general_opened)
            case 1: QuittyAnalytics.track(.settings_apps_opened)
            case 2: QuittyAnalytics.track(.settings_history_opened)
            case 3: QuittyAnalytics.track(.settings_data_opened)
            case 4: QuittyAnalytics.track(.settings_about_opened)
            default: break
            }
        }
        // Force redraw on language change AND force a wide layout to prevent collapse
        .id(settings.appLanguage)
        .frame(minWidth: 650, maxWidth: .infinity, minHeight: 500, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: selectedTab)
    }
}

private func settingsSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
    HStack {
        Text(title)
        Spacer()
        Toggle(title, isOn: isOn)
            .toggleStyle(.switch)
            .labelsHidden()
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var settings: Settings
    
    var body: AnyView {
        if #available(macOS 13.0, *) {
            return AnyView(Form { settingsSections }.formStyle(.grouped))
        }
        // Monterey's default Form reserves a separate label column.
        return AnyView(List { settingsSections }.listStyle(.inset))
    }

    @ViewBuilder
    private var settingsSections: some View {
        Section {
            settingsSwitch(settings.localizedString("launch_at_login"), isOn: $settings.launchAtLogin)
            settingsSwitch(settings.localizedString("launch_hidden"), isOn: $settings.launchHidden)
            settingsSwitch(settings.localizedString("show_menubar_icon"), isOn: $settings.menubarIconEnabled)

            HStack {
                Text(settings.localizedString("language"))
                Spacer()
                Picker(settings.localizedString("language"), selection: $settings.appLanguage) {
                    Text(settings.localizedString("lang_system")).tag("system")
                    Text(settings.localizedString("lang_en")).tag("en")
                    Text(settings.localizedString("lang_zh")).tag("zh")
                    Text("繁體中文").tag("zh-Hant")
                    Text("日本語").tag("ja")
                    Text("한국어").tag("ko")
                    Text("Deutsch").tag("de")
                    Text("Français").tag("fr")
                    Text("Español").tag("es")
                    Text("Português (Brasil)").tag("pt-BR")
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }
        } header: {
            Text(settings.localizedString("section_general"))
        }

        Section {
            HStack {
                Text(settings.localizedString("quit_delay"))
                Slider(
                    value: Binding(
                        get: { Double(settings.quitDelaySeconds) },
                        set: { settings.quitDelaySeconds = Int($0.rounded()) }
                    ),
                    in: 0...60,
                    step: 1
                )
                Text(String(format: settings.localizedString("seconds_format"), settings.quitDelaySeconds))
                    .foregroundColor(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        } header: {
            Text(settings.localizedString("section_behavior"))
        }

        Section {
            if #available(macOS 27.3, *) {
                HStack {
                    Text(settings.localizedString("app_control_access"))
                    Spacer()
                    switch settings.appControlScope {
                    case .allApps:
                        Label(settings.localizedString("access_all_apps"), systemImage: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    case .selectedApps:
                        Label(settings.localizedString("access_selected_apps"), systemImage: "checkmark.circle")
                            .foregroundColor(.secondary)
                    case .none:
                        Label(settings.localizedString("status_unauthorized"), systemImage: "exclamationmark.circle")
                            .foregroundColor(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Button(settings.localizedString("btn_open_settings")) {
                        AppDelegate.openAccessibilitySettings()
                    }
                    Text(settings.accessibilityGuidance)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            } else {
                HStack {
                    Text(settings.localizedString("accessibility_access"))
                    Spacer()
                    HStack(spacing: 4) {
                        Circle()
                            .fill(settings.isAccessibilityAuthorized ? Color.green : Color.red)
                            .frame(width: 8, height: 8)
                        Text(settings.localizedString(settings.isAccessibilityAuthorized ? "status_authorized" : "status_unauthorized"))
                            .foregroundColor(.secondary)
                    }
                }
            }

            if #available(macOS 27.3, *) {
                // Modern guidance is always shown above, even for full access.
            } else if !settings.isAccessibilityAuthorized {
                VStack(alignment: .leading, spacing: 8) {
                    Button(settings.localizedString("btn_open_settings")) {
                        AppDelegate.openAccessibilitySettings()
                    }

                    Text(settings.accessibilityGuidance)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text(settings.localizedString("section_permissions"))
        }

        SyncBackupSectionView(settings: settings)
    }
}

struct AboutSettingsView: View {
    @ObservedObject var settings: Settings
    
    var body: AnyView {
        AnyView(content)
    }

    private var content: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 80, height: 80)
            
            VStack(spacing: 8) {
                Text(settings.localizedString("app_name"))
                    .font(.title).bold()
                
                Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Text(settings.localizedString("subtitle"))
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            
            Spacer()
            
            VStack(spacing: 12) {
                Button(settings.localizedString("menu_check_updates")) {
                    if let delegate = NSApplication.shared.delegate as? AppDelegate {
                        delegate.manualCheckForUpdates(nil)
                    }
                }
                .buttonStyle(.bordered)
                
                Link(destination: URL(string: "https://github.com/chentao1006/Quitty/issues")!) {
                    Text(settings.localizedString("feedback_suggestions"))
                        .font(.body)
                        .foregroundColor(.accentColor)
                }
                
                Toggle(settings.localizedString("enable_analytics"), isOn: $settings.isAnalyticsEnabled)
                    .toggleStyle(.switch)
                    .font(.body)
            }
            
            Text("© 2026 chentao1006")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}



struct AppListSettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var feedback: FeedbackEngine = .shared
    @State private var selection: String?
    @State private var searchText: String = ""
    @State private var isRemoveConfirmationPresented = false
    
    var body: AnyView {
        if #available(macOS 13.0, *) {
            return AnyView(appListContent.confirmationDialog(
                settings.localizedString("alert_remove_app_title"),
                isPresented: $isRemoveConfirmationPresented,
                titleVisibility: .visible
            ) {
                Button(settings.localizedString("menu_remove_from_list"), role: .destructive) {
                    removeSelectedApp()
                }
                Button(settings.localizedString("btn_cancel"), role: .cancel) {}
            } message: {
                Text(settings.localizedString("alert_remove_app_msg"))
            })
        }
        return AnyView(appListContent)
    }

    private var appListContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(settings.localizedString("section_apps"))
                .font(.headline)
            
            Picker(settings.localizedString("mode"), selection: $settings.excludeBehaviour) {
                Text(settings.localizedString("mode_include")).tag("includeApps")
                Text(settings.localizedString("mode_exclude")).tag("excludeApps")
            }
            .pickerStyle(.radioGroup)
            
            Text(settings.excludeBehaviour == "excludeApps" ? settings.localizedString("desc_exclude") : settings.localizedString("desc_include"))
                .font(.subheadline)
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField(settings.localizedString("search_apps_placeholder"), text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .overlay(
                        HStack {
                            Spacer()
                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                }) {
                                    Image(systemName: "multiply.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 6)
                            }
                        }
                    )
            }
            
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List(selection: $selection) {
                        ForEach(filteredAppIdentifiers, id: \.self) { identifier in
                            HStack {
                                AppListRow(identifier: identifier)
                                Spacer()
                                let info = resolveAppInfo(for: identifier)
                                if let ft = feedback.lastFeedbackType(for: info.bundleID ?? identifier) {
                                    HStack(spacing: 4) {
                                        Image(systemName: ft == .falseQuit ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                            .foregroundColor(ft == .falseQuit ? .orange : .green)
                                            .font(.caption2)
                                        Text(settings.localizedString(ft == .falseQuit ? "feedback_false_quit" : "feedback_cant_quit"))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                        
                                        Button {
                                            let bID = info.bundleID ?? identifier
                                            feedback.undoFeedback(for: bID)
                                        } label: {
                                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                                .font(.caption2)
                                                .foregroundColor(.secondary.opacity(0.8))
                                        }
                                        .buttonStyle(.plain)
                                        .help(settings.localizedString("btn_undo_feedback"))
                                    }
                                    .padding(.horizontal, 4)
                                }

                                Menu {
                                    Button(settings.localizedString("btn_false_quit")) {
                                        let info = resolveAppInfo(for: identifier)
                                        FeedbackEngine.shared.reportFalseQuit(
                                            bundleID: info.bundleID ?? identifier,
                                            appName: info.name,
                                            bundlePath: identifier.hasPrefix("/") ? identifier : nil
                                        )
                                    }
                                    Button(settings.localizedString("btn_cant_quit")) {
                                        let info = resolveAppInfo(for: identifier)
                                        let bundleID = info.bundleID ?? identifier
                                        // Try to find the actual running PID
                                        let pid = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == bundleID }?.processIdentifier
                                        FeedbackEngine.shared.reportCantQuit(
                                            bundleID: bundleID,
                                            appName: info.name,
                                            pid: pid
                                        )
                                    }
                                } label: {
                                    Text(settings.localizedString("btn_feedback"))
                                        .font(.caption)
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                            .id(identifier)
                            .tag(identifier)
                        }
                    }
                    .listStyle(.inset)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                    )
                    
                    // Toolbar with + / -
                    HStack(spacing: 0) {
                        Group {
                            plusButton(proxy: proxy)
                            
                            Divider()
                                .frame(height: 14)
                            
                            Button {
                                if #available(macOS 13.0, *) {
                                    isRemoveConfirmationPresented = true
                                } else {
                                    confirmRemoveSelectedApp()
                                }
                            } label: {
                                Image(systemName: "minus")
                                    .frame(width: 32, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(selection == nil)
                        }
                        Spacer()
                    }
                    .frame(height: 28)
                    .background(Color(NSColor.controlBackgroundColor))
                    .overlay(
                        Rectangle()
                            .frame(height: 1)
                            .foregroundColor(Color(NSColor.separatorColor)),
                        alignment: .top
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                    )
                }
            }
        }
        .padding()
        .onChange(of: searchText) { _ in
            if let selection, !filteredAppIdentifiers.contains(selection) {
                self.selection = nil
            }
        }
    }

    private var filteredAppIdentifiers: [String] {
        let sortedApps = settings.excludedApps.sorted {
            resolveAppInfo(for: $0).name.localizedStandardCompare(resolveAppInfo(for: $1).name) == .orderedAscending
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sortedApps }

        return sortedApps.filter { identifier in
            matchesSearch(query: query, identifier: identifier)
        }
    }

    private func confirmRemoveSelectedApp() {
        guard selection != nil else { return }

        let alert = NSAlert()
        alert.messageText = settings.localizedString("alert_remove_app_title")
        alert.informativeText = settings.localizedString("alert_remove_app_msg")
        alert.alertStyle = .warning
        alert.addButton(withTitle: settings.localizedString("menu_remove_from_list"))
        alert.addButton(withTitle: settings.localizedString("btn_cancel"))

        if alert.runModal() == .alertFirstButtonReturn {
            removeSelectedApp()
        }
    }

    private func removeSelectedApp() {
        guard let selection,
              let index = settings.excludedApps.firstIndex(of: selection) else { return }
        settings.excludedApps.remove(at: index)
        self.selection = nil
    }

    private func matchesSearch(query: String, identifier: String) -> Bool {
        let info = resolveAppInfo(for: identifier)
        let query = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let appName = info.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let bundleID = (info.bundleID ?? identifier).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        return appName.contains(query) || bundleID.contains(query)
    }
    
    @ViewBuilder
    private func plusButton(proxy: ScrollViewProxy) -> some View {
        let menu = Menu {
            let apps = runningApps
            if !apps.isEmpty {
                // Keep the menu on ViewBuilder. The SDK 27 content builder can
                // embed macOS 26-only TupleContent in Monterey's view metadata.
                Text(settings.localizedString("running_apps"))
                runningAppsList(apps: apps, proxy: proxy)
                Divider()
            }

            Button(settings.localizedString("btn_browse")) {
                addApp(proxy: proxy)
            }
        } label: {
            Image(systemName: "plus")
                .frame(width: 32, height: 24)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .frame(width: 32, height: 24)
        
        menu.menuIndicator(.hidden)
    }
    
    @ViewBuilder
    private func runningAppsList(apps: [NSRunningApplication], proxy: ScrollViewProxy) -> some View {
        ForEach(apps, id: \.self) { app in
            Button {
                if let path = app.bundleURL?.path {
                    if !settings.excludedApps.contains(path) {
                        settings.excludedApps.append(path)
                        selectAndScroll(to: path, proxy: proxy)
                    }
                }
            } label: {
                let icon = app.icon ?? NSWorkspace.shared.icon(forFileType: "app")
                Label {
                    Text(app.localizedName ?? "Unknown")
                } icon: {
                    Image(nsImage: icon)
                }
            }
        }
    }
    
    private func selectAndScroll(to id: String, proxy: ScrollViewProxy) {
        selection = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }
    
    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            guard app.activationPolicy == .regular,
                  let bundleURL = app.bundleURL else { return false }
            
            let path = bundleURL.path
            let bundleID = app.bundleIdentifier
            
            // Filter out apps already in list
            let alreadyInList = settings.excludedApps.contains { existing in
                existing == path || (bundleID != nil && existing == bundleID)
            }
            
            // Filter out ourselves
            let isSelf = bundleID == Bundle.main.bundleIdentifier
            
            return !alreadyInList && !isSelf
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
    
    private func addApp(proxy: ScrollViewProxy) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        
        if panel.runModal() == .OK {
            var lastAdded: String?
            for url in panel.urls {
                if !settings.excludedApps.contains(url.path) {
                    settings.excludedApps.append(url.path)
                    lastAdded = url.path
                }
            }
            if let id = lastAdded {
                selectAndScroll(to: id, proxy: proxy)
            }
        }
    }
    
    private func resolveAppInfo(for id: String) -> (name: String, bundleID: String?) {
        let ws = NSWorkspace.shared
        if id.hasPrefix("/") {
            let name = FileManager.default.displayName(atPath: id)
            let bundle = Bundle(path: id)
            return (name, bundle?.bundleIdentifier)
        }
        if let url = ws.urlForApplication(withBundleIdentifier: id) {
            let name = FileManager.default.displayName(atPath: url.path)
            return (name, id)
        }
        return (id, id)
    }
}

struct AppListRow: View {
    let identifier: String
    
    var body: some View {
        HStack(spacing: 10) {
            let info = resolveInfo(for: identifier)
            Image(nsImage: info.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 20, height: 20)
            
            Text(info.name)
                .font(.body)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
    
    private func resolveInfo(for id: String) -> (icon: NSImage, name: String) {
        let ws = NSWorkspace.shared
        
        // 1. If it's a path
        if id.hasPrefix("/") {
            let icon = ws.icon(forFile: id)
            let name = FileManager.default.displayName(atPath: id)
            return (icon, name)
        }
        
        // 2. If it's a Bundle ID
        if let url = ws.urlForApplication(withBundleIdentifier: id) {
            let icon = ws.icon(forFile: url.path)
            let name = FileManager.default.displayName(atPath: url.path)
            return (icon, name)
        }
        
        // 3. Fallback
        let genericIcon = ws.icon(forFileType: "app")
        return (genericIcon, id)
    }
}

struct DataSettingsView: View {
    @ObservedObject var settings: Settings
    
    var body: AnyView {
        AnyView(content)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            logsPane
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var logsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.localizedString("section_logs"))
                .font(.headline)

            Text(settings.localizedString("diag_logs_desc"))
                .font(.caption)
                .foregroundColor(.secondary)

            LogTextView(entries: settings.logs)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(NSColor.textBackgroundColor))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                )

            HStack {
                Spacer()
                Button(settings.localizedString("btn_export_logs")) {
                    exportLogs()
                }
                .buttonStyle(.borderless)
                .font(.caption)

                Divider()
                    .frame(height: 10)

                Button(settings.localizedString("btn_clear_logs")) {
                    settings.logs.removeAll()
                    QuittyAnalytics.track(.logs_cleared)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func exportLogs() {
        let savePanel = NSSavePanel()
        if #available(macOS 11.0, *) {
            savePanel.allowedContentTypes = [UTType(filenameExtension: "log") ?? .plainText]
        } else {
            savePanel.allowedFileTypes = ["log"]
        }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let dateStr = formatter.string(from: Date())
        savePanel.nameFieldStringValue = "quitty_logs_\(dateStr).log"
        
        if savePanel.runModal() == .OK, let url = savePanel.url {
            let logContent = settings.exportedLogsText
            do {
                try logContent.write(to: url, atomically: true, encoding: .utf8)
                QuittyAnalytics.track(.logs_exported)
            } catch { QuittyAnalytics.track(.logs_export_failed) }
        }
    }
}

private struct SyncBackupSectionView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    settingsSwitch(settings.localizedString("icloud_sync"), isOn: $settings.iCloudSyncEnabled)
                    Text(settings.localizedString("icloud_sync_desc"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text(settings.localizedString("section_sync"))
            }

            Section {
                HStack {
                    Button(settings.localizedString("btn_export")) {
                        exportSettings()
                    }
                    Button(settings.localizedString("btn_import")) {
                        importSettings()
                    }
                }
                .buttonStyle(.bordered)
            } header: {
                Text(settings.localizedString("section_backup"))
            }
        }
    }

    private func exportSettings() {
        let savePanel = NSSavePanel()
        if #available(macOS 11.0, *) {
            savePanel.allowedContentTypes = [.json]
        } else {
            savePanel.allowedFileTypes = ["json"]
        }
        savePanel.nameFieldStringValue = "quitty_settings.json"

        if savePanel.runModal() == .OK, let url = savePanel.url {
            do {
                guard let data = settings.exportToJSON() else {
                    QuittyAnalytics.track(.settings_export_failed)
                    return
                }
                try data.write(to: url)
                QuittyAnalytics.track(.settings_exported)
            } catch { QuittyAnalytics.track(.settings_export_failed) }
        }
    }

    private func importSettings() {
        let openPanel = NSOpenPanel()
        if #available(macOS 11.0, *) {
            openPanel.allowedContentTypes = [.json]
        } else {
            openPanel.allowedFileTypes = ["json"]
        }
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = false

        if openPanel.runModal() == .OK, let url = openPanel.url {
            if let data = try? Data(contentsOf: url), settings.importFromJSON(data: data) {
                QuittyAnalytics.track(.settings_imported)
            } else {
                QuittyAnalytics.track(.settings_import_failed)
            }
        }
    }
}

struct HistorySettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var feedback: FeedbackEngine = .shared
    
    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()
    
    var body: AnyView {
        AnyView(content)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(settings.localizedString("section_history"))
                    .font(.headline)
                Spacer()
                if !feedback.history.isEmpty {
                    Button(settings.localizedString("btn_clear_history")) {
                        feedback.history.removeAll()
                        QuittyAnalytics.track(.history_cleared)
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }
            
            Text(settings.localizedString("history_desc"))
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            if feedback.history.isEmpty {
                VStack {
                    Spacer()
                    Text(settings.localizedString("history_empty"))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                    Spacer()
                }
            } else {
                List {
                    ForEach(feedback.history) { record in
                        HistoryRow(record: record, settings: settings, feedback: feedback, dateFormatter: dateFormatter)
                    }
                }
                .listStyle(.inset)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color(NSColor.separatorColor), lineWidth: 1)
                )
            }
        }
        .padding()
    }
}

struct HistoryRow: View {
    let record: TerminationRecord
    @ObservedObject var settings: Settings
    @ObservedObject var feedback: FeedbackEngine
    let dateFormatter: DateFormatter
    
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: feedback.appIcon(for: record))
                .resizable()
                .interpolation(.high)
                .frame(width: 24, height: 24)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(record.appName)
                    .font(.body)
                    .lineLimit(1)
                
                Text(dateFormatter.string(from: record.date))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if let ft = record.feedbackType {
                HStack(spacing: 4) {
                    Image(systemName: ft == .falseQuit ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundColor(ft == .falseQuit ? .orange : .green)
                        .font(.caption)
                    Text(settings.localizedString(ft == .falseQuit ? "feedback_false_quit" : "feedback_cant_quit"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Button {
                        feedback.undoFeedback(recordID: record.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle.fill")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help(settings.localizedString("btn_undo_feedback"))
                }
            } else {
                Button(settings.localizedString("btn_false_quit")) {
                    feedback.reportFalseQuit(recordID: record.id)
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }
}
