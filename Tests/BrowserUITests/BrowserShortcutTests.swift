import AppKit
import BrowserCore
import BrowserPersistence
import SwiftUI
import Testing
@testable import BrowserUI

@Suite("Browser shortcuts")
@MainActor
struct BrowserShortcutTests {
    @Test
    func catalogListsEveryActionOnceAndDefaultsDoNotConflict() {
        let catalog = BrowserShortcutGroup.allCases.flatMap(\.actions)
        #expect(Set(catalog) == Set(BrowserShortcutAction.allCases))
        #expect(catalog.count == Set(catalog).count)
        let defaults = catalog.compactMap(\.defaultBinding)
        #expect(Set(defaults).count == defaults.count)
        #expect(defaults.allSatisfy { $0.isAssignable && !$0.isReserved })
        #expect(BrowserShortcutAction.recentForward.defaultBinding?.display == "⌃⇥")
        #expect(BrowserShortcutAction.recentBackward.defaultBinding?.display == "⌃⇧⇥")
    }

    @Test
    func alternatesAndUnboundDefaultsSurviveRelaunch() throws {
        let suite = "BrowserShortcutTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let primary = BrowserShortcutSlot(.newTab)
        let alternate = BrowserShortcutSlot(.newTab, .alternate)
        let key = BrowserKeyBinding("k", [.command, .shift])
        let preferences = BrowserShortcutPreferences(defaults: defaults)
        preferences.set(nil, at: primary)
        preferences.set(key, at: alternate)

        let reloaded = BrowserShortcutPreferences(defaults: defaults)
        #expect(reloaded.binding(for: primary) == nil)
        #expect(reloaded.action(for: key) == .newTab)
        #expect(reloaded.preferredBinding(for: .newTab) == key)
        #expect(reloaded.action(for: BrowserKeyBinding("t")) == nil)

        reloaded.reset(.newTab)
        #expect(reloaded.binding(for: primary) == BrowserKeyBinding("t"))
        #expect(reloaded.binding(for: alternate) == nil)
        #expect(!reloaded.isCustomized)
    }

    @Test
    func reassigningAndRestoringAConflictingDefaultRequireConfirmation() throws {
        try withPreferences { preferences in
            let history = BrowserShortcutSlot(.history)
            let find = BrowserShortcutSlot(.find)
            let findKey = try #require(find.defaultBinding)

            preferences.set(findKey, at: history)
            #expect(preferences.action(for: findKey) == .find)
            #expect(preferences.conflict(for: findKey, at: history) == find)

            preferences.set(findKey, at: history, replacing: true)
            #expect(preferences.action(for: findKey) == .history)
            #expect(preferences.binding(for: find) == nil)

            preferences.reset(.find)
            #expect(preferences.action(for: findKey) == .history)
            preferences.reset(.find, replacing: true)
            #expect(preferences.action(for: findKey) == .find)
            #expect(preferences.binding(for: history) == nil)

            preferences.resetAll()
            #expect(preferences.binding(for: history) == history.defaultBinding)
        }
    }

    @Test
    func oneCommandCanMoveItsBindingBetweenSlots() throws {
        try withPreferences { preferences in
            let primary = BrowserShortcutSlot(.newTab)
            let alternate = BrowserShortcutSlot(.newTab, .alternate)
            let defaultKey = try #require(primary.defaultBinding)
            preferences.set(defaultKey, at: alternate, replacing: true)
            #expect(preferences.binding(for: primary) == nil)
            #expect(preferences.binding(for: alternate) == defaultKey)
            preferences.reset(.newTab)
            #expect(preferences.binding(for: primary) == defaultKey)
            #expect(preferences.binding(for: alternate) == nil)
        }
    }

    @Test
    func recorderPreservesReservedCommandsAndCancelsWithEscape() throws {
        try withPreferences { preferences in
            let recorder = BrowserShortcutRecorder()
            let slot = BrowserShortcutSlot(.newTab)
            recorder.start(slot)
            let copy = try #require(keyEvent(code: 8, key: "c", modifiers: .command))
            #expect(recorder.capture(copy, in: preferences))
            #expect(recorder.errorKey == "shortcut_reserved")
            #expect(preferences.binding(for: slot) == slot.defaultBinding)

            let escape = try #require(keyEvent(code: 53, key: "\u{1b}"))
            #expect(recorder.capture(escape, in: preferences))
            #expect(recorder.recording == nil)

            recorder.start(slot)
            let controlTab = try #require(keyEvent(code: 48, key: "\t", modifiers: .control))
            #expect(recorder.capture(controlTab, in: preferences))
            #expect(recorder.conflict?.existing.action == .recentForward)
            recorder.replace(in: preferences)
            #expect(preferences.binding(for: slot)?.display == "⌃⇥")
            #expect(preferences.preferredBinding(for: .recentForward) == nil)
        }
    }

    @Test
    func shortcutActionsUseTheFocusedWindowModel() {
        let first = makeModel()
        let second = makeModel()
        BrowserShortcutAction.shortcutSettings.perform(in: first)
        #expect(first.presentedSettingsSection == .shortcuts)
        #expect(second.presentedSettingsSection == nil)

        BrowserShortcutAction.closeTab.perform(in: first)
        #expect(first.activeTab == nil)
        let originalSpace = second.selectedSpaceID
        BrowserShortcutAction.newSpace.perform(in: second)
        #expect(second.selectedSpaceID != originalSpace)
        BrowserShortcutAction.previousSpace.perform(in: second)
        #expect(second.selectedSpaceID == originalSpace)
    }

    @Test
    func zoomCommandsShowTheAppliedLevel() throws {
        let model = makeModel()
        model.navigate(to: try #require(URL(string: "about:blank")))
        let webView = try #require(model.activeTab?.engine?.webView)
        let format = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))

        BrowserShortcutAction.zoomIn.perform(in: model)
        #expect(webView.pageZoom == 1.2)
        #expect(model.toastMessage == BrowserLocalization.string("page_zoom_status", 1.2.formatted(format)))

        BrowserShortcutAction.zoomOut.perform(in: model)
        #expect(abs(webView.pageZoom - 1) < 0.0001)
        #expect(model.toastMessage == BrowserLocalization.string("page_zoom_status", 1.0.formatted(format)))

        webView.pageZoom = 2
        BrowserShortcutAction.resetZoom.perform(in: model)
        #expect(webView.pageZoom == 1)
        #expect(model.toastMessage == BrowserLocalization.string("page_zoom_status", 1.0.formatted(format)))
    }

    private func keyEvent(
        code: UInt16, key: String, modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: 0, windowNumber: 0, context: nil, characters: key,
            charactersIgnoringModifiers: key, isARepeat: false, keyCode: code
        )
    }

    private func withPreferences(_ body: (BrowserShortcutPreferences) throws -> Void) throws {
        let suite = "BrowserShortcutTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(BrowserShortcutPreferences(defaults: defaults))
    }

    private func makeModel() -> BrowserWindowModel {
        BrowserWindowModel(
            repository: InMemorySessionRepository(),
            sitePermissionRepository: InMemorySitePermissionRepository(),
            browsingHistoryRepository: InMemoryBrowsingHistoryRepository(),
            isPrivate: true
        )
    }
}
