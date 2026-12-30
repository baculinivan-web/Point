import AppKit
import BrowserCore
import Observation

@MainActor
@Observable
final class BrowserShortcutRecorder {
    struct Conflict {
        let binding: BrowserKeyBinding
        let existing: BrowserShortcutSlot
        let destination: BrowserShortcutSlot
        let resetsAction: Bool
    }

    private(set) var recording: BrowserShortcutSlot?
    private(set) var conflict: Conflict?
    private(set) var errorKey: String?

    func start(_ slot: BrowserShortcutSlot) {
        cancel()
        recording = slot
    }

    func cancel() {
        recording = nil
        conflict = nil
        errorKey = nil
    }

    func capture(_ event: NSEvent, in preferences: BrowserShortcutPreferences) -> Bool {
        guard let recording else { return false }
        guard !event.isARepeat else { return true }
        if event.keyCode == 53 {
            cancel()
            return true
        }
        conflict = nil
        guard let binding = BrowserKeyBinding(event: event), binding.isAssignable else {
            errorKey = "shortcut_invalid"
            return true
        }
        guard !binding.isReserved else {
            errorKey = "shortcut_reserved"
            return true
        }
        errorKey = nil
        if let existing = preferences.conflict(for: binding, at: recording) {
            conflict = Conflict(binding: binding, existing: existing, destination: recording, resetsAction: false)
        } else {
            preferences.set(binding, at: recording)
            cancel()
        }
        return true
    }

    func reset(_ action: BrowserShortcutAction, in preferences: BrowserShortcutPreferences) {
        cancel()
        let slot = BrowserShortcutSlot(action)
        if let standard = slot.defaultBinding,
           let existing = preferences.conflict(for: standard, at: slot), existing.action != action {
            conflict = Conflict(binding: standard, existing: existing, destination: slot, resetsAction: true)
        } else {
            preferences.reset(action)
        }
    }

    func replace(in preferences: BrowserShortcutPreferences) {
        guard let conflict else { return }
        if conflict.resetsAction {
            preferences.reset(conflict.destination.action, replacing: true)
        } else {
            preferences.set(conflict.binding, at: conflict.destination, replacing: true)
        }
        cancel()
    }
}
