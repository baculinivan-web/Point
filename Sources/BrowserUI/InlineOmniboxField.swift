@preconcurrency import AppKit
import BrowserCore
import SwiftUI

/// Native AppKit single-line text field for inline address-bar editing.
/// Automatically focuses and selects the entire URL when activated via `⌘L`
/// or a click, and routes up/down/return/escape commands cleanly.
struct InlineOmniboxTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onSubmit: @MainActor () -> Void
    let onMoveHighlight: @MainActor (Int) -> Void
    let onCancel: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5, weight: .regular)
        field.textColor = .labelColor
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingTail
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator

        DispatchQueue.main.async { [weak field] in
            guard let field, let window = field.window else { return }
            window.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: InlineOmniboxTextField

        init(_ parent: InlineOmniboxTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(
            _ control: NSControl,
            textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveHighlight(1)
                return true
            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveHighlight(-1)
                return true
            default:
                return false
            }
        }
    }
}

/// Floating Liquid Glass suggestions dropdown anchored directly below the
/// inline `HorizontalOmniboxBar`.
struct InlineOmniboxSuggestionsPanel: View {
    let model: BrowserWindowModel
    @Binding var highlightedSuggestionID: String?

    private var suggestions: [OmniboxSuggestion] { model.omniboxSuggestions }

    var body: some View {
        if model.omniboxError != nil || !suggestions.isEmpty {
            VStack(spacing: 0) {
                if let error = model.omniboxError {
                    Label(error, systemImage: "exclamationmark.shield")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 2) {
                                ForEach(suggestions) { suggestion in
                                    Button {
                                        model.activateOmniboxSuggestion(suggestion)
                                    } label: {
                                        HStack(spacing: 10) {
                                            OmniboxSuggestionIcon(model: model, suggestion: suggestion)
                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text(suggestion.title)
                                                    .font(.system(size: 12.5, weight: .medium))
                                                    .lineLimit(1)
                                                if !suggestion.detail.isEmpty {
                                                    Text(OmniboxSuggestionPresentation.detail(for: suggestion, in: model))
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer(minLength: 8)
                                            Text(OmniboxSuggestionPresentation.label(for: suggestion))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .contentShape(Rectangle())
                                        .padding(.horizontal, 12)
                                        .frame(height: 40)
                                        .background {
                                            if highlightedSuggestionID == suggestion.id {
                                                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                    .fill(Color.accentColor.opacity(0.16))
                                                    .padding(.horizontal, 5)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .id(suggestion.id)
                                    .onHover { isHovering in
                                        if isHovering { highlightedSuggestionID = suggestion.id }
                                    }
                                }
                            }
                            .padding(.vertical, 5)
                        }
                        .frame(height: min(CGFloat(suggestions.count) * 42 + 10, 340))
                        .onChange(of: highlightedSuggestionID) {
                            if let highlightedSuggestionID {
                                proxy.scrollTo(highlightedSuggestionID)
                            }
                        }
                    }
                }
            }
            .browserGlassSurface(cornerRadius: 14)
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(.primary.opacity(0.12), lineWidth: 0.75)
            }
            .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        }
    }
}
