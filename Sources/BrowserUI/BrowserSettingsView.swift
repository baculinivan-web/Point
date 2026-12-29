import AppKit
import BrowserCore
import BrowserEngine
import SwiftUI

public enum BrowserSettingsSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case performance
    case extensions

    public var id: Self { self }

    var title: String {
        BrowserLocalization.string("settings_section_\(rawValue)")
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .performance: "memorychip"
        case .extensions: "puzzlepiece.extension"
        }
    }
}

public struct BrowserSettingsView: View {
    @Bindable private var model: BrowserWindowModel
    @AppStorage(BrowserMemoryLimitSettings.defaultsKey)
    private var memoryLimitFraction = BrowserMemoryLimitSettings.defaultFraction
    @AppStorage(BrowserTabSleepSettings.modeDefaultsKey)
    private var tabSleepModeRaw = BrowserTabSleepSettings.defaultMode.rawValue
    @AppStorage(BrowserTabSleepSettings.excludedDomainsDefaultsKey)
    private var tabSleepExcludedDomains = ""
    @Bindable private var adBlock = AdBlockController.shared

    @State private var isDefaultBrowser = false
    @State private var isDefaultBrowserUpdateInProgress = false
    @State private var defaultBrowserError: String?
    @State private var isCheckingForUpdates = false
    @State private var updateCheckStatus: BrowserManualUpdate.CheckStatus?

    private let physicalMemoryBytes = ProcessInfo.processInfo.physicalMemory

    public init(model: BrowserWindowModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 0) {
            settingsSidebar
                .frame(width: 158)

            Divider()

            VStack(spacing: 0) {
                settingsHeader
                Divider()
                selectedSettings
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { model.dismissSettings() }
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

    private var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(BrowserLocalization.string("settings_title"))
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)

            ForEach(BrowserSettingsSection.allCases) { section in
                Button {
                    model.presentedSettingsSection = section
                } label: {
                    Label(section.title, systemImage: section.symbol)
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(
                            selection == section
                                ? Color.accentColor.opacity(0.88)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .foregroundStyle(selection == section ? .white : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding(12)
        .background(.primary.opacity(0.035))
    }

    private var settingsHeader: some View {
        HStack {
            Label(selection.title, systemImage: selection.symbol)
                .font(.headline)

            Spacer()

            Button {
                model.dismissSettings()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .help(BrowserLocalization.string("close"))
            .accessibilityLabel(BrowserLocalization.string("close"))
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    @ViewBuilder
    private var selectedSettings: some View {
        switch selection {
        case .general:
            generalSettings
        case .appearance:
            appearanceSettings
        case .performance:
            performanceSettings
        case .extensions:
            BrowserExtensionsSettingsView(model: model)
        }
    }

    private var selection: BrowserSettingsSection {
        model.presentedSettingsSection ?? .general
    }

    private var generalSettings: some View {
        Form {
            Section(BrowserLocalization.string("adblock_section")) {
                Toggle(BrowserLocalization.string("adblock_enabled"), isOn: $adBlock.isEnabled)
                Text(BrowserLocalization.string("adblock_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if adBlock.hasFailed {
                    Text(BrowserLocalization.string("adblock_failed"))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section(BrowserLocalization.string("side_apps_section")) {
                Toggle(
                    BrowserLocalization.string("side_apps_context_button_enabled"),
                    isOn: Binding(
                        get: { model.isSideAppPageContextButtonEnabled },
                        set: { model.setSideAppPageContextButtonEnabled($0) }
                    )
                )
                Text(BrowserLocalization.string("side_apps_context_button_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section(BrowserLocalization.string("default_browser")) {
                Text(BrowserLocalization.string("default_browser_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if isDefaultBrowser {
                    Label(
                        BrowserLocalization.string("default_browser_current"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.green)
                } else {
                    Button(BrowserLocalization.string("make_default_browser")) {
                        makeDefaultBrowser()
                    }
                    .disabled(isDefaultBrowserUpdateInProgress)
                }

                if isDefaultBrowserUpdateInProgress {
                    ProgressView().controlSize(.small)
                }

                if let defaultBrowserError {
                    Text(defaultBrowserError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section(BrowserLocalization.string("updates")) {
                Text(BrowserLocalization.string("updates_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(BrowserLocalization.string("check_for_updates")) {
                    isCheckingForUpdates = true
                    updateCheckStatus = nil
                    NotificationCenter.default.post(
                        name: BrowserManualUpdate.checkRequested,
                        object: nil
                    )
                }
                .disabled(isCheckingForUpdates)

                if isCheckingForUpdates {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(BrowserLocalization.string("checking_for_updates"))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else if let updateCheckStatus {
                    Text(updateCheckStatusText(updateCheckStatus))
                        .font(.caption)
                        .foregroundStyle(
                            updateCheckStatus == .unavailable
                                || updateCheckStatus == .configurationMissing
                                ? .red : .secondary
                        )
                }
            }

            Section(BrowserLocalization.string("onboarding_section_title")) {
                Text(BrowserLocalization.string("onboarding_section_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(BrowserLocalization.string("onboarding_replay")) {
                    model.dismissSettings()
                    BrowserOnboarding.requestReplay()
                }
            }
        }
        .settingsFormStyle()
    }

    private var appearanceSettings: some View {
        Form {
            Section(BrowserLocalization.string("tab_bar_section")) {
                TabBarLayoutPicker(model: model)

                Text(tabBarLayoutDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section(BrowserLocalization.string("window_frame_section")) {
                Toggle(
                    BrowserLocalization.string("glass_window_frame"),
                    isOn: Binding(
                        get: { model.showsGlassWindowFrame },
                        set: { model.setShowsGlassWindowFrame($0) }
                    )
                )

                if model.showsGlassWindowFrame {
                    Toggle(
                        BrowserLocalization.string("glass_frame_with_hidden_sidebar"),
                        isOn: Binding(
                            get: { model.showsGlassFrameWithHiddenSidebar },
                            set: { model.setShowsGlassFrameWithHiddenSidebar($0) }
                        )
                    )
                }

                Text(BrowserLocalization.string("glass_window_frame_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section(BrowserLocalization.string("fullscreen_panels")) {
                Text(BrowserLocalization.string("fullscreen_panels_detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                FullScreenPanelBackdropPicker()
            }
        }
        .settingsFormStyle()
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

    private var performanceSettings: some View {
        Form {
            Section(BrowserLocalization.string("memory_management")) {
                Picker("Экономия памяти вкладок", selection: tabSleepMode) {
                    Text("Сбалансированный (4 активные + сон 10 мин)").tag(TabMemorySaverMode.balanced)
                    Text("Экономия памяти (2 активные + сон 5 мин)").tag(TabMemorySaverMode.aggressive)
                    Text("Выкл (только по лимиту RAM)").tag(TabMemorySaverMode.off)
                }

                Text("Неактивные вкладки выгружаются из памяти с сохранением скролла и истории. Закреплённые вкладки (в сбалансированном режиме), медиа и страницы с несохранённым вводом защищены.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if tabSleepMode.wrappedValue != .off {
                    TextField(
                        "Не усыплять сайты (через запятую)",
                        text: $tabSleepExcludedDomains,
                        prompt: Text(verbatim: "web.telegram.org, figma.com, docs.google.com")
                    )
                }

                LabeledContent(BrowserLocalization.string("memory_limit")) {
                    Text(memoryLimitFraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }

                Slider(
                    value: $memoryLimitFraction,
                    in: BrowserMemoryLimitSettings.allowedRange,
                    step: 0.05
                ) {
                    Text(BrowserLocalization.string("memory_limit"))
                } minimumValueLabel: {
                    Text("25%").font(.caption)
                } maximumValueLabel: {
                    Text("90%").font(.caption)
                }

                Text(BrowserLocalization.string(
                    "memory_limit_detail",
                    formattedMemoryLimit
                ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .settingsFormStyle()
    }

    private var formattedMemoryLimit: String {
        let bytes = UInt64(Double(physicalMemoryBytes) * memoryLimitFraction)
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
        HStack(spacing: 12) {
            ForEach(Option.allCases) { option in
                let isSelected = selectedOption == option
                Button {
                    select(option)
                } label: {
                    VStack(spacing: 8) {
                        previewCard(for: option, isSelected: isSelected)
                        Text(option.title)
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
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
                .fill(.primary.opacity(0.05))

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
        .frame(height: 76)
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

private extension View {
    func settingsFormStyle() -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
    }
}
