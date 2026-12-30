import BrowserCore
import Foundation
import SwiftUI
import Testing
@testable import BrowserUI

@Suite("Settings")
@MainActor
struct BrowserSettingsTests {
    @Test
    func previousWhiteAndBlackThemesResolveToSolid() {
        let white = BrowserTheme(storedMode: "white")
        let black = BrowserTheme(storedMode: "black")
        #expect(white.mode == .solid)
        #expect(white.solidColor == BrowserTheme.white)
        #expect(white.colorScheme == .light)
        #expect(black.mode == .solid)
        #expect(black.solidColor == BrowserTheme.black)
        #expect(black.colorScheme == .dark)
    }

    @Test
    func solidColorRoundTripsAndSelectsContrastingAppearance() {
        let dark = BrowserTheme(storedMode: "solid", storedColor: 0x224466)
        let light = BrowserTheme(storedMode: "solid", storedColor: 0xF8CB80)
        #expect(BrowserTheme.storedColor(Color(nsColor: dark.solidBackground)) == 0x224466)
        #expect(BrowserTheme.storedColor(Color(nsColor: light.solidBackground)) == 0xF8CB80)
        #expect(dark.colorScheme == .dark)
        #expect(light.colorScheme == .light)
        #expect(BrowserTheme(storedMode: "glass", storedColor: 0x224466).colorScheme == nil)
    }

    @Test
    func settingsTabNeverLooksUnloaded() {
        let tab = BrowserTab(snapshot: PersistedTab(
            id: TabID(), title: "Settings", url: nil, isPinned: false, spaceID: TabSpaceID(), position: 0
        ))
        #expect(tab.showsEvictionIndicator)
        tab.isSettings = true
        #expect(!tab.showsEvictionIndicator)
    }

    @Test
    func emptySearchKeepsCurrentSection() {
        for section in BrowserSettingsSection.allCases {
            let topics = SettingsTopic.visible(in: section, query: "  ", installedNames: [])
            #expect(!topics.isEmpty)
            #expect(topics.allSatisfy { $0.section == section })
        }
    }

    @Test
    func searchMatchesLocalizedLabelsAndNamesAcrossSections() {
        func results(_ query: String) -> Set<SettingsTopic> {
            SettingsTopic.visible(in: .general, query: query, installedNames: ["Example Reader"])
        }
        #expect(results(BrowserLocalization.string("settings_exclusions")).contains(.saver))
        #expect(results("RAM").contains(.limit))
        #expect(results("claude") == [.sideApp])
        #expect(results(" reader EXAMPLE ") == [.installed])
        #expect(results("xyznosuchsetting").isEmpty)
    }

    @Test
    func memorySaverUsesPolicyValues() {
        for mode in TabMemorySaverMode.allCases {
            #expect(!mode.summary.hasPrefix("settings_"))
            #expect(!mode.summary.contains("%ld"))
            if let timeout = mode.idleEvictionTimeout {
                #expect(mode.summary.contains(String(mode.hotBackgroundTabCount)))
                #expect(mode.summary.contains(String(Int(timeout / 60))))
            }
        }
    }

    @Test
    func settingsHaveEnglishAndRussianTranslations() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let catalog = root.appending(path: "Sources/BrowserCore/Resources/Localizable.xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: Any])
        let keys = SettingsTopic.allCases.flatMap(\.keys)
            + BrowserSettingsSection.allCases.map { "settings_section_\($0.rawValue)" }
            + FullScreenPanelBackdrop.allCases.map { "fullscreen_panel_backdrop_\($0.rawValue)" }
            + ["settings_title", "settings_search", "settings_clear_search", "settings_no_extensions",
               "settings_install_action", "onboarding_side_app_title", "onboarding_side_app_detail",
               "onboarding_use_service", "onboarding_mcp_title", "onboarding_mcp_detail", "onboarding_mcp_connect"]
        for key in Set(keys) {
            let entry = try #require(strings[key] as? [String: Any], "Missing \(key)")
            let translations = try #require(entry["localizations"] as? [String: [String: [String: String]]])
            for language in ["en", "ru"] {
                let text = try #require(translations[language]?["stringUnit"]?["value"], "\(language) \(key)")
                #expect(!text.isEmpty)
                if language == "en" {
                    #expect(text.range(of: #"\p{Cyrillic}"#, options: .regularExpression) == nil, "\(key)")
                }
            }
        }
    }
}
