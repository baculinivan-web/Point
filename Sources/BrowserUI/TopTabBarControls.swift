@preconcurrency import AppKit
import BrowserCore
import SwiftUI

struct HorizontalOmniboxBar: View {
    let model: BrowserWindowModel
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.presentOmnibox(clearText: false)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: leadingIcon)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text(displayAddress)
                        .font(.system(size: 12.5))
                        .foregroundStyle(model.activeTab?.domain == nil ? .secondary : .primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if !isHovering || model.activeTab?.url == nil {
                        Text("⌘L")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(BrowserLocalization.string("address_and_search"))

            if isHovering, model.activeTab?.url != nil {
                Button {
                    model.copyActivePageURL()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SidebarControlStyle())
                .padding(.trailing, 4)
                .help(BrowserLocalization.string("copy_address"))
                .accessibilityLabel(BrowserLocalization.string("copy_address"))
            }
        }
        .frame(height: 28)
        .background(
            isHovering ? Color.primary.opacity(0.085) : Color.primary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(.primary.opacity(isHovering ? 0.14 : 0.08), lineWidth: 0.75)
        }
        .onHover { isHovering = $0 }
    }

    private var leadingIcon: String {
        if model.activeTab?.url?.scheme == "https" {
            return "lock.fill"
        }
        return "magnifyingglass"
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
            .frame(height: 36)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(filteredTabs) { tab in
                        HStack(spacing: 8) {
                            Button {
                                model.selectTab(tab.id)
                                onDismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    TabLoadingFavicon(tab: tab, size: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(tab.displayTitle)
                                            .font(.callout)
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
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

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
                        .padding(.horizontal, 8)
                        .frame(height: 38)
                        .background(
                            tab.id == model.selectedTabID
                                ? Color.accentColor.opacity(0.14)
                                : .clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .contextMenu { TabContextMenuContent(model: model, tab: tab) }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 360)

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

                Text("\(model.orderedSpaceTabs.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
        }
        .frame(width: 310)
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
