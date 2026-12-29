@preconcurrency import AppKit
import BrowserCore
import SwiftUI

enum TopTabBarLayout {
    static let standardTabRowHeight: CGFloat = 38
    static let standardToolbarRowHeight: CGFloat = 38
    static let standardTotalHeight: CGFloat = standardTabRowHeight + standardToolbarRowHeight
    static let minimalTotalHeight: CGFloat = 44
    static let floatingInset: CGFloat = 8
    static let trafficLightsLeadingInset: CGFloat = 78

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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var reorderState = HorizontalTabReorderState()

    private var style: HorizontalTabBarStyle {
        model.horizontalTabBarStyle
    }

    var body: some View {
        Group {
            if model.topBarMode == .pinned {
                barBase
                    .browserTintedGlass(tint: glassTint)
                    .background {
                        if isFullScreen, !reduceTransparency {
                            FullScreenPanelBackdropView()
                        }
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(.primary.opacity(0.09))
                            .frame(height: 0.5)
                    }
                    .contentShape(Rectangle())
            } else {
                barBase
                    .browserGlassSurface(cornerRadius: 16)
                    .shadow(color: .black.opacity(0.16), radius: 22, y: 8)
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .simultaneousGesture(tabReorderGesture)
    }

    private var glassTint: Color {
        model.isPrivate
            ? Color.purple.opacity(0.08)
            : Color.accentColor.opacity(0.05)
    }

    private var barBase: some View {
        barContent
            .coordinateSpace(name: HorizontalTabCoordinateSpace.name)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .preference(
                            key: HorizontalTabBarWindowFramePreferenceKey.self,
                            value: proxy.frame(in: .global)
                        )
                        .overlay {
                            HorizontalTabMiddleClickMonitor { pointInView in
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
                standardNavigationToolbarRow
                    .frame(height: TopTabBarLayout.standardToolbarRowHeight)
            }
        case .minimal:
            minimalSingleRow
                .frame(height: TopTabBarLayout.minimalTotalHeight)
        }
    }

    private var leadingTrafficLightSpace: CGFloat {
        isFullScreen ? 8 : TopTabBarLayout.trafficLightsLeadingInset
    }

    private var tabReorderGesture: some Gesture {
        DragGesture(
            minimumDistance: 5,
            coordinateSpace: .named(HorizontalTabCoordinateSpace.name)
        )
        .onChanged { value in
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
                isMinimal: false
            )

            WindowDragHandle()
                .frame(minWidth: 16, maxWidth: 44)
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
                isMinimal: true
            )

            WindowDragHandle()
                .frame(minWidth: 10, maxWidth: 28)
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
    let isMinimal: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                            isMinimal: isMinimal
                        )
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                if !rootItems.isEmpty {
                    Capsule()
                        .fill(.primary.opacity(0.14))
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)
                }
            }

            GeometryReader { stripGeo in
                let tabWidth = computedTabWidth(
                    availableWidth: stripGeo.size.width,
                    itemCount: visibleTabSlots(in: rootItems)
                )

                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(rootItems) { item in
                                switch item {
                                case let .tab(tab):
                                    HorizontalRegularTabItem(
                                        model: model,
                                        tab: tab,
                                        reorderState: reorderState,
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
                                            isMinimal: isMinimal
                                        )
                                        .id(folder.id)
                                    } else {
                                        HorizontalFolderGroupView(
                                            model: model,
                                            folder: folder,
                                            reorderState: reorderState,
                                            isMinimal: isMinimal,
                                            tabWidth: tabWidth
                                        )
                                        .id(folder.id)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                        .frame(minHeight: stripGeo.size.height)
                    }
                    .mask {
                        HorizontalStripFadeMask()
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
                HorizontalScrollWheelBridge()
                    .allowsHitTesting(false)
            }

            Button {
                model.newTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(SidebarControlStyle())
            .help(BrowserLocalization.string("new_tab"))
            .accessibilityLabel(BrowserLocalization.string("new_tab"))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.tabs.map(\.id))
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
        let minWidth: CGFloat = isMinimal ? 104 : 120
        let maxWidth: CGFloat = isMinimal ? 186 : 216
        let spacing = CGFloat(max(0, itemCount - 1)) * 4 + 4
        let raw = (availableWidth - spacing) / CGFloat(max(1, itemCount))
        return min(max(raw, minWidth), maxWidth)
    }
}

private struct HorizontalStripFadeMask: View {
    var body: some View {
        HStack(spacing: 0) {
            LinearGradient(
                colors: [.clear, .black],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 6)
            Rectangle().fill(.black)
            LinearGradient(
                colors: [.black, .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 10)
        }
    }
}
