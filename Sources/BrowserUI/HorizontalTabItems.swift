import AppKit
import BrowserCore
import SwiftUI

struct HorizontalPinnedTabItem: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: HorizontalTabReorderState
    let hoverState: HorizontalTabHoverState
    let isMinimal: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    private var isSelected: Bool { model.selectedTabID == tab.id }
    private var isMultiSelected: Bool { model.selectedTabIDs.contains(tab.id) }
    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                hoverState.cancelImmediately()
                if isMinimal, isSelected, !NSEvent.modifierFlags.contains(.shift) {
                    model.presentOmnibox(clearText: false)
                } else {
                    model.selectTab(
                        tab.id,
                        extendingSelection: NSEvent.modifierFlags.contains(.shift)
                    )
                }
            } label: {
                ZStack {
                    TabLoadingFavicon(tab: tab, size: 17)
                        .overlay {
                            if tab.lifecycleState == .evicted || tab.lifecycleState == .suspended {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(
                                        style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])
                                    )
                                    .foregroundStyle(.secondary.opacity(0.45))
                                    .frame(width: 19, height: 19)
                            }
                        }
                }
                .frame(width: 32, height: isMinimal ? 32 : 30)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Capsule()
                            .fill(Color.accentColor)
                            .frame(width: 10, height: 2.25)
                            .padding(.bottom, 2)
                    }
                }
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(backgroundFill)
                }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(surface.activeTabBorder, lineWidth: 0.75)
                    } else if isMultiSelected {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.75)
                    }
                }
                .shadow(
                    color: isSelected ? surface.activeTabShadowColor : .clear,
                    radius: isSelected ? 3 : 0,
                    y: isSelected ? 1 : 0
                )
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)

            if let playback = tab.mediaPlayback {
                Button {
                    model.toggleMediaPlayback(for: tab.id)
                } label: {
                    Image(
                        systemName: playback.isPlaying
                            ? "speaker.wave.2.fill"
                            : "speaker.slash.fill"
                    )
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(playback.isPlaying ? Color.accentColor : .secondary)
                    .frame(width: 14, height: 14)
                    .background(.regularMaterial, in: Circle())
                    .overlay {
                        Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: 2)
                .help(BrowserLocalization.string(playback.isPlaying ? "media_pause" : "media_play"))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSelected)
        .onHover { hovering in
            isHovering = hovering
            hoverState.setHovering(
                hovering,
                tabID: tab.id,
                frame: reorderState.frame(for: .tab(tab.id)),
                isDragging: reorderState.isDragging
            )
        }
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
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAddTraits(isMultiSelected ? .isSelected : [])
    }

    private var backgroundFill: Color {
        if isSelected { return surface.activeTabFill }
        if isMultiSelected { return surface.multiSelectedTabFill }
        return isHovering ? surface.hoveredTabFill : .clear
    }
}

struct HorizontalRegularTabItem: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: HorizontalTabReorderState
    let hoverState: HorizontalTabHoverState
    let isMinimal: Bool
    let width: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var isHoveringClose = false
    @State private var didCopyURL = false

    private var isSelected: Bool { model.selectedTabID == tab.id }
    private var isMultiSelected: Bool { model.selectedTabIDs.contains(tab.id) }
    private var isSleeping: Bool {
        tab.lifecycleState == .evicted || tab.lifecycleState == .suspended
    }
    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    private var effectiveWidth: CGFloat {
        if isMinimal, isSelected {
            return min(max(width, 236), 312)
        }
        return width
    }

    private var cornerRadius: CGFloat {
        isMinimal && isSelected ? 11 : 9
    }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                hoverState.cancelImmediately()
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
                    leadingIconView

                    if isMinimal, isSelected {
                        minimalActiveAddressContent
                    } else {
                        Text(tab.displayTitle)
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(titleForeground)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .mask {
                                TabTitleEdgeFadeMask(fadesTrailing: showsCloseButton || tab.mediaPlayback != nil)
                            }
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isMinimal, isSelected, isHovering, tab.url != nil {
                minimalQuickActions
                    .transition(.opacity)
            }

            if tab.mediaPlayback != nil {
                TabAudioIndicatorButton(model: model, tab: tab, size: 18)
            }

            if showsCloseButton {
                Button {
                    hoverState.cancelImmediately()
                    model.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isHoveringClose ? .primary : .secondary)
                        .frame(width: 18, height: 18)
                        .background(
                            isHoveringClose ? Color.primary.opacity(0.11) : .clear,
                            in: Circle()
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { isHoveringClose = $0 }
                .help(BrowserLocalization.string("close_named_tab", tab.displayTitle))
                .accessibilityLabel(BrowserLocalization.string("close_named_tab", tab.displayTitle))
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, showsCloseButton ? 5 : 8)
        .frame(width: effectiveWidth, height: isMinimal ? 32 : 30)
        .background {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(backgroundFill)
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(surface.activeTabBorder, lineWidth: 0.75)
            } else if isMultiSelected {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.75)
            }
        }
        .shadow(
            color: isSelected ? surface.activeTabShadowColor : .clear,
            radius: isSelected ? 3 : 0,
            y: isSelected ? 1 : 0
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovering)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isSelected)
        .onHover { hovering in
            isHovering = hovering
            hoverState.setHovering(
                hovering,
                tabID: tab.id,
                frame: reorderState.frame(for: .tab(tab.id)),
                isDragging: reorderState.isDragging
            )
        }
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
        .accessibilityLabel(tab.displayTitle)
        .accessibilityAddTraits(isMultiSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var leadingIconView: some View {
        if isMinimal, isSelected, isHovering, tab.url?.scheme == "https" {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
        } else {
            TabLoadingFavicon(tab: tab, size: 16)
                .overlay {
                    if isSleeping, !isSelected {
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(
                                style: StrokeStyle(lineWidth: 0.7, dash: [2, 2])
                            )
                            .foregroundStyle(.secondary.opacity(0.42))
                            .frame(width: 17.5, height: 17.5)
                    }
                }
        }
    }

    private var minimalActiveAddressContent: some View {
        HStack(spacing: 4) {
            Text(tab.domain ?? tab.displayTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)

            if let subtitle = minimalPageSubtitle {
                Text("· \(subtitle)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .mask {
            TabTitleEdgeFadeMask(fadesTrailing: true)
        }
    }

    private var minimalPageSubtitle: String? {
        guard let domain = tab.domain, !domain.isEmpty else { return nil }
        let title = tab.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.caseInsensitiveCompare(domain) != .orderedSame else {
            return nil
        }
        return title
    }

    private var minimalQuickActions: some View {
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
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(didCopyURL ? Color.green : Color.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Circle())
            }
            .buttonStyle(SidebarControlStyle())
            .help(BrowserLocalization.string("copy_address"))
        }
    }

    private var titleForeground: Color {
        if isSelected { return .primary }
        if isSleeping { return .primary.opacity(0.56) }
        return isHovering ? .primary.opacity(0.94) : .primary.opacity(0.80)
    }

    private var showsCloseButton: Bool {
        isHovering || isSelected
    }

    private var backgroundFill: Color {
        if isSelected { return surface.activeTabFill }
        if isMultiSelected { return surface.multiSelectedTabFill }
        return isHovering ? surface.hoveredTabFill : .clear
    }
}

private struct TabTitleEdgeFadeMask: View {
    let fadesTrailing: Bool

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(.black)
            if fadesTrailing {
                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 10)
            }
        }
    }
}

struct HorizontalSplitTabItem: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let reorderState: HorizontalTabReorderState
    let hoverState: HorizontalTabHoverState
    let isMinimal: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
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

    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isActiveSplit ? Color.accentColor : .secondary)
                .padding(.leading, 7)

            ForEach(Array(splitTabs.enumerated()), id: \.element.id) { index, tab in
                if index > 0 {
                    Capsule()
                        .fill(surface.dividerColor)
                        .frame(width: 1, height: 14)
                }

                Button {
                    hoverState.cancelImmediately()
                    model.selectTab(tab.id)
                } label: {
                    HStack(spacing: 4) {
                        TabLoadingFavicon(tab: tab, size: 14)
                        Text(tab.displayTitle)
                            .font(.system(size: 11.5, weight: model.selectedTabID == tab.id ? .medium : .regular))
                            .foregroundStyle(model.selectedTabID == tab.id ? .primary : .secondary)
                            .lineLimit(1)
                            .frame(maxWidth: 82, alignment: .leading)
                    }
                    .padding(.horizontal, 5)
                    .frame(height: isMinimal ? 26 : 24)
                    .background {
                        if model.selectedTabID == tab.id {
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(.primary.opacity(colorScheme == .dark ? 0.12 : 0.07))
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
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(SidebarControlStyle())
                .padding(.trailing, 3)
            } else {
                Spacer().frame(width: 5)
            }
        }
        .frame(height: isMinimal ? 32 : 30)
        .background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isActiveSplit ? surface.activeTabFill : (isHovering ? surface.hoveredTabFill : .clear))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isActiveSplit ? Color.accentColor.opacity(0.45) : surface.dividerColor,
                    lineWidth: 0.75
                )
        }
        .shadow(
            color: isActiveSplit ? surface.activeTabShadowColor : .clear,
            radius: isActiveSplit ? 3 : 0,
            y: isActiveSplit ? 1 : 0
        )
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
    let hoverState: HorizontalTabHoverState
    let isMinimal: Bool
    let tabWidth: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draftName = ""
    @FocusState private var isRenameFocused: Bool
    @State private var isPopoverPresented = false
    @State private var isHovering = false

    private var tint: Color {
        HorizontalFolderTint.color(for: folder.id)
    }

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
                            hoverState: hoverState,
                            isMinimal: isMinimal,
                            width: min(tabWidth, isMinimal ? 152 : 172)
                        )
                        .id(tab.id)
                    case let .folder(subfolder):
                        if subfolder.isSplit {
                            HorizontalSplitTabItem(
                                model: model,
                                folder: subfolder,
                                reorderState: reorderState,
                                hoverState: hoverState,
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
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.085))
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(tint.opacity(0.65))
                            .frame(height: 2)
                            .padding(.horizontal, 10)
                            .padding(.top, 0.5)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(tint.opacity(0.26), lineWidth: 0.75)
                    }
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: folder.isExpanded)
    }

    private var folderChip: some View {
        let isDropInside = reorderState.placement(for: .folder(folder.id)) == .inside
        return HStack(spacing: 4.5) {
            Image(systemName: folder.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)

            if model.renamingFolderID == folder.id {
                TextField(
                    BrowserLocalization.string("folder_name_placeholder"),
                    text: $draftName
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 86)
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
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(1)
                    .frame(maxWidth: 94, alignment: .leading)
            }

            if containsSelectedTab, !folder.isExpanded {
                Circle()
                    .fill(tint)
                    .frame(width: 5, height: 5)
            }

            Text("\(model.tabCount(in: folder.id))")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(tint.opacity(colorScheme == .dark ? 0.92 : 0.85))
                .padding(.horizontal, 4.5)
                .frame(height: 15)
                .background(tint.opacity(colorScheme == .dark ? 0.22 : 0.14), in: Capsule())

            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(.secondary.opacity(0.75))
                .rotationEffect(.degrees(folder.isExpanded ? 90 : 0))
        }
        .padding(.horizontal, 8)
        .frame(height: isMinimal ? 28 : 26)
        .background {
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(chipFill(isDropInside: isDropInside))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(chipBorder(isDropInside: isDropInside), lineWidth: isDropInside ? 1.25 : 0.75)
        }
        .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture {
            guard model.renamingFolderID != folder.id else { return }
            hoverState.cancelImmediately()
            if NSEvent.modifierFlags.contains(.option) {
                isPopoverPresented = true
            } else {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                    model.toggleFolder(folder.id)
                }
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
            Button(BrowserLocalization.string("open_folder_popover")) {
                isPopoverPresented = true
            }
            Divider()
            FolderContextMenuContent(model: model, folder: folder) {
                draftName = folder.name
                model.renamingFolderID = folder.id
                isRenameFocused = true
            }
        }
    }

    private func chipFill(isDropInside: Bool) -> Color {
        if isDropInside { return tint.opacity(0.26) }
        if containsSelectedTab, !folder.isExpanded {
            return tint.opacity(colorScheme == .dark ? 0.22 : 0.14)
        }
        if isHovering {
            return tint.opacity(colorScheme == .dark ? 0.18 : 0.12)
        }
        return tint.opacity(colorScheme == .dark ? 0.12 : 0.075)
    }

    private func chipBorder(isDropInside: Bool) -> Color {
        if isDropInside { return tint.opacity(0.75) }
        if containsSelectedTab, !folder.isExpanded { return tint.opacity(0.45) }
        return tint.opacity(isHovering ? 0.30 : 0.18)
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
        ZStack(alignment: .topLeading) {
            if let indicator = reorderState.insertionIndicatorRect {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: indicator.width, height: indicator.height)
                    .shadow(color: Color.accentColor.opacity(0.45), radius: 4)
                    .offset(x: indicator.minX, y: indicator.minY)
                    .transition(.opacity)
            }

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
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(.primary.opacity(0.14), lineWidth: 0.75)
                        }
                        .shadow(color: .black.opacity(0.24), radius: 16, y: 8)
                        .scaleEffect(1.03)
                    } else if let folder = reorderState.anchorFolder {
                        let tint = HorizontalFolderTint.color(for: folder.id)
                        HStack(spacing: 5) {
                            Image(systemName: folder.symbolName)
                                .foregroundStyle(tint)
                            Text(model.displayName(for: folder))
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: frame.height)
                        .browserGlassSurface(cornerRadius: 9)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(tint.opacity(0.4), lineWidth: 0.75)
                        }
                        .shadow(color: .black.opacity(0.24), radius: 16, y: 8)
                        .scaleEffect(1.03)
                    }
                }
                .position(x: frame.midX, y: frame.midY)
            }
        }
        .allowsHitTesting(false)
        .zIndex(100)
    }
}
