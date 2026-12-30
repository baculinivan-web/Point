import AppKit
import BrowserCore
import Observation

struct BrowserShortcutSlot: Hashable {
    enum Position: String, CaseIterable { case primary, alternate }

    let action: BrowserShortcutAction
    let position: Position

    init(_ action: BrowserShortcutAction, _ position: Position = .primary) {
        self.action = action
        self.position = position
    }

    var storageKey: String { "\(action.rawValue).\(position.rawValue)" }
    var defaultBinding: BrowserKeyBinding? { position == .primary ? action.defaultBinding : nil }

    static let all = BrowserShortcutAction.allCases.flatMap { action in
        Position.allCases.map { Self(action, $0) }
    }
}

@MainActor
@Observable
final class BrowserShortcutPreferences {
    static let shared = BrowserShortcutPreferences()
    private static let defaultsKey = "BrowserKeyboardShortcuts"

    private enum Override: Codable {
        case custom(BrowserKeyBinding)
        case disabled
    }

    private let defaults: UserDefaults
    private var overrides: [String: Override]
    private var bindings: [BrowserShortcutSlot: BrowserKeyBinding] = [:]
    private var slotsByBinding: [BrowserKeyBinding: BrowserShortcutSlot] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        overrides = defaults.data(forKey: Self.defaultsKey).flatMap {
            try? JSONDecoder().decode([String: Override].self, from: $0)
        } ?? [:]
        resolveBindings()
    }

    var isCustomized: Bool { !overrides.isEmpty }

    func isCustomized(_ action: BrowserShortcutAction) -> Bool {
        BrowserShortcutSlot.Position.allCases.contains {
            overrides[BrowserShortcutSlot(action, $0).storageKey] != nil
        }
    }

    func binding(for slot: BrowserShortcutSlot) -> BrowserKeyBinding? { bindings[slot] }

    func preferredBinding(for action: BrowserShortcutAction) -> BrowserKeyBinding? {
        binding(for: BrowserShortcutSlot(action)) ?? binding(for: BrowserShortcutSlot(action, .alternate))
    }

    func action(for binding: BrowserKeyBinding) -> BrowserShortcutAction? {
        slotsByBinding[binding]?.action
    }

    func conflict(for binding: BrowserKeyBinding, at slot: BrowserShortcutSlot) -> BrowserShortcutSlot? {
        guard let existing = slotsByBinding[binding], existing != slot else { return nil }
        return existing
    }

    func set(_ binding: BrowserKeyBinding?, at slot: BrowserShortcutSlot, replacing: Bool = false) {
        if let binding {
            guard binding.isAssignable, !binding.isReserved else { return }
            if let conflict = conflict(for: binding, at: slot) {
                guard replacing else { return }
                overrides[conflict.storageKey] = .disabled
            }
        }
        if binding == slot.defaultBinding {
            overrides.removeValue(forKey: slot.storageKey)
        } else if let binding {
            overrides[slot.storageKey] = .custom(binding)
        } else {
            overrides[slot.storageKey] = .disabled
        }
        update()
    }

    func canReset(_ action: BrowserShortcutAction) -> Bool {
        isCustomized(action) || binding(for: BrowserShortcutSlot(action)) != action.defaultBinding
    }

    func reset(_ action: BrowserShortcutAction, replacing: Bool = false) {
        let primary = BrowserShortcutSlot(action)
        if let standard = primary.defaultBinding,
           let conflict = conflict(for: standard, at: primary),
           conflict.action != action {
            guard replacing else { return }
            overrides[conflict.storageKey] = .disabled
        }
        for position in BrowserShortcutSlot.Position.allCases {
            overrides.removeValue(forKey: BrowserShortcutSlot(action, position).storageKey)
        }
        update()
    }

    func resetAll() {
        overrides.removeAll()
        update()
    }

    func hint(_ title: String, for action: BrowserShortcutAction) -> String {
        guard let binding = preferredBinding(for: action) else { return title }
        return "\(title) (\(binding.display))"
    }

    private func update() {
        resolveBindings()
        if overrides.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else if let data = try? JSONEncoder().encode(overrides) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private func resolveBindings() {
        var resolved: [BrowserShortcutSlot: BrowserKeyBinding] = [:]
        var taken: [BrowserKeyBinding: BrowserShortcutSlot] = [:]
        for slot in BrowserShortcutSlot.all {
            guard case let .custom(binding) = overrides[slot.storageKey],
                  binding.isAssignable, !binding.isReserved, taken[binding] == nil else { continue }
            resolved[slot] = binding
            taken[binding] = slot
        }
        for slot in BrowserShortcutSlot.all {
            guard overrides[slot.storageKey] == nil,
                  let binding = slot.defaultBinding, taken[binding] == nil else { continue }
            resolved[slot] = binding
            taken[binding] = slot
        }
        bindings = resolved
        slotsByBinding = taken
    }
}
