import BrowserCore
import SwiftUI

private struct BrowserWindowModelKey: FocusedValueKey {
    typealias Value = BrowserWindowModel
}

extension FocusedValues {
    var browserWindowModel: BrowserWindowModel? {
        get { self[BrowserWindowModelKey.self] }
        set { self[BrowserWindowModelKey.self] = newValue }
    }
}

public struct BrowserCommands: Commands {
    @FocusedValue(\.browserWindowModel) private var model
    @AppStorage(BrowserTheme.defaultsKey) private var storedTheme = BrowserTheme.Mode.glass.rawValue
    private let shortcuts = BrowserShortcutPreferences.shared

    public init() {}

    public var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            command(.settings)
            command(.shortcutSettings)
        }

        CommandGroup(after: .appInfo) {
            command(.defaultBrowser)
            command(.passkeys)
            command(.sitePermissions)
            command(.clearData)
        }

        CommandGroup(replacing: .newItem) {
            command(.newTab)
            command(.newWindow)
            command(.privateWindow)
        }

        CommandGroup(after: .windowSize) {
            command(.closeWindow)
        }

        CommandMenu(BrowserLocalization.string("tabs")) {
            command(.closeTab)
            command(.reopenTab)
            command(.duplicateTab)
            command(.moveToWindow)

            Divider()

            command(.address)
            command(.find)
            command(.copyAddress)
            command(.downloads)
            command(.sidebar)

            command(.windowFrame, title: BrowserLocalization.string(
                BrowserTheme(storedMode: storedTheme).usesGlass ? "glass_window_frame" : "flat_window_frame"
            ), checked: model?.showsGlassWindowFrame == true)

            Menu(BrowserLocalization.string("tab_bar_layout_menu")) {
                command(.verticalTabs, checked: model?.tabBarLayout == .vertical)
                command(.horizontalTabs, checked: model?.tabBarLayout == .horizontal
                        && model?.horizontalTabBarStyle == .standard)
                command(.minimalTabs, checked: model?.tabBarLayout == .horizontal
                        && model?.horizontalTabBarStyle == .minimal)
            }
            .disabled(model == nil)
            command(.toggleLayout)

            Divider()

            command(.previousTab)
            command(.nextTab)
            command(.recentForward)
            command(.recentBackward)

            Menu(BrowserLocalization.string("shortcut_select_tab")) {
                ForEach(BrowserShortcutAction.numberedTabs) { command($0) }
            }
            Menu(BrowserLocalization.string("shortcut_organize_tabs")) {
                command(.pinTab)
                command(.bookmarkTab)
                command(.sleepTab)
                command(.wakeTab)
                Divider()
                command(.splitWithNextTab)
                command(.focusOtherPane)
                command(.expandPreview)
                command(.closePreview)
            }

            Menu(BrowserLocalization.string("shortcut_group_sideApp")) {
                ForEach(BrowserShortcutGroup.sideApp.actions) { command($0) }
            }

            Divider()
            command(.extensions)
            command(.memoryUsage, checked: model?.showsMemoryUsage == true)
        }

        CommandMenu(BrowserLocalization.string("shortcut_group_spaces")) {
            ForEach(BrowserShortcutGroup.spaces.actions) { command($0) }
        }

        CommandMenu(BrowserLocalization.string("history")) {
            command(.history)
        }

        CommandMenu(BrowserLocalization.string("navigation")) {
            command(.back)
            command(.forward)
            command(.reload)
            command(.hardReload)
            command(.stop)
            Divider()
            command(.zoomIn)
            command(.zoomOut)
            command(.resetZoom)
        }
    }

    private func command(
        _ action: BrowserShortcutAction, title: String? = nil, checked: Bool = false
    ) -> some View {
        Button {
            action.perform(in: model)
        } label: {
            if checked { Label(title ?? action.title, systemImage: "checkmark") }
            else { Text(title ?? action.title) }
        }
        .keyboardShortcut(shortcuts.preferredBinding(for: action)?.keyboardShortcut)
        .disabled(!action.isAvailable(in: model))
    }
}
