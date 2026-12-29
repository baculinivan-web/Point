import AppKit
import BrowserCore
import SwiftUI

struct HorizontalPinnedTabItem: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: HorizontalTabReorderState
    let isMinimal: Bool

    @State private var isHovering = false

    private var isSelected: Bool { model.selectedTabID == tab.id }
    private var isMultiSelected: Bool { model.selectedTabIDs.contains(tab.id) }

    var body: some View {
        Button {
            if isMinimal, isSelected, !NSEvent.modifierFlags.contains(.shift) {
                model.presentOmnibox(clearText: false)
            } else {
                model.selectTab(
                    tab.id,
                    extendingSelection: NSEvent.modifierFlags.contains(.shift)
                )
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                TabLoadingFavicon(tab: tab, size: 17)
                    .frame(width: isMinimal ? 30 : 34, height: isMinimal ? 30 : 28)

                if tab.mediaPlayback != nil {
                    Image(
                        systemName: tab.mediaPlayback?.isPlaying == true
                            ? "speaker.wave.2.fill"
                            : "speaker.slash.fill"
                    )
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(
                        tab.mediaPlayback?.isPlaying == true ? Color.accentColor : .secondary
                    )
                    .padding(2)
                    .background(.regularMaterial, in: Circle())
                    .offset(x: 2, y: 2)
                } else if tab.lifecycleState == .evicted {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 7, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(2)
                }
            }
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundFill)
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .opacity(reorderState.draggedTabIDs.contains(tab.id) ? 0 : 1)
        .background {
            HorizontalTabItemLayoutReader(
                layout: HorizontalTabItemLayout(
                    key: .tab(tab.id),
                    kind: .pinnedTab,
                    parentID: nil
                )
            )
        }
        .contextMenu { TabContextMenuContent(model: model, tab: tab) }
        .help(tab.url?.absoluteString ?? tab.displayTitle)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAddTraits(isMultiSelected ? .isSelected : [])
    }

    private var backgroundFill: Color {
        if isSelected {
            return Color.primary.opacity(0.13)
        }
        if isMultiSelected {
            return Color.accentColor.opacity(0.16)
        }
        return isHovering ? Color.primary.opacity(0.07) : Color.primary.opacity(0.03)
    }
}

struct HorizontalRegularTabItem: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: HorizontalTabReorderState
    let isMinimal: Bool
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var isSelected: Bool { model.selectedTabID == tab.id }
    private var isMultiSelected: Bool { model.selectedTabIDs.contains(tab.id) }

    private var effectiveWidth: CGFloat {
        if isMinimal, isSelected {
            return max(width, 210)
        }
        return width
    }

    var body: some View {
        HStack(spacing: 5) {
            Button {
                if isMinimal, isSelected, !NSEvent.modifierFlags.contains(.shift) {
                    model.presentOmnibox(clearText: false)
                } else {
                    model.selectTab(
                        tab.id,
                        extendingSelection: NSEvent.modifierFlags.contains(.shift)
                    )
                }
            } label: {
                HStack(spacing: 6) {
                    TabLoadingFavicon(tab: tab, size: 16)

                    if isMinimal, isSelected {
                        minimalActiveTitle
                    } else {
                        Text(tab.displayTitle)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.84))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if tab.lifecycleState == .evicted, !isHovering {
                        EvictedTabIndicator()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if tab.mediaPlayback != nil {
                TabAudioIndicatorButton(model: model, tab: tab, size: 18)
            }

            if showsCloseButton {
                Button {
                    model.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(SidebarControlStyle(showsHover: true))
                .help(BrowserLocalization.string("close_named_tab", tab.displayTitle))
                .accessibilityLabel(BrowserLocalization.string("close_named_tab", tab.displayTitle))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, showsCloseButton ? 5 : 8)
        .frame(width: effectiveWidth, height: isMinimal ? 30 : 28)
        .background { tabBackground }
        .overlay { tabBorder }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSelected)
        .onHover { isHovering = $0 }
        .opacity(reorderState.draggedTabIDs.contains(tab.id) ? 0 : 1)
        .background {
            HorizontalTabItemLayoutReader(
                layout: HorizontalTabItemLayout(
                    key: .tab(tab.id),
                    kind: .regularTab,
                    parentID: tab.folderID
                )
            )
        }
        .contextMenu { TabContextMenuContent(model: model, tab: tab) }
        .help(tooltipText)
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAddTraits(isMultiSelected ? .isSelected : [])
    }

    private var minimalActiveTitle: some View {
        HStack(spacing: 4) {
            Text(tab.domain ?? tab.displayTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            if isHovering {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            }
        }
    }

    private var showsCloseButton: Bool {
        isHovering || isSelected
    }

    private var tooltipText: String {
        if isMinimal, isSelected {
            return BrowserLocalization.string("active_tab_omnibox_help")
        }
        return tab.url?.absoluteString ?? tab.displayTitle
    }

    @ViewBuilder
    private var tabBackground: some View {
        let radius: CGFloat = isMinimal && isSelected ? 10 : 8
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(backgroundFill)
    }

    private var backgroundFill: Color {
        if isSelected {
            return isMinimal ? Color.primary.opacity(0.14) : Color.primary.opacity(0.13)
        }
        if isMultiSelected {
            return Color.accentColor.opacity(0.15)
        }
        return isHovering ? Color.primary.opacity(0.065) : .clear
    }

    @ViewBuilder
    private var tabBorder: some View {
        let radius: CGFloat = isMinimal && isSelected ? 10 : 8
        if isSelected {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.primary.opacity(isMinimal ? 0.16 : 0.12), lineWidth: 0.75)
        }
    }
}

struct HorizontalSplitTabItem: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let reorderState: HorizontalTabReorderState
    let isMinimal: Bool

    @State private var isHovering = false

    private var splitTabs: [BrowserTab] {
        model.tabs
            .filter { $0.folderID == folder.id }
            .sorted { $0.position < $1.position }
            .prefix(2)
            .map { $0 }
    }

    private var isActiveSplit: Bool {
        model.activeSplitFolderID == folder.id
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isActiveSplit ? Color.accentColor : .secondary)
                .padding(.leading, 6)

            ForEach(Array(splitTabs.enumerated()), id: \.element.id) { index, tab in
                if index > 0 {
                    Capsule()
                        .fill(.primary.opacity(0.16))
                        .frame(width: 1, height: 14)
                }

                Button {
                    model.selectTab(tab.id)
                } label: {
                    HStack(spacing: 4) {
                        TabLoadingFavicon(tab: tab, size: 14)
                        Text(tab.displayTitle)
                            .font(.system(size: 11.5, weight: model.selectedTabID == tab.id ? .medium : .regular))
                            .lineLimit(1)
                            .frame(maxWidth: 84, alignment: .leading)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: isMinimal ? 26 : 24)
                    .background {
                        if model.selectedTabID == tab.id {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(.primary.opacity(0.09))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { TabContextMenuContent(model: model, tab: tab) }
            }

            if isHovering || isActiveSplit, let first = splitTabs.first {
                Button {
                    model.closeTab(model.selectedTabID.flatMap { id in
                        splitTabs.contains(where: { $0.id == id }) ? id : nil
                    } ?? first.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(SidebarControlStyle())
                .padding(.trailing, 3)
            } else {
                Spacer().frame(width: 4)
            }
        }
        .frame(height: isMinimal ? 30 : 28)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isActiveSplit
                        ? Color.primary.opacity(0.13)
                        : (isHovering ? Color.primary.opacity(0.07) : Color.primary.opacity(0.04))
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isActiveSplit ? Color.accentColor.opacity(0.42) : .primary.opacity(0.09),
                    lineWidth: 0.75
                )
        }
        .onHover { isHovering = $0 }
        .opacity(reorderState.anchorFolder?.id == folder.id ? 0 : 1)
        .background {
            HorizontalTabItemLayoutReader(
                layout: HorizontalTabItemLayout(
                    key: .folder(folder.id),
                    kind: .folder,
                    parentID: folder.parentID
                )
            )
        }
        .contextMenu {
            FolderContextMenuContent(model: model, folder: folder, onRename: {})
        }
    }
}

struct HorizontalFolderGroupView: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let reorderState: HorizontalTabReorderState
    let isMinimal: Bool
    let tabWidth: CGFloat

    @State private var draftName = ""
    @FocusState private var isRenameFocused: Bool
    @State private var isPopoverPresented = false

    private var childItems: [SidebarTreeItem] {
        model.sidebarItems(in: folder.id)
    }

    private var containsSelectedTab: Bool {
        guard let selectedID = model.selectedTabID,
              let selectedTab = model.tabs.first(where: { $0.id == selectedID })
        else { return false }
        var currentID = selectedTab.folderID
        var visited: Set<TabFolderID> = []
        while let id = currentID, visited.insert(id).inserted {
            if id == folder.id { return true }
            currentID = model.folders.first(where: { $0.id == id })?.parentID
        }
        return false
    }

    var body: some View {
        HStack(spacing: 3) {
            folderChip

            if folder.isExpanded {
                ForEach(childItems) { child in
                    switch child {
                    case let .tab(tab):
                        HorizontalRegularTabItem(
                            model: model,
                            tab: tab,
                            reorderState: reorderState,
                            isMinimal: isMinimal,
                            width: min(tabWidth, isMinimal ? 156 : 176)
                        )
                        .id(tab.id)
                    case let .folder(subfolder):
                        if subfolder.isSplit {
                            HorizontalSplitTabItem(
                                model: model,
                                folder: subfolder,
                                reorderState: reorderState,
                                isMinimal: isMinimal
                            )
                            .id(subfolder.id)
                        } else {
                            HorizontalSubfolderPopoverChip(
                                model: model,
                                folder: subfolder,
                                isMinimal: isMinimal
                            )
                            .id(subfolder.id)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, folder.isExpanded ? 3 : 0)
        .padding(.vertical, folder.isExpanded ? 2 : 0)
        .background {
            if folder.isExpanded {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.opacity(0.08))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 0.75)
                    }
            }
        }
    }

    private var folderChip: some View {
        let isDropInside = reorderState.placement(for: .folder(folder.id)) == .inside
        return HStack(spacing: 5) {
            Image(systemName: folder.symbolName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            if model.renamingFolderID == folder.id {
                TextField(
                    BrowserLocalization.string("folder_name_placeholder"),
                    text: $draftName
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 90)
                .focused($isRenameFocused)
                .onSubmit { finishRenaming() }
                .onExitCommand { cancelRenaming() }
                .onChange(of: isRenameFocused) { wasFocused, isFocused in
                    if wasFocused, !isFocused, model.renamingFolderID == folder.id {
                        finishRenaming()
                    }
                }
                .task {
                    draftName = folder.name
                    isRenameFocused = true
                }
            } else {
                Text(model.displayName(for: folder))
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .frame(maxWidth: 110, alignment: .leading)
            }

            Text("\(model.tabCount(in: folder.id))")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .frame(height: 16)
                .background(.primary.opacity(0.08), in: Capsule())
        }
        .padding(.horizontal, 8)
        .frame(height: isMinimal ? 28 : 26)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isDropInside
                        ? Color.accentColor.opacity(0.22)
                        : (containsSelectedTab && !folder.isExpanded
                            ? Color.accentColor.opacity(0.14)
                            : Color.primary.opacity(0.06))
                )
        }
        .overlay {
            if isDropInside || (containsSelectedTab && !folder.isExpanded) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 1)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture {
            guard model.renamingFolderID != folder.id else { return }
            if NSEvent.modifierFlags.contains(.option) {
                isPopoverPresented = true
            } else {
                model.toggleFolder(folder.id)
            }
        }
        .opacity(reorderState.anchorFolder?.id == folder.id ? 0 : 1)
        .background {
            HorizontalTabItemLayoutReader(
                layout: HorizontalTabItemLayout(
                    key: .folder(folder.id),
                    kind: .folder,
                    parentID: folder.parentID
                )
            )
        }
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            FolderContentsPopover(model: model, folder: folder) {
                isPopoverPresented = false
            }
        }
        .contextMenu {
            FolderContextMenuContent(model: model, folder: folder) {
                draftName = folder.name
                model.renamingFolderID = folder.id
                isRenameFocused = true
            }
        }
    }

    private func finishRenaming() {
        model.renameFolder(folder.id, to: draftName)
        isRenameFocused = false
    }

    private func cancelRenaming() {
        model.renamingFolderID = nil
        isRenameFocused = false
    }
}

struct HorizontalSubfolderPopoverChip: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let isMinimal: Bool

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: folder.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(model.displayName(for: folder))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .frame(maxWidth: 96, alignment: .leading)
                Text("\(model.tabCount(in: folder.id))")
                    .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            .frame(height: isMinimal ? 28 : 26)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            FolderContentsPopover(model: model, folder: folder) {
                isPresented = false
            }
        }
    }
}

struct FolderContentsPopover: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: folder.symbolName)
                    .foregroundStyle(Color.accentColor)
                Text(model.displayName(for: folder))
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text("\(model.tabCount(in: folder.id))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    FolderPopoverTreeRows(
                        model: model,
                        parentID: folder.id,
                        depth: 0,
                        onSelectTab: onDismiss
                    )
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
            .frame(maxHeight: 340)
        }
        .frame(width: 280)
    }
}

struct FolderPopoverTreeRows: View {
    let model: BrowserWindowModel
    let parentID: TabFolderID?
    let depth: Int
    let onSelectTab: () -> Void

    var body: some View {
        ForEach(model.sidebarItems(in: parentID)) { item in
            switch item {
            case let .tab(tab):
                Button {
                    model.selectTab(tab.id)
                    onSelectTab()
                } label: {
                    HStack(spacing: 8) {
                        TabLoadingFavicon(tab: tab, size: 16)
                        Text(tab.displayTitle)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if tab.id == model.selectedTabID {
                            Image(systemName: "checkmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.leading, CGFloat(depth) * 14)
                    .frame(height: 30)
                    .background(
                        tab.id == model.selectedTabID ? Color.accentColor.opacity(0.14) : .clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { TabContextMenuContent(model: model, tab: tab) }

            case let .folder(subfolder):
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: subfolder.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(model.displayName(for: subfolder))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.leading, CGFloat(depth) * 14)
                    .padding(.top, 4)

                    FolderPopoverTreeRows(
                        model: model,
                        parentID: subfolder.id,
                        depth: depth + 1,
                        onSelectTab: onSelectTab
                    )
                }
            }
        }
    }
}

struct HorizontalTabDragOverlayView: View {
    let model: BrowserWindowModel
    let reorderState: HorizontalTabReorderState

    var body: some View {
        if let frame = reorderState.overlayFrame {
            Group {
                if let tab = reorderState.anchorTab {
                    HStack(spacing: 6) {
                        TabFavicon(tab: tab, size: 16)
                        if reorderState.sourceVisual != .pinned {
                            Text(tab.displayTitle)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        if reorderState.isDetachingToNewWindow {
                            Label(
                                BrowserLocalization.string("detach_to_new_window"),
                                systemImage: "macwindow.badge.plus"
                            )
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        } else if reorderState.draggedTabIDs.count > 1 {
                            Text("\(reorderState.draggedTabIDs.count)")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 5)
                                .background(.quaternary, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(minWidth: frame.width, minHeight: frame.height, maxHeight: frame.height)
                    .browserGlassSurface(cornerRadius: 9)
                    .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                } else if let folder = reorderState.anchorFolder {
                    Label(model.displayName(for: folder), systemImage: folder.symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: frame.height)
                        .browserGlassSurface(cornerRadius: 9)
                        .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                }
            }
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
            .zIndex(100)
        }
    }
}
