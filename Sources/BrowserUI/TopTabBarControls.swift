@preconcurrency import AppKit
import BrowserCore
import SwiftUI

struct HorizontalOmniboxBar: View {
    @Bindable var model: BrowserWindowModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var isHovering = false
    @State private var didCopyURL = false
    @State private var highlightedSuggestionID: String?

    private var isEditing: Bool {
        model.isOmniboxPresented && model.usesInlineTopOmnibox
    }

    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    var body: some View {
        HStack(spacing: 4) {
            if isEditing {
                inlineEditingContent
            } else {
                idleDisplayContent
            }
        }
        .frame(height: 29)
        .background(
            (isEditing || isHovering) ? surface.omniboxHoverFill : surface.omniboxFill,
            in: RoundedRectangle(cornerRadius: 9.5, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                .strokeBorder(
                    isEditing
                        ? Color.accentColor.opacity(0.75)
                        : (isHovering ? surface.omniboxBorder.opacity(1.5) : surface.omniboxBorder),
                    lineWidth: isEditing ? 1.5 : 0.75
                )
        }
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.16 : 0.045),
            radius: 2,
            y: 0.5
        )
        .overlay(alignment: .top) {
            if isEditing {
                InlineOmniboxSuggestionsPanel(
                    model: model,
                    highlightedSuggestionID: $highlightedSuggestionID
                )
                .offset(y: 35)
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                .zIndex(95)
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .animation(.easeOut(duration: 0.14), value: isEditing)
        .onHover { isHovering = $0 }
        .onChange(of: isEditing) { _, editing in
            if editing {
                highlightedSuggestionID = nil
                Task {
                    await model.refreshOmniboxHistoryIfNeeded()
                }
            }
        }
        .onChange(of: model.omniboxText) {
            highlightedSuggestionID = nil
        }
        .onChange(of: model.omniboxTabSuggestions) {
            if isEditing {
                model.refreshOmniboxSuggestions()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: BrowserWindowModel.omniboxHistoryClearedNotification)) { _ in
            model.invalidateOmniboxHistory()
        }
    }

    @ViewBuilder
    private var inlineEditingContent: some View {
        Menu {
            Section(BrowserLocalization.string("default_search_engine")) {
                ForEach(SearchEngine.allCases) { searchEngine in
                    Button {
                        model.selectSearchEngine(searchEngine)
                    } label: {
                        if model.searchEngine == searchEngine {
                            Label(searchEngine.displayName, systemImage: "checkmark")
                        } else {
                            Text(searchEngine.displayName)
                        }
                    }
                }
            }
        } label: {
            SearchEngineIcon(searchEngine: model.searchEngine)
                .scaleEffect(0.78)
                .frame(width: 24, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.leading, 4)

        InlineOmniboxTextField(
            text: $model.omniboxText,
            placeholder: BrowserLocalization.string("address_or_search_placeholder"),
            onSubmit: { activateHighlightedSuggestionOrSubmit() },
            onMoveHighlight: { offset in
                highlightedSuggestionID = OmniboxSuggestions.highlightedID(
                    in: model.omniboxSuggestions,
                    current: highlightedSuggestionID,
                    offset: offset
                )
            },
            onCancel: { model.dismissOmnibox() }
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 2)

        if !model.omniboxText.isEmpty {
            Button {
                model.omniboxText = ""
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 4)
            .accessibilityLabel(BrowserLocalization.string("clear"))
        } else {
            Spacer().frame(width: 8)
        }
    }

    @ViewBuilder
    private var idleDisplayContent: some View {
        if model.activeTab?.url != nil {
            Button {
                model.presentSitePermissions()
            } label: {
                Image(systemName: leadingIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isSecure ? Color.secondary : Color.orange)
                    .frame(width: 24, height: 22)
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(SidebarControlStyle())
            .padding(.leading, 4)
            .help(BrowserLocalization.string("site_permissions_tooltip"))
            .accessibilityLabel(BrowserLocalization.string("site_permissions"))
        }

        Button {
            model.presentOmnibox(clearText: false)
        } label: {
            HStack(spacing: 6) {
                if model.activeTab?.url == nil {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }

                Text(displayAddress)
                    .font(.system(size: 12.5, weight: model.activeTab?.domain == nil ? .regular : .medium))
                    .foregroundStyle(model.activeTab?.domain == nil ? .secondary : .primary)
                    .lineLimit(1)

                if let pageSubtitle {
                    Text("— \(pageSubtitle)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if !isHovering || model.activeTab?.url == nil {
                    Text("⌘L")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }
            }
            .padding(.leading, model.activeTab?.url == nil ? 10 : 2)
            .padding(.trailing, isHovering && model.activeTab?.url != nil ? 2 : 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(BrowserLocalization.string("address_and_search"))

        if isHovering, let activeTab = model.activeTab, activeTab.url != nil {
            HStack(spacing: 1) {
                Button {
                    model.copyActivePageURL()
                    didCopyURL = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1200))
                        didCopyURL = false
                    }
                } label: {
                    Image(systemName: didCopyURL ? "checkmark" : "link")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(didCopyURL ? Color.green : Color.secondary)
                        .frame(width: 24, height: 22)
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(SidebarControlStyle())
                .help(BrowserLocalization.string(didCopyURL ? "copied" : "copy_address"))
                .accessibilityLabel(BrowserLocalization.string("copy_address"))

                if activeTab.spaceID != .bookmarks {
                    Button {
                        model.saveTabAsBookmark(activeTab.id)
                    } label: {
                        Image(systemName: "bookmark")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 22)
                            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(SidebarControlStyle())
                    .help(BrowserLocalization.string("save_to_bookmarks"))
                    .accessibilityLabel(BrowserLocalization.string("save_to_bookmarks"))
                }
            }
            .padding(.trailing, 4)
            .transition(.opacity)
        }
    }

    private func activateHighlightedSuggestionOrSubmit() {
        if let suggestion = model.omniboxSuggestions.first(where: { $0.id == highlightedSuggestionID }) {
            model.activateOmniboxSuggestion(suggestion)
        } else {
            model.submitOmnibox()
        }
    }

    private var isSecure: Bool {
        model.activeTab?.url?.scheme == "https"
    }

    private var leadingIcon: String {
        isSecure ? "lock.fill" : "exclamationmark.shield"
    }

    private var displayAddress: String {
        if let domain = model.activeTab?.domain, !domain.isEmpty {
            return domain
        }
        if model.activeTab?.isSettings == true {
            return BrowserLocalization.string("settings_title")
        }
        return BrowserLocalization.string("search_or_address")
    }

    private var pageSubtitle: String? {
        guard let tab = model.activeTab,
              let domain = tab.domain, !domain.isEmpty
        else { return nil }
        let title = tab.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.caseInsensitiveCompare(domain) != .orderedSame else {
            return nil
        }
        return title
    }
}

struct PrivateWindowCompactBadge: View {
    var iconOnly = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "eye.slash.fill")
                .font(.system(size: 10.5, weight: .semibold))
            if !iconOnly {
                Text(BrowserLocalization.string("private_badge"))
                    .font(.system(size: 11, weight: .semibold))
            }
        }
        .foregroundStyle(.purple)
        .padding(.horizontal, iconOnly ? 6 : 8)
        .frame(height: 24)
        .background(Color.purple.opacity(0.14), in: Capsule())
        .help(BrowserLocalization.string("private_window_info"))
        .accessibilityLabel(BrowserLocalization.string("private_window"))
    }
}

struct TopSpaceSwitcherControl: View {
    let model: BrowserWindowModel
    let showsLabel: Bool

    @State private var editingSpaceID: TabSpaceID?
    @State private var draftName = ""

    private var currentSpace: TabSpace {
        model.selectedSpace ?? model.sortedSpaces[0]
    }

    var body: some View {
        Menu {
            ForEach(model.sortedSpaces) { space in
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        model.selectSpace(space.id)
                    }
                } label: {
                    if space.id == model.selectedSpaceID {
                        Label(space.name, systemImage: "checkmark")
                    } else {
                        Label(space.name, systemImage: space.symbolName)
                    }
                }
            }

            Divider()

            Button {
                let id = model.createSpace()
                beginEditing(id)
            } label: {
                Label(BrowserLocalization.string("new_space"), systemImage: "plus")
            }

            if currentSpace.id != .bookmarks {
                Button(BrowserLocalization.string("rename")) {
                    beginEditing(currentSpace.id)
                }
                if model.spaces.count > 1 {
                    Button(BrowserLocalization.string("delete_space"), role: .destructive) {
                        model.deleteSpace(currentSpace.id)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: currentSpace.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                if showsLabel, model.spaces.count > 1 || currentSpace.id == .bookmarks {
                    Text(currentSpace.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .frame(maxWidth: 96, alignment: .leading)
                }
            }
            .foregroundStyle(.primary.opacity(0.84))
            .padding(.horizontal, showsLabel && model.spaces.count > 1 ? 8 : 7)
            .frame(height: 26)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: BookmarkSpaceFramePreferenceKey.self,
                    value: proxy.frame(in: .global)
                )
            }
        }
        .help(currentSpace.name)
        .accessibilityLabel(BrowserLocalization.string("spaces_menu"))
        .popover(isPresented: editingBinding, arrowEdge: .bottom) {
            if let editingSpaceID,
               let space = model.spaces.first(where: { $0.id == editingSpaceID }) {
                SpaceEditor(
                    model: model,
                    space: space,
                    draftName: $draftName,
                    onDone: finishEditing
                )
            }
        }
    }

    private func beginEditing(_ id: TabSpaceID) {
        draftName = model.spaces.first(where: { $0.id == id })?.name ?? ""
        editingSpaceID = id
    }

    private func finishEditing() {
        guard let editingSpaceID else { return }
        model.renameSpace(editingSpaceID, to: draftName)
        self.editingSpaceID = nil
    }

    private var editingBinding: Binding<Bool> {
        Binding(
            get: { editingSpaceID != nil },
            set: { if !$0 { editingSpaceID = nil } }
        )
    }
}

struct AllTabsPopoverButton: View {
    let model: BrowserWindowModel
    @State private var isPresented = false
    @State private var query = ""

    var body: some View {
        Button {
            query = ""
            isPresented.toggle()
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(SidebarControlStyle())
        .help(BrowserLocalization.string("all_tabs"))
        .accessibilityLabel(BrowserLocalization.string("all_tabs"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            AllTabsPopoverContent(
                model: model,
                query: $query,
                onDismiss: { isPresented = false }
            )
        }
    }
}

private struct AllTabsPopoverContent: View {
    let model: BrowserWindowModel
    @Binding var query: String
    let onDismiss: () -> Void

    @FocusState private var isSearchFocused: Bool
    @State private var highlightedIndex = 0
    @State private var hoveredTabID: TabID?

    private var filteredTabs: [BrowserTab] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let spaceTabs = model.orderedSpaceTabs
        guard !trimmed.isEmpty else { return spaceTabs }
        return spaceTabs.filter { tab in
            tab.displayTitle.localizedCaseInsensitiveContains(trimmed)
                || (tab.url?.absoluteString.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    BrowserLocalization.string("filter_tabs_placeholder"),
                    text: $query
                )
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($isSearchFocused)
                .onSubmit {
                    selectHighlightedTab()
                }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(filteredTabs.enumerated()), id: \.element.id) { index, tab in
                            let isSelected = tab.id == model.selectedTabID
                            let isHighlighted = index == highlightedIndex
                            let isHovered = hoveredTabID == tab.id

                            HStack(spacing: 8) {
                                Button {
                                    model.selectTab(tab.id)
                                    onDismiss()
                                } label: {
                                    HStack(spacing: 8) {
                                        TabLoadingFavicon(tab: tab, size: 18)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(tab.displayTitle)
                                                .font(.callout.weight(isSelected ? .medium : .regular))
                                                .lineLimit(1)
                                            if let domain = tab.domain {
                                                Text(domain)
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 4)
                                        if tab.isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                        if tab.lifecycleState == .evicted || tab.lifecycleState == .suspended {
                                            Image(systemName: "moon.fill")
                                                .font(.system(size: 9))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if tab.mediaPlayback != nil {
                                    TabAudioIndicatorButton(model: model, tab: tab, size: 20)
                                }

                                if isHovered || isHighlighted || isSelected {
                                    Button {
                                        model.closeTab(tab.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 22, height: 22)
                                    }
                                    .buttonStyle(SidebarControlStyle())
                                }
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 40)
                            .background(
                                rowBackground(isSelected: isSelected, isHighlighted: isHighlighted, isHovered: isHovered),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .id(tab.id)
                            .onHover { hovering in
                                hoveredTabID = hovering ? tab.id : (hoveredTabID == tab.id ? nil : hoveredTabID)
                            }
                            .contextMenu { TabContextMenuContent(model: model, tab: tab) }
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 360)
                .onChange(of: highlightedIndex) { _, newIndex in
                    guard filteredTabs.indices.contains(newIndex) else { return }
                    proxy.scrollTo(filteredTabs[newIndex].id, anchor: .center)
                }
            }

            Divider()

            HStack {
                Button {
                    model.createFolder()
                    onDismiss()
                } label: {
                    Label(BrowserLocalization.string("new_folder"), systemImage: "folder.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(filteredTabs.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
        }
        .frame(width: 320)
        .onAppear {
            isSearchFocused = true
            highlightedIndex = filteredTabs.firstIndex { $0.id == model.selectedTabID } ?? 0
        }
        .onChange(of: query) { _, _ in
            highlightedIndex = 0
        }
        .onKeyPress(.downArrow) {
            moveHighlight(by: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveHighlight(by: -1)
            return .handled
        }
        .onExitCommand { onDismiss() }
    }

    private func moveHighlight(by delta: Int) {
        let count = filteredTabs.count
        guard count > 0 else { return }
        highlightedIndex = (highlightedIndex + delta + count) % count
    }

    private func selectHighlightedTab() {
        guard filteredTabs.indices.contains(highlightedIndex) else { return }
        model.selectTab(filteredTabs[highlightedIndex].id)
        onDismiss()
    }

    private func rowBackground(isSelected: Bool, isHighlighted: Bool, isHovered: Bool) -> Color {
        if isHighlighted { return Color.accentColor.opacity(0.16) }
        if isSelected { return Color.primary.opacity(0.08) }
        if isHovered { return Color.primary.opacity(0.05) }
        return .clear
    }
}

/// Translates vertical mouse-wheel scrolling over the horizontal tab strip into horizontal scroll.
struct HorizontalScrollWheelBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> WheelBridgeView { WheelBridgeView() }
    func updateNSView(_ nsView: WheelBridgeView, context: Context) {}

    @MainActor
    final class WheelBridgeView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeMonitor()
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    self?.handle(event) ?? event
                }
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard event.window === window,
                  !event.hasPreciseScrollingDeltas,
                  event.scrollingDeltaX == 0,
                  event.scrollingDeltaY != 0,
                  bounds.contains(convert(event.locationInWindow, from: nil))
            else { return event }

            guard let container = superview,
                  let scrollView = findHorizontalScrollView(in: container),
                  let documentView = scrollView.documentView,
                  documentView.frame.width > scrollView.contentView.bounds.width
            else { return event }

            var origin = scrollView.contentView.bounds.origin
            let maxX = max(0, documentView.frame.width - scrollView.contentView.bounds.width)
            origin.x = min(max(origin.x - event.scrollingDeltaY * 14, 0), maxX)
            scrollView.contentView.scroll(to: origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            return nil
        }

        private func findHorizontalScrollView(in root: NSView) -> NSScrollView? {
            if let scrollView = root as? NSScrollView {
                return scrollView
            }
            for subview in root.subviews {
                if let match = findHorizontalScrollView(in: subview) {
                    return match
                }
            }
            return nil
        }

        private func removeMonitor() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

/// Closes a horizontal tab on middle-click using a single monitor for the entire bar.
struct HorizontalTabMiddleClickMonitor: NSViewRepresentable {
    let onMiddleClick: @MainActor (CGPoint) -> Void

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.onMiddleClick = onMiddleClick
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.onMiddleClick = onMiddleClick
    }

    @MainActor
    final class MonitorView: NSView {
        var onMiddleClick: (@MainActor (CGPoint) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeMonitor()
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseUp) { [weak self] event in
                    self?.handle(event) ?? event
                }
            }
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard event.buttonNumber == 2,
                  event.window === window
            else { return event }
            let local = convert(event.locationInWindow, from: nil)
            guard bounds.contains(local) else { return event }
            let swiftUIPoint = CGPoint(x: local.x, y: bounds.height - local.y)
            onMiddleClick?(swiftUIPoint)
            return nil
        }

        private func removeMonitor() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
