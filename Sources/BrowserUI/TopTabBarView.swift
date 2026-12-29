@preconcurrency import AppKit
import BrowserCore
import SwiftUI

enum TopTabBarLayout {
    static let standardTabRowHeight: CGFloat = 40
    static let standardToolbarRowHeight: CGFloat = 38
    static let standardTotalHeight: CGFloat = standardTabRowHeight + standardToolbarRowHeight
    static let minimalTotalHeight: CGFloat = 46
    static let floatingInset: CGFloat = 8

    static func height(for style: HorizontalTabBarStyle) -> CGFloat {
        switch style {
        case .standard: standardTotalHeight
        case .minimal: minimalTotalHeight
        }
    }

    static func topRowHeight(for style: HorizontalTabBarStyle) -> CGFloat {
        switch style {
        case .standard: standardTabRowHeight
        case .minimal: minimalTotalHeight
        }
    }
}

struct TopTabBarView: View {
    let model: BrowserWindowModel
    let isFullScreen: Bool
    let availableUpdate: AvailableRelease?
    let updateDownloadState: BrowserUpdateDownloadState
    let onCancelUpdateDownload: () -> Void
    let onShowUpdateDetails: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var reorderState = HorizontalTabReorderState()
    @State private var hoverState = HorizontalTabHoverState()
    @State private var barWidth: CGFloat = 1000

    private var style: HorizontalTabBarStyle {
        model.horizontalTabBarStyle
    }

    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    var body: some View {
        Group {
            if model.topBarMode == .pinned {
                barBase
                    .background {
                        if !reduceTransparency {
                            surface.chromeFrostFill
                        }
                    }
                    .browserTintedGlass(tint: glassTint)
                    .background {
                        if isFullScreen, !reduceTransparency {
                            FullScreenPanelBackdropView()
                        }
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(.primary.opacity(colorScheme == .dark ? 0.14 : 0.10))
                            .frame(height: 0.5)
                    }
                    .contentShape(Rectangle())
            } else {
                barBase
                    .background {
                        if !reduceTransparency {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(surface.chromeFrostFill)
                        }
                    }
                    .browserGlassSurface(cornerRadius: 16)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.primary.opacity(colorScheme == .dark ? 0.14 : 0.09), lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 22, y: 8)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .overlay(alignment: .topLeading) {
            if !reorderState.isDragging,
               let hoveredID = hoverState.presentedTabID,
               let tab = model.tabs.first(where: { $0.id == hoveredID }),
               !hoverState.anchorFrame.isEmpty {
                HorizontalTabHoverCard(
                    tab: tab,
                    anchorFrame: hoverState.anchorFrame,
                    containerWidth: barWidth
                )
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                .zIndex(90)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hoverState.presentedTabID)
        .simultaneousGesture(tabReorderGesture)
    }

    private var glassTint: Color {
        model.isPrivate
            ? Color.purple.opacity(0.08)
            : Color.accentColor.opacity(0.035)
    }

    private var barBase: some View {
        barContent
            .coordinateSpace(name: HorizontalTabCoordinateSpace.name)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { barWidth = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newWidth in barWidth = newWidth }
                        .preference(
                            key: HorizontalTabBarWindowFramePreferenceKey.self,
                            value: proxy.frame(in: .global)
                        )
                        .overlay {
                            HorizontalTabMiddleClickMonitor { pointInView in
                                hoverState.cancelImmediately()
                                if let tabID = reorderState.tabID(at: pointInView) {
                                    model.closeTab(tabID)
                                }
                            }
                            .allowsHitTesting(false)
                        }
                }
            }
            .onPreferenceChange(HorizontalTabItemLayoutPreferenceKey.self) { layouts in
                reorderState.updateLayouts(layouts)
                if let hoveredID = hoverState.presentedTabID ?? hoverState.hoveredTabID,
                   let frame = layouts[.tab(hoveredID)]?.frame {
                    hoverState.updateFrame(for: hoveredID, frame: frame)
                }
            }
            .onPreferenceChange(HorizontalTabBarWindowFramePreferenceKey.self) { frame in
                reorderState.updateWindowFrame(frame)
            }
            .overlay(alignment: .topLeading) {
                HorizontalTabDragOverlayView(model: model, reorderState: reorderState)
            }
    }

    @ViewBuilder
    private var barContent: some View {
        switch style {
        case .standard:
            VStack(spacing: 0) {
                standardTabStripRow
                    .frame(height: TopTabBarLayout.standardTabRowHeight)
                    .background(surface.tabStripRailTint)
                standardNavigationToolbarRow
                    .frame(height: TopTabBarLayout.standardToolbarRowHeight)
            }
        case .minimal:
            minimalSingleRow
                .frame(height: TopTabBarLayout.minimalTotalHeight)
        }
    }

    private var leadingTrafficLightSpace: CGFloat {
        WindowTrafficLightLayout.horizontalLeadingInset(
            style: style,
            isFloating: model.topBarMode == .autoHide,
            isFullScreen: isFullScreen
        )
    }

    private var tabReorderGesture: some Gesture {
        DragGesture(
            minimumDistance: 5,
            coordinateSpace: .named(HorizontalTabCoordinateSpace.name)
        )
        .onChanged { value in
            hoverState.cancelImmediately()
            reorderState.dragFromTopBar(
                startLocation: value.startLocation,
                location: value.location,
                model: model
            )
        }
        .onEnded { _ in
            reorderState.finish(model: model)
        }
    }
}

private extension TopTabBarView {
    var standardTabStripRow: some View {
        HStack(spacing: 6) {
            WindowDragHandle()
                .frame(width: leadingTrafficLightSpace)

            TopSpaceSwitcherControl(model: model, showsLabel: true)

            if model.isPrivate {
                PrivateWindowCompactBadge()
            }

            HorizontalTabStrip(
                model: model,
                reorderState: reorderState,
                hoverState: hoverState,
                isMinimal: false
            )

            WindowDragHandle()
                .frame(minWidth: 12, maxWidth: 36)
                .layoutPriority(-1)

            AllTabsPopoverButton(model: model)
        }
        .padding(.trailing, 8)
    }

    var standardNavigationToolbarRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Button {
                    model.toggleTopBarMode()
                } label: {
                    Image(
                        systemName: model.topBarMode == .autoHide
                            ? "pin"
                            : "rectangle.topthird.inset.filled"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SidebarControlStyle())
                .help(
                    model.topBarMode == .autoHide
                        ? BrowserLocalization.string("pin_top_bar_shortcut")
                        : BrowserLocalization.string("hide_top_bar_shortcut")
                )
                .accessibilityLabel(
                    model.topBarMode == .autoHide
                        ? BrowserLocalization.string("pin_top_bar")
                        : BrowserLocalization.string("hide_top_bar")
                )

                BrowserNavigationButtons(model: model, buttonWidth: 28, buttonHeight: 28)
            }

            Spacer(minLength: 8)

            HorizontalOmniboxBar(model: model)
                .frame(maxWidth: 560)

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                if let mediaTab = model.sidebarMediaTab {
                    CompactMediaPill(model: model, tab: mediaTab, showsTitle: true)
                }

                if model.showsMemoryUsage {
                    MemoryUsageBadge(status: model.memoryStatus)
                }

                if let availableUpdate {
                    CompactUpdateButton(
                        release: availableUpdate,
                        downloadState: updateDownloadState,
                        onShowDetails: onShowUpdateDetails,
                        onCancelDownload: onCancelUpdateDownload
                    )
                }

                BrowserExtensionsMenu(model: model)
                DownloadsToolbarButton(model: model, buttonWidth: 28, buttonHeight: 28)
            }
        }
        .padding(.horizontal, 10)
    }

    var minimalSingleRow: some View {
        HStack(spacing: 5) {
            WindowDragHandle()
                .frame(width: leadingTrafficLightSpace)

            if model.topBarMode == .autoHide {
                Button {
                    model.toggleTopBarMode()
                } label: {
                    Image(systemName: "pin")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SidebarControlStyle())
                .help(BrowserLocalization.string("pin_top_bar_shortcut"))
                .accessibilityLabel(BrowserLocalization.string("pin_top_bar"))
            }

            BrowserNavigationButtons(
                model: model,
                buttonWidth: 24,
                buttonHeight: 28,
                showsReload: true
            )

            TopSpaceSwitcherControl(model: model, showsLabel: false)

            if model.isPrivate {
                PrivateWindowCompactBadge(iconOnly: true)
            }

            HorizontalTabStrip(
                model: model,
                reorderState: reorderState,
                hoverState: hoverState,
                isMinimal: true
            )

            WindowDragHandle()
                .frame(minWidth: 8, maxWidth: 24)
                .layoutPriority(-1)

            HStack(spacing: 2) {
                if let mediaTab = model.sidebarMediaTab {
                    CompactMediaPill(model: model, tab: mediaTab, showsTitle: false)
                }

                if model.showsMemoryUsage {
                    MemoryUsageBadge(status: model.memoryStatus)
                }

                if let availableUpdate {
                    CompactUpdateButton(
                        release: availableUpdate,
                        downloadState: updateDownloadState,
                        onShowDetails: onShowUpdateDetails,
                        onCancelDownload: onCancelUpdateDownload
                    )
                }

                AllTabsPopoverButton(model: model)
                BrowserExtensionsMenu(model: model)
                DownloadsToolbarButton(model: model, buttonWidth: 26, buttonHeight: 28)
            }
        }
        .padding(.trailing, 8)
    }
}

private struct HorizontalTabStrip: View {
    let model: BrowserWindowModel
    let reorderState: HorizontalTabReorderState
    let hoverState: HorizontalTabHoverState
    let isMinimal: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollOffset: CGFloat = 0
    @State private var contentWidth: CGFloat = 0
    @State private var viewportWidth: CGFloat = 0

    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    private var isOverflowing: Bool {
        contentWidth > viewportWidth + 2
    }

    private var showsLeadingFade: Bool {
        isOverflowing && scrollOffset > 3
    }

    private var showsTrailingFade: Bool {
        isOverflowing && (contentWidth - viewportWidth - scrollOffset) > 3
    }

    var body: some View {
        let pinned = model.pinnedTabs
        let rootItems = model.sidebarItems(in: nil)

        HStack(spacing: 4) {
            if !pinned.isEmpty {
                HStack(spacing: 3) {
                    ForEach(pinned) { tab in
                        HorizontalPinnedTabItem(
                            model: model,
                            tab: tab,
                            reorderState: reorderState,
                            hoverState: hoverState,
                            isMinimal: isMinimal
                        )
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                if !rootItems.isEmpty {
                    Capsule()
                        .fill(surface.dividerColor)
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)
                }
            }

            GeometryReader { stripGeo in
                let tabWidth = computedTabWidth(
                    availableWidth: max(0, stripGeo.size.width - 34),
                    itemCount: visibleTabSlots(in: rootItems)
                )

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(Array(rootItems.enumerated()), id: \.element.id) { index, item in
                                if index > 0 {
                                    tabDivider(
                                        between: rootItems[index - 1],
                                        and: item
                                    )
                                }

                                switch item {
                                case let .tab(tab):
                                    HorizontalRegularTabItem(
                                        model: model,
                                        tab: tab,
                                        reorderState: reorderState,
                                        hoverState: hoverState,
                                        isMinimal: isMinimal,
                                        width: tabWidth
                                    )
                                    .id(tab.id)
                                case let .folder(folder):
                                    if folder.isSplit {
                                        HorizontalSplitTabItem(
                                            model: model,
                                            folder: folder,
                                            reorderState: reorderState,
                                            hoverState: hoverState,
                                            isMinimal: isMinimal
                                        )
                                        .id(folder.id)
                                    } else {
                                        HorizontalFolderGroupView(
                                            model: model,
                                            folder: folder,
                                            reorderState: reorderState,
                                            hoverState: hoverState,
                                            isMinimal: isMinimal,
                                            tabWidth: tabWidth
                                        )
                                        .id(folder.id)
                                    }
                                }
                            }

                            if !isOverflowing {
                                newTabButton
                                    .padding(.leading, 2)
                            }
                        }
                        .padding(.horizontal, 2)
                        .frame(minHeight: stripGeo.size.height)
                    }
                    .onScrollGeometryChange(for: ScrollMetrics.self) { geo in
                        ScrollMetrics(
                            offsetX: geo.contentOffset.x,
                            contentWidth: geo.contentSize.width,
                            containerWidth: geo.containerSize.width
                        )
                    } action: { _, metrics in
                        scrollOffset = metrics.offsetX
                        contentWidth = metrics.contentWidth
                        viewportWidth = metrics.containerWidth
                    }
                    .mask {
                        HorizontalStripFadeMask(
                            fadeLeading: showsLeadingFade,
                            fadeTrailing: showsTrailingFade
                        )
                    }
                    .onChange(of: model.selectedTabID) { _, selectedID in
                        guard let selectedID else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            scrollProxy.scrollTo(selectedID, anchor: .center)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    HorizontalScrollWheelBridge()
                        .allowsHitTesting(false)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            model.newTab()
                        }
                }
            }

            if isOverflowing {
                newTabButton
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: model.tabs.map(\.id))
    }

    private var newTabButton: some View {
        Button {
            hoverState.cancelImmediately()
            model.newTab()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(SidebarControlStyle())
        .help(BrowserLocalization.string("new_tab"))
        .accessibilityLabel(BrowserLocalization.string("new_tab"))
    }

    private func tabDivider(between lhs: SidebarTreeItem, and rhs: SidebarTreeItem) -> some View {
        let visible = showsDivider(between: lhs, and: rhs)
        return Capsule()
            .fill(surface.dividerColor)
            .frame(width: 1, height: 14)
            .opacity(visible ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: visible)
    }

    private func showsDivider(between lhs: SidebarTreeItem, and rhs: SidebarTreeItem) -> Bool {
        guard case .tab = lhs, case .tab = rhs else {
            return false
        }
        return !isHighlightedOrGrouped(lhs) && !isHighlightedOrGrouped(rhs)
    }

    private func isHighlightedOrGrouped(_ item: SidebarTreeItem) -> Bool {
        switch item {
        case let .tab(tab):
            return tab.id == model.selectedTabID
                || tab.id == hoverState.hoveredTabID
                || model.selectedTabIDs.contains(tab.id)
                || reorderState.draggedTabIDs.contains(tab.id)
        case let .folder(folder):
            return folder.isExpanded
                || model.activeSplitFolderID == folder.id
                || reorderState.anchorFolder?.id == folder.id
        }
    }

    private func visibleTabSlots(in items: [SidebarTreeItem]) -> Int {
        var slots = 0
        for item in items {
            switch item {
            case .tab:
                slots += 1
            case let .folder(folder):
                if folder.isSplit {
                    slots += 2
                } else if folder.isExpanded {
                    slots += 1 + model.sidebarItems(in: folder.id).count
                } else {
                    slots += 1
                }
            }
        }
        return max(1, slots)
    }

    private func computedTabWidth(availableWidth: CGFloat, itemCount: Int) -> CGFloat {
        let minWidth: CGFloat = isMinimal ? 96 : 108
        let maxWidth: CGFloat = isMinimal ? 190 : 220
        let spacing = CGFloat(max(0, itemCount - 1)) * 5 + 8
        let raw = (availableWidth - spacing) / CGFloat(max(1, itemCount))
        return min(max(raw, minWidth), maxWidth)
    }

    private struct ScrollMetrics: Equatable {
        let offsetX: CGFloat
        let contentWidth: CGFloat
        let containerWidth: CGFloat
    }
}

private struct HorizontalStripFadeMask: View {
    let fadeLeading: Bool
    let fadeTrailing: Bool

    var body: some View {
        HStack(spacing: 0) {
            if fadeLeading {
                LinearGradient(
                    colors: [.clear, .black],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 10)
            }
            Rectangle().fill(.black)
            if fadeTrailing {
                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 14)
            }
        }
    }
}
