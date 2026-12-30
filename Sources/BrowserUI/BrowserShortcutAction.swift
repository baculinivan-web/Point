import AppKit
import BrowserCore
import SwiftUI

enum BrowserShortcutGroup: String, CaseIterable, Identifiable {
    case tabs, spaces, navigation, interface, sideApp, browser

    var id: Self { self }
    var title: String { BrowserLocalization.string("shortcut_group_\(rawValue)") }

    var actions: [BrowserShortcutAction] {
        switch self {
        case .tabs:
            [.newTab, .closeTab, .reopenTab, .duplicateTab, .previousTab, .nextTab,
             .recentForward, .recentBackward, .pinTab, .bookmarkTab, .moveToWindow,
             .sleepTab, .wakeTab, .splitWithNextTab, .focusOtherPane, .expandPreview, .closePreview]
                + BrowserShortcutAction.numberedTabs
        case .spaces:
            [.previousSpace, .nextSpace, .newSpace, .showBookmarks, .newFolder,
             .folderFromSelection, .moveOutOfFolder]
        case .navigation:
            [.address, .find, .copyAddress, .back, .forward, .reload, .hardReload, .stop,
             .zoomIn, .zoomOut, .resetZoom]
        case .interface:
            [.sidebar, .toggleLayout, .verticalTabs, .horizontalTabs, .minimalTabs,
             .windowFrame, .memoryUsage]
        case .sideApp:
            [.sideApp, .sideAppSettings, .sideAppReload, .sideAppHome, .sideAppInTab]
        case .browser:
            [.newWindow, .privateWindow, .closeWindow, .settings, .shortcutSettings, .extensions,
             .history, .downloads, .sitePermissions, .clearData, .defaultBrowser, .passkeys]
        }
    }
}

enum BrowserShortcutAction: String, CaseIterable, Identifiable {
    case newTab = "new_tab"
    case closeTab = "close_tab"
    case reopenTab = "reopen_closed_tab"
    case duplicateTab = "shortcut_duplicate_tab"
    case previousTab = "previous_tab"
    case nextTab = "next_tab"
    case recentForward = "shortcut_recent_forward"
    case recentBackward = "shortcut_recent_backward"
    case pinTab = "shortcut_pin_tab"
    case bookmarkTab = "save_to_bookmarks"
    case moveToWindow = "move_to_new_window"
    case sleepTab = "shortcut_sleep_selection"
    case wakeTab = "shortcut_wake_selection"
    case splitWithNextTab = "shortcut_split_with_next"
    case focusOtherPane = "shortcut_focus_other_pane"
    case expandPreview = "shortcut_expand_preview"
    case closePreview = "shortcut_close_preview"
    case tab1 = "tab_1", tab2 = "tab_2", tab3 = "tab_3", tab4 = "tab_4", tab5 = "tab_5"
    case tab6 = "tab_6", tab7 = "tab_7", tab8 = "tab_8", lastTab = "shortcut_last_tab"

    case previousSpace = "shortcut_previous_space"
    case nextSpace = "shortcut_next_space"
    case newSpace = "new_space"
    case showBookmarks = "shortcut_show_bookmarks"
    case newFolder = "new_folder"
    case folderFromSelection = "new_folder_from_selection"
    case moveOutOfFolder = "move_to_top_level"

    case address = "address_and_search"
    case find = "find_on_page"
    case copyAddress = "copy_page_address"
    case back, forward, reload
    case hardReload = "reload_bypass_cache"
    case stop = "stop"
    case zoomIn = "shortcut_zoom_in"
    case zoomOut = "shortcut_zoom_out"
    case resetZoom = "shortcut_reset_zoom"

    case sidebar = "toggle_sidebar"
    case toggleLayout = "toggle_tab_bar_layout"
    case verticalTabs = "tab_bar_vertical"
    case horizontalTabs = "tab_bar_horizontal_standard"
    case minimalTabs = "tab_bar_horizontal_minimal"
    case windowFrame = "glass_window_frame"
    case memoryUsage = "show_memory_usage"

    case sideApp = "side_apps_toggle"
    case sideAppSettings = "side_app_settings_menu"
    case sideAppReload = "shortcut_side_app_reload"
    case sideAppHome = "shortcut_side_app_home"
    case sideAppInTab = "shortcut_side_app_in_tab"

    case newWindow = "new_window"
    case privateWindow = "new_private_window"
    case closeWindow = "shortcut_close_window"
    case settings = "settings_title"
    case shortcutSettings = "settings_section_shortcuts"
    case extensions = "settings_section_extensions"
    case history = "show_full_history"
    case downloads
    case sitePermissions = "site_permissions"
    case clearData = "clear_browser_data"
    case defaultBrowser = "make_default_browser"
    case passkeys = "allow_passkeys"

    var id: Self { self }

    static let numberedTabs: [Self] = [.tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .lastTab]

    var title: String {
        if let index = Self.numberedTabs.firstIndex(of: self), self != .lastTab {
            return BrowserLocalization.string("shortcut_tab_number", index + 1)
        }
        return BrowserLocalization.string(rawValue)
    }

    var defaultBinding: BrowserKeyBinding? {
        if let index = Self.numberedTabs.firstIndex(of: self) { return BrowserKeyBinding(String(index + 1)) }
        switch self {
        case .newTab: return BrowserKeyBinding("t")
        case .closeTab: return BrowserKeyBinding("w")
        case .reopenTab: return BrowserKeyBinding("t", [.command, .shift])
        case .previousTab: return BrowserKeyBinding(String(KeyEquivalent.leftArrow.character), [.command, .option])
        case .nextTab: return BrowserKeyBinding(String(KeyEquivalent.rightArrow.character), [.command, .option])
        case .recentForward: return BrowserKeyBinding(String(KeyEquivalent.tab.character), .control)
        case .recentBackward: return BrowserKeyBinding(String(KeyEquivalent.tab.character), [.control, .shift])
        case .address: return BrowserKeyBinding("l")
        case .find: return BrowserKeyBinding("f")
        case .copyAddress: return BrowserKeyBinding("c", [.command, .shift])
        case .back: return BrowserKeyBinding("[")
        case .forward: return BrowserKeyBinding("]")
        case .reload: return BrowserKeyBinding("r")
        case .hardReload: return BrowserKeyBinding("r", [.command, .shift])
        case .sidebar: return BrowserKeyBinding("s")
        case .toggleLayout: return BrowserKeyBinding("s", [.command, .option])
        case .sideApp: return BrowserKeyBinding("a", [.command, .option])
        case .newWindow: return BrowserKeyBinding("n")
        case .privateWindow: return BrowserKeyBinding("n", [.command, .shift])
        case .closeWindow: return BrowserKeyBinding("w", [.command, .shift])
        case .settings: return BrowserKeyBinding(",")
        case .history: return BrowserKeyBinding("y")
        case .downloads: return BrowserKeyBinding("j", [.command, .shift])
        case .clearData: return BrowserKeyBinding(String(KeyEquivalent.delete.character), [.command, .shift])
        case .previousSpace: return BrowserKeyBinding(String(KeyEquivalent.leftArrow.character), [.command, .control])
        case .nextSpace: return BrowserKeyBinding(String(KeyEquivalent.rightArrow.character), [.command, .control])
        case .zoomIn: return BrowserKeyBinding("=")
        case .zoomOut: return BrowserKeyBinding("-")
        case .resetZoom: return BrowserKeyBinding("0")
        default: return nil
        }
    }

    var repeats: Bool {
        switch self {
        case .previousTab, .nextTab, .recentForward, .recentBackward, .previousSpace, .nextSpace,
             .back, .forward, .zoomIn, .zoomOut: true
        default: false
        }
    }

    var isRecentSwitcher: Bool { self == .recentForward || self == .recentBackward }
}
