import AppKit
import BrowserCore
import BrowserEngine
import SwiftUI

public enum BrowserSettingsSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case sideApp
    case shortcuts
    case performance
    case extensions

    public var id: Self { self }

    var title: String {
        BrowserLocalization.string("settings_section_\(rawValue)")
    }

    var shortTitle: String {
        switch self {
        case .appearance, .shortcuts, .performance:
            BrowserLocalization.string("settings_tab_\(rawValue)")
        default:
            title
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .sideApp: "sidebar.right"
        case .shortcuts: "keyboard"
        case .performance: "speedometer"
        case .extensions: "puzzlepiece.extension"
        }
    }
}

public struct BrowserSettingsView: View {
    @Bindable private var model: BrowserWindowModel
    @AppStorage(BrowserTheme.defaultsKey) private var storedTheme = BrowserTheme.Mode.glass.rawValue
    @AppStorage(BrowserTheme.solidColorDefaultsKey) private var solidColor = BrowserTheme.unsetColor
    @AppStorage(BrowserMemoryLimitSettings.defaultsKey)
    private var memoryLimitFraction = BrowserMemoryLimitSettings.defaultFraction
    @AppStorage(BrowserTabSleepSettings.modeDefaultsKey)
    private var tabSleepModeRaw = BrowserTabSleepSettings.defaultMode.rawValue
    @AppStorage(BrowserTabSleepSettings.excludedDomainsDefaultsKey)
    private var tabSleepExcludedDomains = ""
    @Bindable private var adBlock = AdBlockController.shared

    @State private var search = ""
    @FocusState private var searchFocused: Bool
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var isDefaultBrowser = false
    @State private var isDefaultBrowserUpdateInProgress = false
    @State private var defaultBrowserError: String?
    @State private var isCheckingForUpdates = false
    @State private var updateCheckStatus: BrowserManualUpdate.CheckStatus?

    private let physicalMemoryBytes = ProcessInfo.processInfo.physicalMemory

    public init(model: BrowserWindowModel) {
        self.model = model
    }

    private var selection: BrowserSettingsSection {
        model.presentedSettingsSection ?? .general
    }

    private var isSearching: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var theme: BrowserTheme {
        BrowserTheme(storedMode: storedTheme, storedColor: solidColor)
    }

    public var body: some View {
        let topics = SettingsTopic.visible(
            in: selection, query: search,
            installedNames: isSearching ? model.extensionManager.installed.map(\.name) : []
        )
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                header
                navigation
            }
            .padding(.top, 28)
            .padding(.bottom, 12)
            .frame(maxWidth: 740)
            .padding(.horizontal, 22)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if topics.isEmpty {
                        ContentUnavailableView.search(text: search)
                            .padding(.top, 56)
                    } else {
                        generalSettings(topics)
                        appearanceSettings(topics)
                        if topics.contains(.sideApp) || topics.contains(.integration) {
                            SideAppSettingsView(model: model, topics: topics)
                        }
                        if topics.contains(.shortcuts) {
                            BrowserShortcutsSettingsView(query: search, recorder: model.shortcutRecorder)
                        }
                        performanceSettings(topics)
                        if topics.contains(.install) || topics.contains(.installed) {
                            BrowserExtensionsSettingsView(model: model, topics: topics)
                        }
                    }
                }
                .frame(maxWidth: 740)
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($scrollPosition)
            .onChange(of: search) { scrollPosition.scrollTo(edge: .top) }
            .id(selection)
        }
        .toggleStyle(.switch)
        .textFieldStyle(.roundedBorder)
        .background(Color(nsColor: theme.usesGlass ? .windowBackgroundColor : theme.windowBackground))
        .onChange(of: selection) { search = "" }
        .onChange(of: searchFocused) {
            if searchFocused { model.shortcutRecorder.cancel() }
        }
        .onExitCommand {
            if !search.isEmpty { search = "" }
            else { model.dismissSettings() }
        }
        .onAppear(perform: refreshDefaultBrowserStatus)
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSApplication.didBecomeActiveNotification
            )
        ) { _ in
            refreshDefaultBrowserStatus()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: BrowserManualUpdate.checkFinished
            )
        ) { notification in
            guard let rawValue = notification.userInfo?[
                BrowserManualUpdate.statusUserInfoKey
            ] as? String,
            let status = BrowserManualUpdate.CheckStatus(rawValue: rawValue)
            else { return }
            updateCheckStatus = status
            isCheckingForUpdates = false
        }
        .onChange(of: memoryLimitFraction) { _, newValue in
            let normalized = BrowserMemoryLimitSettings.normalizedFraction(newValue)
            if normalized != newValue {
                memoryLimitFraction = normalized
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                Text(BrowserLocalization.string("settings_title"))
                    .font(.system(size: 28, weight: .bold))
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
                Color.clear.frame(width: 0, height: 0)
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(
                    BrowserLocalization.string(selection == .shortcuts ? "shortcut_search" : "settings_search"),
                    text: $search
                )
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !search.isEmpty {
                    Button {
                        search = ""
                        searchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(BrowserLocalization.string("settings_clear_search"))
                }
            }
            .padding(.horizontal, 12)
            .frame(minWidth: 130, maxWidth: 225, minHeight: 34)
            .background(.primary.opacity(0.055), in: .capsule)
            .overlay { Capsule().strokeBorder(searchFocused ? Color.accentColor : .clear, lineWidth: 2) }

            Button { model.dismissSettings() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .browserGlassButtonStyle()
            .buttonBorderShape(.circle)
            .help(BrowserLocalization.string("close"))
            .accessibilityLabel(BrowserLocalization.string("close"))
        }
    }

    private var navigation: some View {
        ViewThatFits(in: .horizontal) {
            settingsTabRow(horizontalPadding: 8) { Text($0.title) }
            settingsTabRow(horizontalPadding: 5) { Text($0.shortTitle) }
            settingsTabRow(horizontalPadding: 7) { Image(systemName: $0.symbol) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func settingsTabRow<Label: View>(
        horizontalPadding: CGFloat, @ViewBuilder label: @escaping (BrowserSettingsSection) -> Label
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(BrowserSettingsSection.allCases) { section in
                let selected = section == selection && !isSearching
                Button {
                    navigate(to: section)
                } label: {
                    label(section)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .padding(.horizontal, horizontalPadding)
                        .frame(minHeight: 34)
                        .background(selected ? Color.accentColor.opacity(0.12) : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(section.title)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func navigate(to section: BrowserSettingsSection) {
        search = ""
        searchFocused = false
        model.presentedSettingsSection = section
    }

    @ViewBuilder
    private func generalSettings(_ topics: Set<SettingsTopic>) -> some View {
        if !topics.isDisjoint(with: [.browser, .blocking, .updates, .tour]) {
            SettingsCard {
                if topics.contains(.browser) {
                    SettingsRow(symbol: "globe", tint: .blue,
                                title: BrowserLocalization.string("default_browser"),
                                detail: BrowserLocalization.string("default_browser_detail")) {
                        if isDefaultBrowser {
                            Label(BrowserLocalization.string("default_browser_current"), systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else if isDefaultBrowserUpdateInProgress {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(BrowserLocalization.string("make_default_browser"), action: makeDefaultBrowser)
                        }
                    }
                    if let defaultBrowserError {
                        Text(defaultBrowserError).foregroundStyle(.red)
                    }
                }
                if topics.contains(.blocking) {
                    if topics.contains(.browser) { Divider() }
                    SettingsRow(symbol: "shield.lefthalf.filled", tint: .green,
                                title: BrowserLocalization.string("adblock_enabled"),
                                detail: BrowserLocalization.string("adblock_detail")) {
                        Toggle(BrowserLocalization.string("adblock_enabled"), isOn: $adBlock.isEnabled)
                            .labelsHidden()
                    }
                    if adBlock.hasFailed {
                        Text(BrowserLocalization.string("adblock_failed")).foregroundStyle(.red)
                    }
                }
                if topics.contains(.updates) {
                    if !topics.isDisjoint(with: [.browser, .blocking]) { Divider() }
                    SettingsRow(symbol: "arrow.triangle.2.circlepath", tint: .blue,
                                title: BrowserLocalization.string("updates"),
                                detail: BrowserLocalization.string("updates_detail")) {
                        Button(BrowserLocalization.string("check_for_updates")) {
                            isCheckingForUpdates = true
                            updateCheckStatus = nil
                            NotificationCenter.default.post(name: BrowserManualUpdate.checkRequested, object: nil)
                        }
                        .disabled(isCheckingForUpdates)
                    }
                    if isCheckingForUpdates {
                        HStack {
                            ProgressView().controlSize(.small)
                            SettingsDetail(BrowserLocalization.string("checking_for_updates"))
                        }
                    } else if let status = updateCheckStatus {
                        Text(updateCheckStatusText(status))
                            .foregroundStyle(status == .unavailable || status == .configurationMissing ? .red : .secondary)
                    }
                }
                if topics.contains(.tour) {
                    if !topics.isDisjoint(with: [.browser, .blocking, .updates]) { Divider() }
                    SettingsRow(symbol: "sparkles", tint: .purple,
                                title: BrowserLocalization.string("onboarding_section_title"),
                                detail: BrowserLocalization.string("onboarding_section_detail")) {
                        Button(BrowserLocalization.string("onboarding_replay")) {
                            model.dismissSettings()
                            BrowserOnboarding.requestReplay()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func appearanceSettings(_ topics: Set<SettingsTopic>) -> some View {
        if topics.contains(.theme) {
            SettingsCard("browser_theme") {
                Picker(BrowserLocalization.string("browser_theme"), selection: themeMode) {
                    ForEach(BrowserTheme.Mode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)

                if theme.mode == .solid {
                    Divider()
                    ColorPicker(
                        BrowserLocalization.string("browser_theme_color"),
                        selection: solidColorSelection,
                        supportsOpacity: false
                    )
                    HStack(spacing: 8) {
                        solidColorPreset("browser_theme_white", color: BrowserTheme.white)
                        solidColorPreset("browser_theme_black", color: BrowserTheme.black)
                    }
                    .controlSize(.small)
                }
            }
        }
        if topics.contains(.tabs) {
            SettingsCard("tab_bar_section") {
                TabBarLayoutPicker(model: model)
                SettingsDetail(tabBarLayoutDetail)
            }
        }
        if topics.contains(.frame) {
            let frameTitle = BrowserLocalization.string(theme.usesGlass ? "glass_window_frame" : "flat_window_frame")
            let frameDetail = BrowserLocalization.string(theme.usesGlass ? "glass_window_frame_detail" : "flat_window_frame_detail")
            SettingsCard {
                SettingsRow(symbol: "macwindow", tint: .cyan,
                            title: frameTitle, detail: frameDetail) {
                    Toggle(frameTitle, isOn: Binding(
                        get: { model.showsGlassWindowFrame },
                        set: { model.setShowsGlassWindowFrame($0) }
                    )).labelsHidden()
                }
                if model.showsGlassWindowFrame {
                    Divider()
                    LabeledContent(BrowserLocalization.string("glass_frame_with_hidden_sidebar")) {
                        Toggle(BrowserLocalization.string("glass_frame_with_hidden_sidebar"), isOn: Binding(
                            get: { model.showsGlassFrameWithHiddenSidebar },
                            set: { model.setShowsGlassFrameWithHiddenSidebar($0) }
                        )).labelsHidden()
                    }
                }
            }
        }
        if topics.contains(.backdrop) {
            SettingsCard("fullscreen_panels") {
                if theme.usesGlass {
                    FullScreenPanelBackdropPicker()
                    SettingsDetail(BrowserLocalization.string("fullscreen_panels_detail"))
                } else {
                    SettingsDetail(BrowserLocalization.string("fullscreen_panels_glass_only"))
                }
            }
        }
    }

    private var themeMode: Binding<BrowserTheme.Mode> {
        Binding(
            get: { theme.mode },
            set: { mode in
                solidColor = theme.solidColor
                storedTheme = mode.rawValue
            }
        )
    }

    private var solidColorSelection: Binding<Color> {
        Binding(
            get: { Color(nsColor: theme.solidBackground) },
            set: { color in
                if let rgb = BrowserTheme.storedColor(color) {
                    solidColor = rgb
                }
            }
        )
    }

    private func solidColorPreset(_ title: String, color: Int) -> some View {
        let selected = theme.solidColor == color
        return Button {
            solidColor = color
        } label: {
            Label(
                BrowserLocalization.string(title),
                systemImage: selected ? "checkmark.circle.fill" : "circle"
            )
        }
        .buttonStyle(.bordered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var tabBarLayoutDetail: String {
        switch model.tabBarLayout {
        case .vertical:
            BrowserLocalization.string("tab_bar_vertical_detail")
        case .horizontal:
            switch model.horizontalTabBarStyle {
            case .standard:
                BrowserLocalization.string("tab_bar_horizontal_standard_detail")
            case .minimal:
                BrowserLocalization.string("tab_bar_horizontal_minimal_detail")
            }
        }
    }

    private var tabSleepMode: Binding<TabMemorySaverMode> {
        Binding(
            get: { TabMemorySaverMode(rawValue: tabSleepModeRaw) ?? BrowserTabSleepSettings.defaultMode },
            set: { tabSleepModeRaw = $0.rawValue }
        )
    }

    @ViewBuilder
    private func performanceSettings(_ topics: Set<SettingsTopic>) -> some View {
        if topics.contains(.saver) {
            SettingsCard("settings_saver") {
                SettingsDetail(BrowserLocalization.string("settings_saver_detail"))
                VStack(spacing: 3) {
                    ForEach(TabMemorySaverMode.allCases) { mode in
                        let selected = mode == tabSleepMode.wrappedValue
                        Button {
                            tabSleepMode.wrappedValue = mode
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(BrowserLocalization.string("settings_saver_\(mode.rawValue)"))
                                        .font(.system(size: 14, weight: .medium))
                                    SettingsDetail(mode.summary)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(selected ? Color.accentColor.opacity(0.09) : .clear, in: .rect(cornerRadius: 12))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                if tabSleepMode.wrappedValue != .off {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(BrowserLocalization.string("settings_exclusions")).fontWeight(.medium)
                        SettingsDetail(BrowserLocalization.string("settings_exclusions_detail"))
                        TextField(BrowserLocalization.string("settings_exclusions"),
                                  text: $tabSleepExcludedDomains,
                                  prompt: Text(verbatim: "web.telegram.org, figma.com, docs.google.com"))
                            .controlSize(.large)
                    }
                }
            }
        }
        if topics.contains(.limit) {
            SettingsCard {
                HStack {
                    Text(BrowserLocalization.string("memory_limit"))
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(memoryLimitFraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                }
                let range = BrowserMemoryLimitSettings.allowedRange
                Slider(value: $memoryLimitFraction, in: range, step: 0.05) {
                    Text(BrowserLocalization.string("memory_limit"))
                } minimumValueLabel: {
                    Text(range.lowerBound, format: .percent)
                } maximumValueLabel: {
                    Text(range.upperBound, format: .percent)
                }
                .labelsHidden()
                SettingsDetail(BrowserLocalization.string("memory_limit_detail", formattedMemoryLimit))
            }
        }
    }

    private var formattedMemoryLimit: String {
        let fraction = BrowserMemoryLimitSettings.normalizedFraction(memoryLimitFraction)
        let bytes = UInt64(Double(physicalMemoryBytes) * fraction)
        return ByteCountFormatter.string(
            fromByteCount: Int64(clamping: bytes),
            countStyle: .memory
        )
    }

    private func refreshDefaultBrowserStatus() {
        isDefaultBrowser = DefaultBrowserService.isDefaultBrowser()
    }

    private func updateCheckStatusText(
        _ status: BrowserManualUpdate.CheckStatus
    ) -> String {
        switch status {
        case .updateAvailable:
            BrowserLocalization.string("update_check_available")
        case .upToDate:
            BrowserLocalization.string("update_check_up_to_date")
        case .checkedRecently:
            BrowserLocalization.string("update_check_recently")
        case .unavailable:
            BrowserLocalization.string("update_check_failed")
        case .configurationMissing:
            BrowserLocalization.string("update_check_not_configured")
        case .checkInProgress:
            BrowserLocalization.string("checking_for_updates")
        }
    }

    private func makeDefaultBrowser() {
        defaultBrowserError = nil
        isDefaultBrowserUpdateInProgress = true
        DefaultBrowserService.makeDefaultBrowser { error in
            isDefaultBrowserUpdateInProgress = false
            isDefaultBrowser = DefaultBrowserService.isDefaultBrowser()
            if let error {
                defaultBrowserError = error.localizedDescription
            } else if !isDefaultBrowser {
                defaultBrowserError = BrowserLocalization.string(
                    "check_default_browser_settings"
                )
            }
        }
    }
}

private struct TabBarLayoutPicker: View {
    let model: BrowserWindowModel

    private enum Option: CaseIterable, Identifiable {
        case vertical
        case horizontalStandard
        case horizontalMinimal

        var id: Self { self }

        var title: String {
            switch self {
            case .vertical:
                BrowserLocalization.string("tab_bar_vertical")
            case .horizontalStandard:
                BrowserLocalization.string("tab_bar_horizontal_standard")
            case .horizontalMinimal:
                BrowserLocalization.string("tab_bar_horizontal_minimal")
            }
        }
    }

    private var selectedOption: Option {
        switch model.tabBarLayout {
        case .vertical:
            .vertical
        case .horizontal:
            model.horizontalTabBarStyle == .minimal ? .horizontalMinimal : .horizontalStandard
        }
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
            ForEach(Option.allCases) { option in
                let isSelected = selectedOption == option
                Button {
                    select(option)
                } label: {
                    VStack(spacing: 8) {
                        previewCard(for: option, isSelected: isSelected)
                        Text(option.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func select(_ option: Option) {
        switch option {
        case .vertical:
            model.setTabBarLayout(.vertical)
        case .horizontalStandard:
            model.setHorizontalTabBarStyle(.standard)
            model.setTabBarLayout(.horizontal)
        case .horizontalMinimal:
            model.setHorizontalTabBarStyle(.minimal)
            model.setTabBarLayout(.horizontal)
        }
    }

    @ViewBuilder
    private func previewCard(for option: Option, isSelected: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(isSelected ? 0.10 : 0.035))

            Group {
                switch option {
                case .vertical:
                    HStack(spacing: 4) {
                        VStack(alignment: .leading, spacing: 4) {
                            trafficDots
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(Color.accentColor.opacity(0.55))
                                .frame(height: 6)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(.primary.opacity(0.16))
                                .frame(height: 6)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(.primary.opacity(0.12))
                                .frame(height: 6)
                            Spacer()
                        }
                        .padding(6)
                        .frame(width: 40)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    }
                    .padding(5)

                case .horizontalStandard:
                    VStack(spacing: 4) {
                        VStack(spacing: 3) {
                            HStack(spacing: 3) {
                                trafficDots
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(Color.accentColor.opacity(0.55))
                                    .frame(width: 24, height: 6)
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(.primary.opacity(0.16))
                                    .frame(width: 20, height: 6)
                                Spacer()
                            }
                            HStack(spacing: 4) {
                                Circle().fill(.primary.opacity(0.2)).frame(width: 4, height: 4)
                                Circle().fill(.primary.opacity(0.2)).frame(width: 4, height: 4)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(.primary.opacity(0.14))
                                    .frame(height: 6)
                                Circle().fill(.primary.opacity(0.2)).frame(width: 4, height: 4)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    }
                    .padding(5)

                case .horizontalMinimal:
                    VStack(spacing: 4) {
                        HStack(spacing: 3) {
                            trafficDots
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor.opacity(0.55))
                                .frame(width: 34, height: 8)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(.primary.opacity(0.16))
                                .frame(width: 18, height: 7)
                            RoundedRectangle(cornerRadius: 2.5)
                                .fill(.primary.opacity(0.12))
                                .frame(width: 18, height: 7)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))

                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor))
                    }
                    .padding(5)
                }
            }
        }
        .frame(height: 98)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : .primary.opacity(0.12),
                    lineWidth: isSelected ? 2 : 1
                )
        }
    }

    private var trafficDots: some View {
        HStack(spacing: 2.5) {
            Circle().fill(.red.opacity(0.75)).frame(width: 4, height: 4)
            Circle().fill(.yellow.opacity(0.8)).frame(width: 4, height: 4)
            Circle().fill(.green.opacity(0.75)).frame(width: 4, height: 4)
        }
    }
}

extension TabMemorySaverMode {
    var summary: String {
        guard let timeout = idleEvictionTimeout else {
            return BrowserLocalization.string("settings_saver_off_detail")
        }
        return BrowserLocalization.string(
            "settings_saver_\(rawValue)_detail", hotBackgroundTabCount, Int(timeout / 60)
        )
    }
}
