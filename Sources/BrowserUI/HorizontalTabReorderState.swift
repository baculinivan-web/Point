import AppKit
import BrowserCore
import Observation
import SwiftUI

enum HorizontalTabCoordinateSpace {
    static let name = "horizontal-tab-reorder-space"
}

enum HorizontalTabDragVisual {
    case regular
    case pinned
    case folder
}

enum HorizontalTabLayoutKey: Hashable {
    case tab(TabID)
    case folder(TabFolderID)
}

enum HorizontalTabItemKind: Equatable {
    case regularTab
    case pinnedTab
    case folder
}

struct HorizontalTabItemLayout: Equatable {
    let key: HorizontalTabLayoutKey
    let kind: HorizontalTabItemKind
    let parentID: TabFolderID?
    var frame: CGRect = .zero
}

struct HorizontalTabReorderTarget: Equatable {
    let key: HorizontalTabLayoutKey
    let placement: SidebarDropPlacement
}

struct HorizontalTabItemLayoutPreferenceKey: PreferenceKey {
    static let defaultValue: [HorizontalTabLayoutKey: HorizontalTabItemLayout] = [:]

    static func reduce(
        value: inout [HorizontalTabLayoutKey: HorizontalTabItemLayout],
        nextValue: () -> [HorizontalTabLayoutKey: HorizontalTabItemLayout]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct HorizontalTabBarWindowFramePreferenceKey: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

struct HorizontalTabItemLayoutReader: View {
    let layout: HorizontalTabItemLayout

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(HorizontalTabCoordinateSpace.name))
            Color.clear.preference(
                key: HorizontalTabItemLayoutPreferenceKey.self,
                value: [layout.key: layoutWithFrame(frame)]
            )
        }
    }

    private func layoutWithFrame(_ frame: CGRect) -> HorizontalTabItemLayout {
        var result = layout
        result.frame = frame
        return result
    }
}

/// Manages hover preview card presentation with a crisp initial delay and
/// instant switching across neighboring tabs once visible.
@MainActor
@Observable
final class HorizontalTabHoverState {
    private(set) var presentedTabID: TabID?
    private(set) var anchorFrame: CGRect = .zero
    private(set) var hoveredTabID: TabID?

    @ObservationIgnored private var pendingTabID: TabID?
    @ObservationIgnored private var revealTask: Task<Void, Never>?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    func setHovering(
        _ isHovering: Bool,
        tabID: TabID,
        frame: CGRect?,
        isDragging: Bool
    ) {
        if isDragging {
            cancelImmediately()
            return
        }

        if isHovering {
            dismissTask?.cancel()
            dismissTask = nil
            hoveredTabID = tabID
            pendingTabID = tabID
            if let frame, !frame.isEmpty {
                anchorFrame = frame
            }

            if presentedTabID != nil {
                revealTask?.cancel()
                revealTask = nil
                presentedTabID = tabID
                return
            }

            revealTask?.cancel()
            revealTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(380))
                guard !Task.isCancelled, let self, self.pendingTabID == tabID else { return }
                self.presentedTabID = tabID
            }
        } else {
            if hoveredTabID == tabID {
                hoveredTabID = nil
            }
            if pendingTabID == tabID {
                pendingTabID = nil
                revealTask?.cancel()
                revealTask = nil
            }
            guard presentedTabID == tabID else { return }
            dismissTask?.cancel()
            dismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, let self, self.pendingTabID == nil else { return }
                self.presentedTabID = nil
            }
        }
    }

    func updateFrame(for tabID: TabID, frame: CGRect) {
        guard !frame.isEmpty, presentedTabID == tabID || pendingTabID == tabID else { return }
        anchorFrame = frame
    }

    func cancelImmediately() {
        revealTask?.cancel()
        revealTask = nil
        dismissTask?.cancel()
        dismissTask = nil
        pendingTabID = nil
        hoveredTabID = nil
        presentedTabID = nil
    }
}

@MainActor
@Observable
final class HorizontalTabReorderState {
    @ObservationIgnored private(set) var windowFrame = CGRect.zero
    private(set) var anchorTab: BrowserTab?
    private(set) var anchorFolder: TabFolder?
    private(set) var draggedTabIDs: Set<TabID> = []
    private(set) var sourceVisual: HorizontalTabDragVisual = .regular
    private(set) var isDetachingToNewWindow = false
    private(set) var insertionIndicatorRect: CGRect?

    @ObservationIgnored private var layouts: [HorizontalTabLayoutKey: HorizontalTabItemLayout] = [:]
    private var target: HorizontalTabReorderTarget?
    private var lastAppliedTarget: HorizontalTabReorderTarget?
    private var sourceFrame = CGRect.zero
    private var currentLocation = CGPoint.zero
    private var grabOffset = CGPoint.zero

    var isDragging: Bool {
        anchorTab != nil || anchorFolder != nil
    }

    var overlayFrame: CGRect? {
        guard isDragging, !sourceFrame.isEmpty else { return nil }
        let x = currentLocation.x - grabOffset.x
        let y: CGFloat
        if isDetachingToNewWindow || currentLocation.y > sourceFrame.maxY + 18 {
            y = currentLocation.y - grabOffset.y
        } else {
            y = sourceFrame.minY
        }
        return CGRect(x: x, y: y, width: sourceFrame.width, height: sourceFrame.height)
    }

    func frame(for key: HorizontalTabLayoutKey) -> CGRect? {
        layouts[key]?.frame
    }

    func placement(for key: HorizontalTabLayoutKey) -> SidebarDropPlacement? {
        guard isDragging, target?.key == key else { return nil }
        return target?.placement
    }

    func tabID(at pointInBar: CGPoint) -> TabID? {
        let hit = layouts.values.first { layout in
            if case .tab = layout.key {
                return layout.frame.contains(pointInBar)
            }
            return false
        }
        guard case let .tab(id) = hit?.key else { return nil }
        return id
    }

    func updateLayouts(_ layouts: [HorizontalTabLayoutKey: HorizontalTabItemLayout]) {
        guard layouts != self.layouts else { return }
        self.layouts = layouts
        guard isDragging else { return }
        let sourceKey = anchorTab.map { HorizontalTabLayoutKey.tab($0.id) }
            ?? anchorFolder.map { HorizontalTabLayoutKey.folder($0.id) }
        if let sourceKey,
           let currentFrame = layouts[sourceKey]?.frame,
           sourceFrame.isEmpty {
            sourceFrame = currentFrame
        }
    }

    func updateWindowFrame(_ frame: CGRect) {
        guard frame != windowFrame else { return }
        windowFrame = frame
    }

    func dragFromTopBar(
        startLocation: CGPoint,
        location: CGPoint,
        model: BrowserWindowModel
    ) {
        if !isDragging {
            let hovered = layouts.values.filter { $0.frame.contains(startLocation) }
            guard let layout = hovered.min(by: {
                abs($0.frame.midX - startLocation.x) < abs($1.frame.midX - startLocation.x)
            }) else { return }
            switch layout.key {
            case let .tab(id):
                guard let tab = model.tabs.first(where: { $0.id == id }) else { return }
                let ids = model.selectedTabIDs.contains(id) ? model.selectedTabIDs : [id]
                begin(
                    tab: tab,
                    ids: ids,
                    sourceVisual: layout.kind == .pinnedTab ? .pinned : .regular,
                    startLocation: startLocation,
                    model: model
                )
            case let .folder(id):
                guard let folder = model.folders.first(where: { $0.id == id }) else { return }
                begin(folder: folder, startLocation: startLocation, model: model)
            }
        }
        guard isDragging else { return }
        currentLocation = location

        if let anchorTab {
            if shouldDetachToNewWindow(at: location, model: model) {
                isDetachingToNewWindow = true
                insertionIndicatorRect = nil
                model.updateSplitDropSide(nil)
                target = nil
                lastAppliedTarget = nil
                return
            }
            isDetachingToNewWindow = false

            if let side = splitDropSide(at: location, for: anchorTab, model: model) {
                insertionIndicatorRect = nil
                model.updateSplitDropSide(side)
                target = nil
                lastAppliedTarget = nil
                return
            }
        }
        isDetachingToNewWindow = false
        model.updateSplitDropSide(nil)
        updateTarget(at: location, model: model)
    }

    func finish(model: BrowserWindowModel) {
        guard isDragging else { return }
        let side = model.splitDropSide
        let shouldDetach = isDetachingToNewWindow
        let movingIDs = draggedTabIDs
        let anchor = anchorTab
        model.finishDragReordering()

        if shouldDetach, !model.isPrivate, !movingIDs.isEmpty {
            if let anchor, !model.selectedTabIDs.contains(anchor.id) {
                model.selectTab(anchor.id)
            }
            model.transferSelectedTabsToNewWindow()
        } else if let side, let anchor {
            model.createSplit(with: anchor.id, placingOn: side)
        }

        anchorTab = nil
        anchorFolder = nil
        draggedTabIDs = []
        isDetachingToNewWindow = false
        insertionIndicatorRect = nil
        target = nil
        lastAppliedTarget = nil
        sourceFrame = .zero
        currentLocation = .zero
        grabOffset = .zero
    }

    private func begin(
        tab: BrowserTab,
        ids: Set<TabID>,
        sourceVisual: HorizontalTabDragVisual,
        startLocation: CGPoint,
        model: BrowserWindowModel
    ) {
        guard let frame = layouts[.tab(tab.id)]?.frame else { return }
        anchorTab = tab
        draggedTabIDs = ids
        self.sourceVisual = sourceVisual
        sourceFrame = frame
        currentLocation = startLocation
        grabOffset = CGPoint(
            x: min(max(startLocation.x - frame.minX, 0), frame.width),
            y: min(max(startLocation.y - frame.minY, 0), frame.height)
        )
        model.beginDraggingTabs(ids)
    }

    private func begin(
        folder: TabFolder,
        startLocation: CGPoint,
        model: BrowserWindowModel
    ) {
        guard let frame = layouts[.folder(folder.id)]?.frame else { return }
        anchorFolder = folder
        sourceVisual = .folder
        sourceFrame = frame
        currentLocation = startLocation
        grabOffset = CGPoint(
            x: min(max(startLocation.x - frame.minX, 0), frame.width),
            y: min(max(startLocation.y - frame.minY, 0), frame.height)
        )
        model.beginDraggingFolder(folder.id)
    }

    private func shouldDetachToNewWindow(
        at location: CGPoint,
        model: BrowserWindowModel
    ) -> Bool {
        guard !model.isPrivate, !windowFrame.isEmpty, !draggedTabIDs.isEmpty else {
            return false
        }
        let inWindow = CGPoint(
            x: location.x + windowFrame.minX,
            y: location.y + windowFrame.minY
        )
        let outsideAbove = inWindow.y < windowFrame.minY - 32
        let outsideSides = inWindow.x < windowFrame.minX - 40
            || inWindow.x > windowFrame.maxX + 40
        return outsideAbove || outsideSides
    }

    private func splitDropSide(
        at location: CGPoint,
        for anchorTab: BrowserTab,
        model: BrowserWindowModel
    ) -> SplitPaneSide? {
        guard draggedTabIDs.count == 1,
              !windowFrame.isEmpty,
              model.canCreateSplit(with: anchorTab.id)
        else { return nil }
        let inWindow = CGPoint(
            x: location.x + windowFrame.minX,
            y: location.y + windowFrame.minY
        )
        guard inWindow.y > windowFrame.maxY + 28 else { return nil }
        return model.splitDropSide(at: inWindow, excludingTopBar: windowFrame)
    }

    private func updateTarget(at location: CGPoint, model: BrowserWindowModel) {
        guard isDragging else { return }
        let candidates = layouts.values.filter { layout in
            guard !layout.frame.isEmpty else { return false }
            if case let .tab(id) = layout.key {
                if anchorFolder != nil, layout.kind == .pinnedTab { return false }
                return !draggedTabIDs.contains(id)
            }
            if case let .folder(id) = layout.key, id == anchorFolder?.id {
                return false
            }
            return true
        }
        guard let layout = candidates.min(by: {
            horizontalDistance(from: location.x, to: $0.frame)
                < horizontalDistance(from: location.x, to: $1.frame)
        }) else {
            insertionIndicatorRect = nil
            return
        }

        let placement = placement(at: location, over: layout)
        if placement == .inside {
            insertionIndicatorRect = nil
        } else {
            let indicatorX = placement == .before ? layout.frame.minX - 2 : layout.frame.maxX + 1
            insertionIndicatorRect = CGRect(
                x: indicatorX,
                y: layout.frame.minY + 4,
                width: 2.5,
                height: max(14, layout.frame.height - 8)
            )
        }

        let proposed = HorizontalTabReorderTarget(key: layout.key, placement: placement)
        guard proposed != lastAppliedTarget else { return }

        var didMove = false
        withAnimation(.snappy(duration: 0.16)) {
            if !draggedTabIDs.isEmpty {
                switch layout.key {
                case let .tab(id):
                    model.moveTabs(
                        draggedTabIDs,
                        relativeTo: id,
                        insertAfter: placement == .after,
                        persistChange: false
                    )
                case let .folder(id):
                    if placement == .inside {
                        model.moveTabs(draggedTabIDs, to: id, persistChange: false)
                    } else {
                        model.moveTabs(
                            draggedTabIDs,
                            relativeTo: id,
                            insertAfter: placement == .after,
                            persistChange: false
                        )
                    }
                }
                didMove = true
            } else if let folderID = anchorFolder?.id {
                switch layout.key {
                case let .tab(id):
                    didMove = model.moveFolder(
                        folderID,
                        relativeTo: id,
                        insertAfter: placement == .after,
                        persistChange: false
                    )
                case let .folder(id):
                    if placement == .inside {
                        didMove = model.moveFolder(folderID, inside: id, persistChange: false)
                    } else {
                        didMove = model.moveFolder(
                            folderID,
                            relativeTo: id,
                            insertAfter: placement == .after,
                            persistChange: false
                        )
                    }
                }
            }
        }
        if didMove {
            target = proposed
            lastAppliedTarget = proposed
        } else {
            target = nil
        }
    }

    private func placement(
        at location: CGPoint,
        over layout: HorizontalTabItemLayout
    ) -> SidebarDropPlacement {
        switch layout.kind {
        case .folder:
            let edge = layout.frame.width * 0.25
            let localX = location.x - layout.frame.minX
            if localX <= edge { return .before }
            if localX >= layout.frame.width - edge { return .after }
            return .inside
        case .pinnedTab, .regularTab:
            return location.x < layout.frame.midX ? .before : .after
        }
    }

    private func horizontalDistance(from x: CGFloat, to frame: CGRect) -> CGFloat {
        if x < frame.minX { return frame.minX - x }
        if x > frame.maxX { return x - frame.maxX }
        return 0
    }
}
