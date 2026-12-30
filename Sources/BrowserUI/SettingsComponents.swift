import BrowserCore
import SwiftUI

/// Search the same localized labels and descriptions that appear in each group.
enum SettingsTopic: CaseIterable {
    case browser, blocking, updates, tour
    case theme, tabs, frame, backdrop
    case sideApp, integration
    case shortcuts
    case saver, limit
    case install, installed

    var section: BrowserSettingsSection {
        switch self {
        case .browser, .blocking, .updates, .tour: .general
        case .theme, .tabs, .frame, .backdrop: .appearance
        case .sideApp, .integration: .sideApp
        case .shortcuts: .shortcuts
        case .saver, .limit: .performance
        case .install, .installed: .extensions
        }
    }

    var keys: [String] {
        switch self {
        case .browser: ["default_browser", "default_browser_detail", "make_default_browser"]
        case .blocking: ["adblock_section", "adblock_enabled", "adblock_detail"]
        case .updates: ["updates", "updates_detail", "check_for_updates"]
        case .tour: ["onboarding_section_title", "onboarding_section_detail"]
        case .theme: ["browser_theme", "browser_theme_color", "browser_theme_white", "browser_theme_black"]
            + BrowserTheme.Mode.allCases.map(\.titleKey)
        case .tabs: ["tab_bar_section", "tab_bar_vertical", "tab_bar_vertical_detail", "tab_bar_horizontal_standard_detail",
                     "tab_bar_horizontal_minimal_detail", "tab_bar_horizontal_standard", "tab_bar_horizontal_minimal"]
        case .frame: ["glass_window_frame", "glass_frame_with_hidden_sidebar", "glass_window_frame_detail",
                      "flat_window_frame", "flat_window_frame_detail"]
        case .backdrop: ["fullscreen_panels", "fullscreen_panels_detail", "fullscreen_panels_glass_only",
                         "fullscreen_panel_backdrop_picker",
                         "fullscreen_panel_custom_start", "fullscreen_panel_custom_end"]
        case .sideApp: ["side_app_selected_section", "side_apps_presets", "side_apps_custom_url", "side_app_single_hint"]
        case .integration: ["mcp_section_title", "mcp_section_detail", "mcp_enable_toggle", "mcp_advanced_relay", "mcp_copy_url"]
        case .shortcuts: ["shortcut_search", "shortcut_editor_detail"]
        case .saver: ["settings_saver", "settings_saver_detail", "settings_exclusions", "settings_exclusions_detail"]
            + TabMemorySaverMode.allCases.flatMap { ["settings_saver_\($0.rawValue)", "settings_saver_\($0.rawValue)_detail"] }
        case .limit: ["memory_limit", "memory_limit_detail", "memory_management"]
        case .install: ["settings_install", "settings_compatibility", "extensions_description", "extensions_store_link", "extensions_install_folder", "extensions_compatibility"]
        case .installed: ["settings_installed", "extensions_permissions", "extensions_remove", "extensions_review_access"]
        }
    }

    @MainActor
    static func visible(
        in selection: BrowserSettingsSection, query: String, installedNames: [String]
    ) -> Set<Self> {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return Set(allCases.filter { $0.section == selection }) }
        return Set(allCases.filter { topic in
            if topic == .shortcuts {
                return selection == .shortcuts || BrowserShortcutsSettingsView.hasMatches(for: query)
            }
            var terms = [topic.section.title] + topic.keys.map { BrowserLocalization.string($0) }
            switch topic {
            case .sideApp: terms += SideAppPreset.catalog.map(\.title)
            case .installed: terms += installedNames
            case .backdrop: terms += FullScreenPanelBackdrop.allCases.map(\.title)
            case .limit: terms.append("RAM")
            default: break
            }
            return words.allSatisfy { word in terms.contains { $0.localizedStandardContains(word) } }
        })
    }
}

struct SettingsCard<Content: View>: View {
    private let title: String?
    private let content: Content
    @Environment(\.colorScheme) private var scheme

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                Text(BrowserLocalization.string(title))
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(scheme == .light ? Color.white : Color.white.opacity(0.055), in: .rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.075))
        }
        .shadow(color: .black.opacity(scheme == .light ? 0.035 : 0), radius: 5, y: 2)
    }
}

struct SettingsDetail: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsRow<Control: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: .rect(cornerRadius: 11))
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    labels.frame(minWidth: 205)
                    control().fixedSize()
                }
                VStack(alignment: .leading, spacing: 10) {
                    labels
                    control()
                }
            }
        }
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 14, weight: .semibold))
            SettingsDetail(detail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
