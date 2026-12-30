import BrowserCore
import SwiftUI

struct BrowserShortcutsSettingsView: View {
    let query: String
    let recorder: BrowserShortcutRecorder
    private let preferences = BrowserShortcutPreferences.shared
    @State private var filter: Filter = .all
    @State private var showingResetConfirmation = false

    private enum Filter: String, CaseIterable, Identifiable {
        case all, assigned, customized
        var id: Self { self }
        var title: String { BrowserLocalization.string("shortcut_filter_\(rawValue)") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(BrowserLocalization.string("settings_section_shortcuts"))
                            .font(.system(size: 16, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        SettingsDetail(BrowserLocalization.string("shortcut_editor_detail"))
                    }
                    Spacer(minLength: 4)
                    Button(BrowserLocalization.string("shortcut_reset_all")) {
                        recorder.cancel()
                        showingResetConfirmation = true
                    }
                    .disabled(!preferences.isCustomized)
                }

                Picker(BrowserLocalization.string("shortcut_filter"), selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            let groups = BrowserShortcutGroup.allCases.compactMap { group in
                let actions = Self.matches(in: group, query: query).filter { action in
                    switch filter {
                    case .all: true
                    case .assigned: preferences.preferredBinding(for: action) != nil
                    case .customized: preferences.isCustomized(action)
                    }
                }
                return actions.isEmpty ? nil : (group, actions)
            }

            if groups.isEmpty {
                ContentUnavailableView(
                    BrowserLocalization.string("shortcut_no_matches"),
                    systemImage: "keyboard"
                )
                .padding(.vertical, 24)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(groups, id: \.0) { group, actions in
                        SettingsCard {
                            Text(group.title)
                                .font(.system(size: 15, weight: .semibold))
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(actions) { action in
                                    if action != actions.first { Divider() }
                                    shortcutRow(action)
                                }
                            }
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            BrowserLocalization.string("shortcut_reset_all_question"),
            isPresented: $showingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button(BrowserLocalization.string("shortcut_reset_all"), role: .destructive) {
                preferences.resetAll()
            }
            Button(BrowserLocalization.string("cancel"), role: .cancel) {}
        }
        .onDisappear { recorder.cancel() }
        .onChange(of: query) { recorder.cancel() }
        .onChange(of: filter) { recorder.cancel() }
    }

    private func shortcutRow(_ action: BrowserShortcutAction) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(action.title)
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                bindingButton(for: BrowserShortcutSlot(action))
                bindingButton(for: BrowserShortcutSlot(action, .alternate))
                Menu {
                    Button(BrowserLocalization.string("shortcut_remove_primary")) {
                        recorder.cancel()
                        preferences.set(nil, at: BrowserShortcutSlot(action))
                    }
                    .disabled(preferences.binding(for: BrowserShortcutSlot(action)) == nil)
                    Button(BrowserLocalization.string("shortcut_remove_alternate")) {
                        recorder.cancel()
                        preferences.set(nil, at: BrowserShortcutSlot(action, .alternate))
                    }
                    .disabled(preferences.binding(for: BrowserShortcutSlot(action, .alternate)) == nil)
                    Divider()
                    Button(BrowserLocalization.string("shortcut_reset_command")) {
                        recorder.reset(action, in: preferences)
                    }
                    .disabled(!preferences.canReset(action))
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 25, height: 27)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(BrowserLocalization.string("shortcut_options", action.title))
            }

            if let conflict = recorder.conflict, conflict.destination.action == action {
                HStack {
                    Label(
                        BrowserLocalization.string(
                            "shortcut_conflict", conflict.binding.display, conflict.existing.action.title
                        ),
                        systemImage: "exclamationmark.circle"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button(BrowserLocalization.string("cancel")) { recorder.cancel() }
                    Button(BrowserLocalization.string("shortcut_replace")) {
                        recorder.replace(in: preferences)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if recorder.recording?.action == action {
                SettingsDetail(BrowserLocalization.string(recorder.errorKey ?? "shortcut_record_hint"))
            }
        }
        .padding(.vertical, 5)
    }

    private func bindingButton(for slot: BrowserShortcutSlot) -> some View {
        let binding = preferences.binding(for: slot)
        let isRecording = recorder.recording == slot
        let slotTitle = BrowserLocalization.string(
            slot.position == .primary ? "shortcut_primary" : "shortcut_alternate"
        )
        return Button {
            if isRecording { recorder.cancel() }
            else { recorder.start(slot) }
        } label: {
            Group {
                if isRecording {
                    Text(BrowserLocalization.string("shortcut_record"))
                        .font(.system(size: 11, weight: .semibold))
                } else if let binding {
                    Text(binding.display)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                } else {
                    Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                }
            }
            .foregroundStyle(isRecording ? Color.accentColor : binding == nil ? .secondary : .primary)
            .padding(.horizontal, 6)
            .frame(minWidth: 64, minHeight: 26)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isRecording ? Color.accentColor : .primary.opacity(0.1))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(slotTitle)
        .accessibilityLabel(BrowserLocalization.string("shortcut_accessibility_slot", slot.action.title, slotTitle))
        .accessibilityValue(binding?.display ?? BrowserLocalization.string("shortcut_unassigned"))
    }

    static func hasMatches(for query: String) -> Bool {
        BrowserShortcutGroup.allCases.contains { !matches(in: $0, query: query).isEmpty }
    }

    private static func matches(in group: BrowserShortcutGroup, query: String) -> [BrowserShortcutAction] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return group.actions }
        let preferences = BrowserShortcutPreferences.shared
        let section = BrowserLocalization.string("settings_section_shortcuts")
        return group.actions.filter { action in
            let terms = [section, group.title, action.title]
                + BrowserShortcutSlot.Position.allCases.compactMap {
                    preferences.binding(for: BrowserShortcutSlot(action, $0))?.display
                }
            return words.allSatisfy { word in terms.contains { $0.localizedStandardContains(word) } }
        }
    }
}
