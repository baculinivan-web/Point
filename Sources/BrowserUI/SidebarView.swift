@preconcurrency import AppKit
import BrowserCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    let model: BrowserWindowModel
    let isFullScreen: Bool
    let width: CGFloat
    let availableUpdate: AvailableRelease?
    let updateDownloadState: BrowserUpdateDownloadState
    let onCancelUpdateDownload: () -> Void
    let onShowUpdateDetails: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var reorderState = SidebarReorderState()
    @State private var spaceSwipeTranslation: CGFloat = 0
    @State private var spaceSwipeCompletionTask: Task<Void, Never>?
    @State private var tabListScrollMetrics = VerticalScrollMetrics.zero

    private func pinnedColumns(for count: Int) -> [GridItem] {
        let columnCount = count.isMultiple(of: 3) ? 3 : 2
        return Array(
            repeating: GridItem(.flexible(), spacing: 7),
            count: columnCount
        )
    }

    private var isFloating: Bool {
        model.sidebarMode == .autoHide
    }

    private var showsOwnBackdrop: Bool {
        isFloating || !model.isGlassWindowFrameActive
    }

    var body: some View {
        let cornerRadius: CGFloat = isFloating ? 20 : 0

        sidebarBase
            .background {
                ZStack {
                    if isFullScreen, !reduceTransparency, !isFloating, !model.isGlassWindowFrameActive {
                        FullScreenPanelBackdropView()
                    }
                    Color.clear
                        .browserTintedGlass(
                            cornerRadius: cornerRadius,
                            tint: isFloating ? nil : Color.accentColor.opacity(0.05)
                        )
                }
                .opacity(showsOwnBackdrop ? 1 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(
                color: .black.opacity(isFloating ? 0.16 : 0),
                radius: isFloating ? 24 : 0,
                x: isFloating ? 6 : 0,
                y: isFloating ? 8 : 0
            )
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .simultaneousGesture(sidebarReorderGesture)
    }

    private var sidebarBase: some View {
        sidebarContent
            .coordinateSpace(name: SidebarCoordinateSpace.name)
            .background {
                GeometryReader { proxy in
                    ZStack {
                        Color.clear.preference(
                            key: SidebarWindowFramePreferenceKey.self,
                            value: proxy.frame(in: .global)
                        )
                        SpaceSwipeMonitor(
                            onChanged: updateSpaceSwipe,
                            onEnded: finishSpaceSwipe
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .allowsHitTesting(false)
                    }
                }
            }
            .onPreferenceChange(SidebarItemLayoutPreferenceKey.self) { layouts in
                reorderState.updateLayouts(layouts, model: model)
            }
            .onPreferenceChange(SidebarListBoundsPreferenceKey.self) { bounds in
                reorderState.updateListBounds(bounds)
            }
            .onPreferenceChange(SidebarWindowFramePreferenceKey.self) { frame in
                reorderState.updateWindowFrame(frame)
            }
            .overlay(alignment: .topLeading) {
                SidebarDragOverlayView(model: model, reorderState: reorderState)
            }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            SidebarNavigationHeader(model: model)
                .padding(.horizontal, 12)
                .padding(.top, isFullScreen ? 12 : 38)
                .padding(.bottom, 10)

            if model.isPrivate {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "eye.slash.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(BrowserLocalization.string("private_window"))
                            .fontWeight(.semibold)
                        Text(BrowserLocalization.string("private_window_info"))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            VStack(spacing: 0) {
                SidebarOmniboxButton(model: model)

                VStack(spacing: 0) {
                    let pinnedTabs = model.pinnedTabs
                    if !pinnedTabs.isEmpty {
                        LazyVGrid(columns: pinnedColumns(for: pinnedTabs.count), spacing: 8) {
                            ForEach(pinnedTabs) { tab in
                                PinnedTabCard(
                                    model: model,
                                    tab: tab,
                                    reorderState: reorderState
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 5)
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            FolderTree(
                                model: model,
                                reorderState: reorderState,
                                parentID: nil,
                                depth: 0
                            )

                            NewTabRow(model: model, reorderState: reorderState)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                    }
                    .onScrollGeometryChange(for: VerticalScrollMetrics.self) { geo in
                        VerticalScrollMetrics(
                            offsetY: geo.contentOffset.y,
                            contentHeight: geo.contentSize.height,
                            containerHeight: geo.containerSize.height
                        )
                    } action: { _, metrics in
                        tabListScrollMetrics = metrics
                    }
                    .mask {
                        SidebarScrollFadeMask(
                            fadeTop: tabListScrollMetrics.showsTopFade,
                            fadeBottom: tabListScrollMetrics.showsBottomFade
                        )
                    }
                    .frame(maxHeight: .infinity)
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: SidebarListBoundsPreferenceKey.self,
                            value: proxy.frame(in: .named(SidebarCoordinateSpace.name))
                        )
                    }
                }
                .contextMenu {
                    Button(BrowserLocalization.string("new_folder")) {
                        model.createFolder()
                    }
                    if model.selectedTabCount > 0 {
                        Button(BrowserLocalization.string("new_folder_from_selection")) {
                            model.createFolderFromSelection()
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.18),
                value: model.tabs.map(\.id)
            )
            .offset(x: -spaceSwipeTranslation)
            .opacity(spacePageOpacity)
            .clipped()

            if model.showsMemoryUsage {
                HStack {
                    Spacer()
                    MemoryUsageBadge(status: model.memoryStatus)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 11)
                .padding(.top, 6)
            }

            if !model.isPreviewTipDismissed {
                PreviewTipCard(onDismiss: model.dismissPreviewTip)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }

            SidebarMediaSection(model: model)

            SidebarSideAppsDock(model: model)
                .padding(.horizontal, 10)
                .padding(.top, 6)

            SpaceSwitcher(model: model)
                .padding(.horizontal, 10)
                .padding(.top, 7)
                .padding(.bottom, 10)

            if let availableUpdate {
                UpdateAvailableSidebarRow(
                    release: availableUpdate,
                    downloadState: updateDownloadState,
                    action: onShowUpdateDetails,
                    onCancelDownload: onCancelUpdateDownload
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .onDisappear {
            spaceSwipeCompletionTask?.cancel()
        }
    }

    private var spacePageWidth: CGFloat {
        width
    }

    private var spacePageOpacity: Double {
        1 - min(Double(abs(spaceSwipeTranslation) / spacePageWidth) * 0.16, 0.16)
    }

    private func updateSpaceSwipe(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        guard abs(deltaX) > abs(deltaY), deltaX != 0 else { return }
        spaceSwipeCompletionTask?.cancel()
        let direction = deltaX > 0 ? 1 : -1
        let resistance: CGFloat = model.canSwitchSpace(by: direction) ? 1 : 0.18
        let proposed = deltaX * 2.2 * resistance
        let limit = spacePageWidth * (model.canSwitchSpace(by: direction) ? 0.48 : 0.12)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            spaceSwipeTranslation = min(max(proposed, -limit), limit)
        }
    }

    private func finishSpaceSwipe(_ deltaX: CGFloat, _ deltaY: CGFloat) {
        let direction = deltaX > 0 ? 1 : -1
        guard abs(deltaX) >= 34,
              abs(deltaX) > abs(deltaY),
              model.canSwitchSpace(by: direction)
        else {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                spaceSwipeTranslation = 0
            }
            return
        }

        spaceSwipeCompletionTask?.cancel()
        spaceSwipeCompletionTask = Task { @MainActor in
            if reduceMotion {
                _ = model.switchSpace(by: direction)
                spaceSwipeTranslation = 0
                return
            }

            withAnimation(.easeOut(duration: 0.13)) {
                spaceSwipeTranslation = CGFloat(direction) * spacePageWidth
            }
            try? await Task.sleep(for: .milliseconds(130))
            guard !Task.isCancelled else { return }

            withAnimation(.snappy(duration: 0.22)) {
                _ = model.switchSpace(by: direction)
            }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                spaceSwipeTranslation = -CGFloat(direction) * spacePageWidth
            }
            withAnimation(.snappy(duration: 0.24)) {
                spaceSwipeTranslation = 0
            }
        }
    }

    private var sidebarReorderGesture: some Gesture {
        DragGesture(
            minimumDistance: 4,
            coordinateSpace: .named(SidebarCoordinateSpace.name)
        )
        .onChanged { value in
            reorderState.dragFromSidebar(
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

private struct UpdateAvailableSidebarRow: View {
    let release: AvailableRelease
    let downloadState: BrowserUpdateDownloadState
    let action: () -> Void
    let onCancelDownload: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: iconName)
                        .font(.system(size: 18, weight: .semibold))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(BrowserLocalization.string("update_available_sidebar"))
                            .font(.subheadline.weight(.semibold))
                        Text(statusText)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.82))
                        if case let .downloading(progress) = downloadState {
                            if let progress {
                                ProgressView(value: progress)
                                    .progressViewStyle(.linear)
                                    .tint(.white)
                            } else {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(.white)
                            }
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if case .downloading = downloadState {
                Button(action: onCancelDownload) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                        .frame(width: 28, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BrowserLocalization.string("cancel"))
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.trailing, 4)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
        .background(
            Color.blue.gradient,
            in: RoundedRectangle(cornerRadius: 13, style: .continuous)
        )
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityLabel(BrowserLocalization.string(
            "update_available_message",
            release.version.description
        ))
    }

    private var iconName: String {
        switch downloadState {
        case .idle: "arrow.down.circle.fill"
        case .downloading: "arrow.down.circle"
        case .ready: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var statusText: String {
        switch downloadState {
        case .idle:
            return release.version.description
        case let .downloading(progress):
            guard let progress else {
                return BrowserLocalization.string("update_downloading_title")
            }
            return BrowserLocalization.string(
                "update_downloading_percent",
                Int((progress * 100).rounded())
            )
        case .ready:
            return BrowserLocalization.string("update_ready_sidebar")
        case .failed:
            return BrowserLocalization.string("update_retry_sidebar")
        }
    }
}

private struct SidebarMediaPlayer: View {
    let model: BrowserWindowModel
    let tab: BrowserTab

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                model.selectTab(tab.id)
            } label: {
                HStack(spacing: 9) {
                    TabFavicon(tab: tab, size: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(tab.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if let domain = tab.domain {
                            Text(domain)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(BrowserLocalization.string("media_open_tab"))

            Button {
                model.toggleMediaPlayback(for: tab.id)
            } label: {
                Image(systemName: tab.mediaPlayback?.isPlaying == true
                    ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(SidebarControlStyle())
            .help(BrowserLocalization.string(tab.mediaPlayback?.isPlaying == true
                ? "media_pause" : "media_play"))
            .accessibilityLabel(BrowserLocalization.string(
                tab.mediaPlayback?.isPlaying == true ? "media_pause" : "media_play"
            ))

            if isHovering {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        model.dismissMediaPlayer(for: tab.id)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                }
                .buttonStyle(SidebarControlStyle())
                .help(BrowserLocalization.string("media_hide_player"))
                .accessibilityLabel(BrowserLocalization.string("media_hide_player"))
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .frame(height: 48)
        .browserInteractiveGlass(cornerRadius: 12)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovering)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(BrowserLocalization.string("media_open_tab")) {
                model.selectTab(tab.id)
            }
            Button(
                BrowserLocalization.string(
                    tab.mediaPlayback?.isPlaying == true ? "media_pause" : "media_play"
                )
            ) {
                model.toggleMediaPlayback(for: tab.id)
            }
            Divider()
            Button(BrowserLocalization.string("media_hide_player")) {
                model.dismissMediaPlayer(for: tab.id)
            }
        }
    }
}

private struct SpaceSwitcher: View {
    let model: BrowserWindowModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingSpaceID: TabSpaceID?
    @State private var draftName = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(model.sortedSpaces) { space in
                    spaceButton(space)
                }
            }
            .frame(minWidth: 0)
            .padding(.horizontal, 3)
        }
        .fixedSize(horizontal: true, vertical: false)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private func spaceButton(_ space: TabSpace) -> some View {
        let isReceivingBookmark = space.id == .bookmarks
            && model.bookmarkSaveAnimation != nil
        let button = Button {
            withAnimation(.snappy(duration: 0.22)) {
                model.selectSpace(space.id)
            }
        } label: {
            ZStack {
                if space.id == model.selectedSpaceID || isReceivingBookmark {
                    Image(systemName: space.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.primary.opacity(0.72))
                        .scaleEffect(isReceivingBookmark ? 1.22 : 1)
                        .transition(.scale(scale: 0.65).combined(with: .opacity))
                } else {
                    Circle()
                        .fill(.primary.opacity(0.2))
                        .frame(width: 7, height: 7)
                        .transition(.scale(scale: 0.65).combined(with: .opacity))
                }
            }
            .frame(width: 30, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarControlStyle())
        .animation(
            reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.16),
            value: model.bookmarkSaveAnimation?.id
        )
        .background {
            if space.id == .bookmarks {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: BookmarkSpaceFramePreferenceKey.self,
                        value: proxy.frame(in: .global)
                    )
                }
            }
        }
        .help(space.id == .bookmarks
            ? BrowserLocalization.string("bookmarks_space_help")
            : space.name)
        .accessibilityLabel(space.name)
        .contextMenu {
            if model.selectedTabCount > 0, space.id != model.selectedSpaceID {
                Button(BrowserLocalization.string("move_selected_to_space")) {
                    model.moveSelectedTabs(toSpace: space.id)
                }
                Divider()
            }
            Button(BrowserLocalization.string("new_space")) {
                let id = model.createSpace()
                beginEditing(id)
            }
            if space.id != .bookmarks {
                Divider()
                Button(BrowserLocalization.string("rename")) {
                    beginEditing(space.id)
                }
                Menu(BrowserLocalization.string("space_icon")) {
                    ForEach(SpaceSymbolOption.popular) { option in
                        Button {
                            model.setSpaceSymbol(option.symbolName, for: space.id)
                        } label: {
                            Label(option.title, systemImage: option.symbolName)
                        }
                    }
                }
            }
            if model.spaces.count > 1, space.id != .bookmarks {
                Divider()
                Button(BrowserLocalization.string("delete_space"), role: .destructive) {
                    model.deleteSpace(space.id)
                }
            }
        }
        .popover(isPresented: editingBinding(for: space.id), arrowEdge: .bottom) {
            SpaceEditor(
                model: model,
                space: space,
                draftName: $draftName,
                onDone: finishEditing
            )
        }

        button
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

    private func editingBinding(for id: TabSpaceID) -> Binding<Bool> {
        Binding(
            get: { editingSpaceID == id },
            set: { if !$0, editingSpaceID == id { editingSpaceID = nil } }
        )
    }
}

struct BookmarkSpaceFramePreferenceKey: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct SpaceEditor: View {
    let model: BrowserWindowModel
    let space: TabSpace
    @Binding var draftName: String
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(BrowserLocalization.string("space_name_placeholder"), text: $draftName)
                .textFieldStyle(.roundedBorder)
                .onSubmit(onDone)

            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(32), spacing: 7), count: 6),
                spacing: 7
            ) {
                ForEach(SpaceSymbolOption.popular) { option in
                    symbolButton(option)
                }
            }

            Button(BrowserLocalization.string("done"), action: onDone)
                .buttonStyle(.glassProminent)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(14)
        .frame(width: 248)
    }

    @ViewBuilder
    private func symbolButton(_ option: SpaceSymbolOption) -> some View {
        let button = Button {
            model.setSpaceSymbol(option.symbolName, for: space.id)
        } label: {
            Image(systemName: option.symbolName)
                .frame(width: 28, height: 28)
        }
        .help(option.title)

        if space.symbolName == option.symbolName {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
        }
    }
}

struct SpaceSymbolOption: Identifiable {
    let symbolName: String
    let title: String

    var id: String { symbolName }

    static let popular: [SpaceSymbolOption] = [
        .init(symbolName: "circle.grid.2x2.fill", title: "Grid"),
        .init(symbolName: "briefcase.fill", title: BrowserLocalization.string("work")),
        .init(symbolName: "house.fill", title: BrowserLocalization.string("personal")),
        .init(symbolName: "book.closed.fill", title: BrowserLocalization.string("reading")),
        .init(symbolName: "graduationcap.fill", title: BrowserLocalization.string("study")),
        .init(symbolName: "star.fill", title: BrowserLocalization.string("favorites")),
        .init(symbolName: "heart.fill", title: BrowserLocalization.string("personal")),
        .init(symbolName: "person.2.fill", title: BrowserLocalization.string("team")),
        .init(symbolName: "cart.fill", title: BrowserLocalization.string("shopping")),
        .init(symbolName: "airplane", title: BrowserLocalization.string("travel")),
        .init(symbolName: "gamecontroller.fill", title: BrowserLocalization.string("games")),
        .init(symbolName: "play.rectangle.fill", title: BrowserLocalization.string("video")),
        .init(symbolName: "terminal.fill", title: BrowserLocalization.string("development")),
        .init(symbolName: "paintpalette.fill", title: "Creative"),
        .init(symbolName: "music.note", title: "Music"),
        .init(symbolName: "leaf.fill", title: "Life"),
        .init(symbolName: "globe.europe.africa.fill", title: "World"),
        .init(symbolName: "sparkles", title: "Ideas")
    ]
}

private struct SpaceSwipeMonitor: NSViewRepresentable {
    let onChanged: @MainActor (CGFloat, CGFloat) -> Void
    let onEnded: @MainActor (CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> SpaceSwipeView {
        let view = SpaceSwipeView()
        view.onChanged = onChanged
        view.onEnded = onEnded
        return view
    }

    func updateNSView(_ view: SpaceSwipeView, context: Context) {
        view.onChanged = onChanged
        view.onEnded = onEnded
    }
}

@MainActor
private final class SpaceSwipeView: NSView {
    var onChanged: (@MainActor (CGFloat, CGFloat) -> Void)?
    var onEnded: (@MainActor (CGFloat, CGFloat) -> Void)?
    private var monitor: Any?
    private var accumulatedDelta = CGSize.zero
    private var isHorizontalScroll = false
    private var isConsumingMomentum = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            removeMonitor()
        } else if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: .scrollWheel
            ) { [weak self] event in
                self?.handle(event) ?? event
            }
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard event.window === window,
              bounds.contains(convert(event.locationInWindow, from: nil))
        else { return event }

        guard event.type == .scrollWheel,
              event.hasPreciseScrollingDeltas
        else { return event }

        if !event.momentumPhase.isEmpty {
            guard isConsumingMomentum else { return event }
            if event.momentumPhase.contains(.ended)
                || event.momentumPhase.contains(.cancelled) {
                isConsumingMomentum = false
            }
            return nil
        }

        if event.phase.contains(.began) {
            accumulatedDelta = .zero
            isHorizontalScroll = false
            isConsumingMomentum = false
        }

        let deviceDirection: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        accumulatedDelta.width += event.scrollingDeltaX * deviceDirection
        accumulatedDelta.height += event.scrollingDeltaY * deviceDirection

        if !isHorizontalScroll,
           abs(accumulatedDelta.width) >= 4,
           abs(accumulatedDelta.width) > abs(accumulatedDelta.height) * 1.25 {
            isHorizontalScroll = true
        }

        if isHorizontalScroll {
            onChanged?(accumulatedDelta.width, accumulatedDelta.height)
        }

        var result: NSEvent? = isHorizontalScroll ? nil : event
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            if isHorizontalScroll {
                if event.phase.contains(.cancelled) {
                    onEnded?(0, 0)
                } else {
                    onEnded?(accumulatedDelta.width, accumulatedDelta.height)
                }
                isConsumingMomentum = true
                result = nil
            }
            accumulatedDelta = .zero
            isHorizontalScroll = false
        }
        return result
    }

    private func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        accumulatedDelta = .zero
        isHorizontalScroll = false
        isConsumingMomentum = false
    }
}

private struct PreviewTipCard: View {
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "shift")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.tertiary, in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(BrowserLocalization.string("preview_tip_title"))
                    .font(.caption.weight(.semibold))
                Text(BrowserLocalization.string("preview_tip_message"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(BrowserLocalization.string("dismiss_preview_tip"))
            .accessibilityLabel(BrowserLocalization.string("dismiss_preview_tip"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(.primary.opacity(0.07), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
    }
}

struct MemoryUsageBadge: View {
    @Bindable var status: BrowserMemoryStatus

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "memorychip")
            Text(value)
                .monospacedDigit()
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .frame(height: 25)
        .browserGlassSurface(cornerRadius: 9)
        .help(status.isEstimated
            ? BrowserLocalization.string("browser_memory_usage_estimated_help")
            : BrowserLocalization.string("browser_memory_usage"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BrowserLocalization.string("browser_memory_usage"))
        .accessibilityValue(value)
    }

    private var value: String {
        guard status.bytes > 0 else { return "…" }
        let formatted = ByteCountFormatter.string(
            fromByteCount: Int64(clamping: status.bytes),
            countStyle: .memory
        )
        return status.isEstimated ? "≈\(formatted)" : formatted
    }
}

private enum SidebarCoordinateSpace {
    static let name = "sidebar-reorder-space"
}

private enum SidebarDragVisual {
    case regular
    case pinned
    case folder
}

private enum SidebarLayoutKey: Hashable {
    case tab(TabID)
    case folder(TabFolderID)
    case rootEnd
}

private enum SidebarItemKind: Equatable {
    case regularTab
    case pinnedTab
    case folder
    case rootEnd
}

private struct SidebarItemLayout: Equatable {
    let key: SidebarLayoutKey
    let kind: SidebarItemKind
    let parentID: TabFolderID?
    let depth: Int
    var frame: CGRect = .zero
}

private struct SidebarReorderTarget: Equatable {
    let key: SidebarLayoutKey
    let placement: SidebarDropPlacement
    let depth: Int
}

private struct SidebarItemLayoutPreferenceKey: PreferenceKey {
    static let defaultValue: [SidebarLayoutKey: SidebarItemLayout] = [:]

    static func reduce(
        value: inout [SidebarLayoutKey: SidebarItemLayout],
        nextValue: () -> [SidebarLayoutKey: SidebarItemLayout]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct SidebarListBoundsPreferenceKey: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

/// The sidebar's own frame in window coordinates, used to translate drag
/// locations out of the sidebar's coordinate space and onto the page area.
private struct SidebarWindowFramePreferenceKey: PreferenceKey {
    static let defaultValue = CGRect.zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

private struct SidebarItemLayoutReader: View {
    let layout: SidebarItemLayout

    var body: some View {
        GeometryReader { proxy in
            let frame = proxy.frame(in: .named(SidebarCoordinateSpace.name))
            Color.clear.preference(
                key: SidebarItemLayoutPreferenceKey.self,
                value: [layout.key: layoutWithFrame(frame)]
            )
        }
    }

    private func layoutWithFrame(_ frame: CGRect) -> SidebarItemLayout {
        var result = layout
        result.frame = frame
        return result
    }
}

@MainActor
@Observable
private final class SidebarReorderState {
    @ObservationIgnored private(set) var listBounds = CGRect.zero
    @ObservationIgnored private(set) var windowFrame = CGRect.zero
    private(set) var anchorTab: BrowserTab?
    private(set) var anchorFolder: TabFolder?
    private(set) var draggedTabIDs: Set<TabID> = []
    private(set) var sourceVisual: SidebarDragVisual = .regular

    @ObservationIgnored private var layouts: [SidebarLayoutKey: SidebarItemLayout] = [:]
    private var target: SidebarReorderTarget?
    private var lastAppliedTarget: SidebarReorderTarget?
    private var sourceFrame = CGRect.zero
    private var currentLocation = CGPoint.zero
    private var grabOffsetY: CGFloat = 0

    private var isDragging: Bool {
        anchorTab != nil || anchorFolder != nil
    }

    var overlayFrame: CGRect? {
        guard isDragging, !sourceFrame.isEmpty else { return nil }
        let bounds = listBounds.isEmpty ? sourceFrame.insetBy(dx: -300, dy: -300) : listBounds
        let height = sourceFrame.height
        let unclampedY = currentLocation.y - grabOffsetY
        let y = min(max(unclampedY, bounds.minY), max(bounds.minY, bounds.maxY - height))

        switch sourceVisual {
        case .pinned:
            let x = min(
                max(sourceFrame.minX, bounds.minX + 8),
                max(bounds.minX + 8, bounds.maxX - sourceFrame.width - 8)
            )
            return CGRect(x: x, y: y, width: sourceFrame.width, height: height)
        case .regular, .folder:
            let destinationFrame = target.flatMap { layouts[$0.key]?.frame }
            let baseFrame = destinationFrame ?? sourceFrame
            let extraIndent: CGFloat = target?.placement == .inside ? 15 : 0
            let x = min(baseFrame.minX + extraIndent, bounds.maxX - 44)
            let width = max(44, min(baseFrame.width - extraIndent, bounds.maxX - x - 8))
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }

    func placement(for key: SidebarLayoutKey) -> SidebarDropPlacement? {
        guard isDragging, target?.key == key else { return nil }
        return target?.placement
    }

    func updateLayouts(
        _ layouts: [SidebarLayoutKey: SidebarItemLayout],
        model: BrowserWindowModel
    ) {
        guard layouts != self.layouts else { return }
        self.layouts = layouts
        guard isDragging else { return }
        let sourceKey = anchorTab.map { SidebarLayoutKey.tab($0.id) }
            ?? anchorFolder.map { SidebarLayoutKey.folder($0.id) }
        if let sourceKey,
           let currentFrame = layouts[sourceKey]?.frame,
           sourceFrame.isEmpty {
            sourceFrame = currentFrame
        }
    }

    func updateListBounds(_ bounds: CGRect) {
        guard bounds != listBounds else { return }
        listBounds = bounds
    }

    func updateWindowFrame(_ frame: CGRect) {
        guard frame != windowFrame else { return }
        windowFrame = frame
    }

    func dragFromSidebar(
        startLocation: CGPoint,
        location: CGPoint,
        model: BrowserWindowModel
    ) {
        if !isDragging {
            let hoveredItems = layouts.values.filter { layout in
                layout.kind != .rootEnd && layout.frame.contains(startLocation)
            }
            guard let layout = hoveredItems.min(by: { lhs, rhs in
                abs(lhs.frame.midX - startLocation.x) < abs(rhs.frame.midX - startLocation.x)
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
            case .rootEnd:
                return
            }
        }
        guard isDragging else { return }
        currentLocation = location

        if let anchorTab,
           let side = splitDropSide(at: location, for: anchorTab, model: model) {
            model.updateSplitDropSide(side)
            target = nil
            lastAppliedTarget = nil
            return
        }
        model.updateSplitDropSide(nil)
        updateTarget(at: location, model: model)
    }

    func finish(model: BrowserWindowModel) {
        guard isDragging else { return }
        let side = model.splitDropSide
        model.finishDragReordering()
        if let side, let anchorTab {
            model.createSplit(with: anchorTab.id, placingOn: side)
        }
        self.anchorTab = nil
        anchorFolder = nil
        draggedTabIDs = []
        target = nil
        lastAppliedTarget = nil
        sourceFrame = .zero
        currentLocation = .zero
        grabOffsetY = 0
    }

    private func begin(
        tab: BrowserTab,
        ids: Set<TabID>,
        sourceVisual: SidebarDragVisual,
        startLocation: CGPoint,
        model: BrowserWindowModel
    ) {
        guard let frame = layouts[.tab(tab.id)]?.frame else { return }
        anchorTab = tab
        draggedTabIDs = ids
        self.sourceVisual = sourceVisual
        sourceFrame = frame
        currentLocation = startLocation
        grabOffsetY = min(max(startLocation.y - frame.minY, 0), frame.height)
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
        grabOffsetY = min(max(startLocation.y - frame.minY, 0), frame.height)
        model.beginDraggingFolder(folder.id)
    }

    /// Splitting is offered once a single dragged tab leaves the sidebar and hovers
    /// one half of the page area. `location` is in the sidebar's coordinate space.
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
        return model.splitDropSide(at: inWindow, excludingSidebar: windowFrame)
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
        guard let layout = closestLayout(to: location, in: candidates) else { return }
        let placement = placement(at: location, over: layout)
        let proposedTarget = SidebarReorderTarget(
            key: layout.key,
            placement: placement,
            depth: placement == .inside ? layout.depth + 1 : layout.depth
        )
        guard proposedTarget != lastAppliedTarget else { return }

        var didMove = false
        withAnimation(.snappy(duration: 0.14)) {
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
                case .rootEnd:
                    model.moveTabs(draggedTabIDs, to: nil, persistChange: false)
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
                        didMove = model.moveFolder(
                            folderID,
                            inside: id,
                            persistChange: false
                        )
                    } else {
                        didMove = model.moveFolder(
                            folderID,
                            relativeTo: id,
                            insertAfter: placement == .after,
                            persistChange: false
                        )
                    }
                case .rootEnd:
                    didMove = model.moveFolder(
                        folderID,
                        inside: nil,
                        persistChange: false
                    )
                }
            }
        }
        if didMove {
            target = proposedTarget
            lastAppliedTarget = proposedTarget
        } else {
            target = nil
        }
    }

    private func closestLayout(
        to location: CGPoint,
        in layouts: [SidebarItemLayout]
    ) -> SidebarItemLayout? {
        let rootEnd = layouts.first { $0.kind == .rootEnd }
        if let rootEnd, location.y >= rootEnd.frame.minY - 4 {
            return rootEnd
        }

        let directlyHovered = layouts.filter { layout in
            layout.frame.minY...layout.frame.maxY ~= location.y
        }
        if !directlyHovered.isEmpty {
            return directlyHovered.min { lhs, rhs in
                abs(lhs.frame.midX - location.x) < abs(rhs.frame.midX - location.x)
            }
        }

        return layouts
            .filter { $0.kind != .rootEnd }
            .min { lhs, rhs in
                verticalDistance(from: location.y, to: lhs.frame)
                    < verticalDistance(from: location.y, to: rhs.frame)
            }
    }

    private func placement(
        at location: CGPoint,
        over layout: SidebarItemLayout
    ) -> SidebarDropPlacement {
        switch layout.kind {
        case .folder:
            SidebarDropPlacement.overFolder(
                at: location.y - layout.frame.minY,
                height: layout.frame.height
            )
        case .pinnedTab:
            location.x < layout.frame.midX ? .before : .after
        case .regularTab:
            SidebarDropPlacement.besideItem(
                at: location.y - layout.frame.minY,
                height: layout.frame.height
            )
        case .rootEnd:
            .inside
        }
    }

    private func verticalDistance(from y: CGFloat, to frame: CGRect) -> CGFloat {
        if y < frame.minY { return frame.minY - y }
        if y > frame.maxY { return y - frame.maxY }
        return 0
    }
}

private struct PinnedTabCard: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: SidebarReorderState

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
        ZStack(alignment: .topTrailing) {
            Button {
                model.selectTab(
                    tab.id,
                    extendingSelection: NSEvent.modifierFlags.contains(.shift)
                )
            } label: {
                ZStack {
                    Color.clear
                        .browserInteractiveGlass(
                            cornerRadius: 12,
                            tint: isSelected
                                ? surface.activeGlassTint
                                : (isMultiSelected ? surface.multiSelectedTabFill : nil),
                            isClear: !isSelected
                        )

                    TabFavicon(tab: tab, size: 24)
                        .offset(y: isHovering && tab.domain != nil ? -7 : 0)

                    if tab.lifecycleState == .evicted {
                        EvictedTabIndicator()
                            .frame(
                                maxWidth: .infinity,
                                maxHeight: .infinity,
                                alignment: .topLeading
                            )
                            .padding(7)
                    }

                    if let domain = tab.domain {
                        Text(domain)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 5)
                            .opacity(isHovering ? 1 : 0)
                            .offset(y: isHovering ? 0 : 3)
                    }
                }
                .frame(height: 54)
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            if isHovering {
                Button {
                    model.closeTab(tab.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SidebarControlStyle(showsHover: false))
                .padding(2)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            .accessibilityLabel(BrowserLocalization.string(
                "close_named_tab",
                tab.displayTitle
            ))
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: isHovering)
        .onHover { isHovering = $0 }
        .opacity(reorderState.draggedTabIDs.contains(tab.id) ? 0 : 1)
        .background(itemLayoutReader)
        .overlay {
            SidebarDropIndicator(
                placement: reorderState.placement(for: .tab(tab.id)),
                cornerRadius: 12
            )
        }
        .contextMenu { pinnedContextMenu }
        .help(tab.lifecycleState == .evicted
            ? BrowserLocalization.string("tab_unloaded_help")
            : (tab.url?.absoluteString ?? tab.displayTitle))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(model.selectedTabIDs.contains(tab.id) ? .isSelected : [])
    }

    private var accessibilityLabel: String {
        [
            tab.displayTitle,
            tab.domain,
            tab.isPinned ? BrowserLocalization.string("pinned") : nil,
            tab.lifecycleState == .evicted
                ? BrowserLocalization.string("tab_unloaded")
                : nil,
            tab.isLoading ? BrowserLocalization.string("loading") : nil
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    @ViewBuilder
    private var pinnedContextMenu: some View {
        if model.selectedTabIDs.contains(tab.id), model.selectedTabCount > 1 {
            Button(BrowserLocalization.string("new_folder_from_selection")) {
                model.createFolderFromSelection()
            }
        } else {
            Button(BrowserLocalization.string("new_folder_with_tab")) {
                model.createFolder(containing: [tab.id])
            }
        }
        Menu(BrowserLocalization.string("move_to_folder")) {
            ForEach(sortedFolders.filter { !$0.isSplit }) { folder in
                Button(model.folderPath(folder.id)) {
                    model.moveTab(tab.id, to: folder.id)
                }
            }
        }
        if model.spaces.count > 1 {
            Menu(BrowserLocalization.string("move_to_space")) {
                ForEach(model.sortedSpaces.filter { $0.id != tab.spaceID }) { space in
                    Button {
                        model.moveTab(tab.id, toSpace: space.id)
                    } label: {
                        Label(space.name, systemImage: space.symbolName)
                    }
                }
            }
        }
        Button(BrowserLocalization.string("save_to_bookmarks")) {
            model.saveTabAsBookmark(tab.id)
        }
        .disabled(tab.url == nil || tab.spaceID == .bookmarks)
        if tab.lifecycleState == .suspended {
            Button(BrowserLocalization.string("wake_tab")) {
                model.wakeTab(tab.id)
            }
        } else {
            Button(BrowserLocalization.string("sleep_tab")) {
                model.sleepTab(tab.id)
            }
            .disabled(tab.id == model.selectedTabID || tab.lifecycleState != .liveBackground)
        }
        Divider()
        if !model.isPrivate {
            Button(BrowserLocalization.string("move_to_new_window")) {
                if !model.selectedTabIDs.contains(tab.id) {
                    model.selectTab(tab.id)
                }
                model.transferSelectedTabsToNewWindow()
            }
        }
        Button(BrowserLocalization.string("unpin")) { model.setPinned(false, for: tab.id) }
        Button(BrowserLocalization.string("close")) { model.closeTab(tab.id) }
    }

    private var sortedFolders: [TabFolder] {
        model.currentSpaceFolders.sorted { model.folderPath($0.id) < model.folderPath($1.id) }
    }

    private var itemLayoutReader: some View {
        SidebarItemLayoutReader(
            layout: SidebarItemLayout(
                key: .tab(tab.id),
                kind: .pinnedTab,
                parentID: nil,
                depth: 0
            )
        )
    }
}

private struct TabRow: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let reorderState: SidebarReorderState
    let depth: Int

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
        HStack(spacing: 0) {
            Button {
                model.selectTab(
                    tab.id,
                    extendingSelection: NSEvent.modifierFlags.contains(.shift)
                )
            } label: { rowLabel }
            .buttonStyle(SidebarControlStyle(showsHover: false))
            trailingControl
                .padding(.trailing, showsCloseButton ? 3 : 0)
        }
        .background { selectionBackground }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isHovering)
        .onHover { isHovering = $0 }
        .opacity(reorderState.draggedTabIDs.contains(tab.id) ? 0 : 1)
        .background(itemLayoutReader)
        .overlay {
            SidebarDropIndicator(
                placement: reorderState.placement(for: .tab(tab.id)),
                cornerRadius: 9
            )
        }
        .contextMenu { tabContextMenu }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(model.selectedTabIDs.contains(tab.id) ? .isSelected : [])
    }

    private var rowLabel: some View {
        HStack(spacing: 9) {
            TabFavicon(tab: tab, size: 22)
            tabTitle
            Spacer(minLength: 4)
            if tab.lifecycleState == .evicted {
                EvictedTabIndicator()
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 36)
        .contentShape(Rectangle())
    }

    private var tabTitle: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tab.displayTitle)
                .fontWeight(isSelected ? .medium : .regular)
                .foregroundStyle(
                    isSelected
                        ? Color.primary
                        : (tab.lifecycleState == .evicted ? Color.primary.opacity(0.60) : Color.primary.opacity(0.86))
                )
                .lineLimit(1)
            if let domain = tab.domain, isHovering {
                Text(domain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private var trailingControl: some View {
        if showsCloseButton {
            Button {
                model.closeTab(tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SidebarControlStyle(showsHover: false))
            .help(closeAccessibilityLabel)
            .accessibilityLabel(closeAccessibilityLabel)
        }
    }

    @ViewBuilder
    private var selectionBackground: some View {
        if isSelected {
            Color.clear
                .browserInteractiveGlass(
                    cornerRadius: 10,
                    tint: surface.activeGlassTint
                )
        } else if isMultiSelected {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(surface.multiSelectedTabFill)
        } else if isHovering {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(surface.hoveredTabFill)
        }
    }

    @ViewBuilder
    private var tabContextMenu: some View {
        if model.selectedTabIDs.contains(tab.id), model.selectedTabCount > 1 {
            Button(BrowserLocalization.string("new_folder_from_selection")) {
                model.createFolderFromSelection()
            }
        } else {
            Button(BrowserLocalization.string("new_folder_with_tab")) {
                model.createFolder(containing: [tab.id])
            }
        }
        Menu(BrowserLocalization.string("move_to_folder")) {
            Button(BrowserLocalization.string("no_folder")) { model.moveTab(tab.id, to: nil) }
            Divider()
            ForEach(sortedFolders.filter { !$0.isSplit }) { folder in
                Button(model.folderPath(folder.id)) {
                    model.moveTab(tab.id, to: folder.id)
                }
            }
        }
        if model.spaces.count > 1 {
            Menu(BrowserLocalization.string("move_to_space")) {
                ForEach(model.sortedSpaces.filter { $0.id != tab.spaceID }) { space in
                    Button {
                        model.moveTab(tab.id, toSpace: space.id)
                    } label: {
                        Label(space.name, systemImage: space.symbolName)
                    }
                }
            }
        }
        Button(BrowserLocalization.string("save_to_bookmarks")) {
            model.saveTabAsBookmark(tab.id)
        }
        .disabled(tab.url == nil || tab.spaceID == .bookmarks)
        if tab.lifecycleState == .suspended {
            Button(BrowserLocalization.string("wake_tab")) {
                model.wakeTab(tab.id)
            }
        } else {
            Button(BrowserLocalization.string("sleep_tab")) {
                model.sleepTab(tab.id)
            }
            .disabled(tab.id == model.selectedTabID || tab.lifecycleState != .liveBackground)
        }
        Divider()
        if !model.isPrivate {
            Button(BrowserLocalization.string("move_to_new_window")) {
                if !model.selectedTabIDs.contains(tab.id) {
                    model.selectTab(tab.id)
                }
                model.transferSelectedTabsToNewWindow()
            }
        }
        Button(tab.isPinned
            ? BrowserLocalization.string("unpin")
            : BrowserLocalization.string("pin")) {
            model.setPinned(!tab.isPinned, for: tab.id)
        }
        Button(BrowserLocalization.string("close")) { model.closeTab(tab.id) }
    }

    private var accessibilityLabel: String {
        [
            tab.displayTitle,
            tab.domain,
            tab.isPinned ? BrowserLocalization.string("pinned") : nil,
            tab.lifecycleState == .evicted
                ? BrowserLocalization.string("tab_unloaded")
                : nil,
            tab.isLoading ? BrowserLocalization.string("loading") : nil
        ]
        .compactMap { $0 }
        .joined(separator: ", ")
    }

    private var showsCloseButton: Bool {
        isHovering || model.selectedTabID == tab.id
    }

    private var closeAccessibilityLabel: String {
        BrowserLocalization.string("close_named_tab", tab.displayTitle)
    }

    private var sortedFolders: [TabFolder] {
        model.currentSpaceFolders.sorted { model.folderPath($0.id) < model.folderPath($1.id) }
    }

    private var itemLayoutReader: some View {
        SidebarItemLayoutReader(
            layout: SidebarItemLayout(
                key: .tab(tab.id),
                kind: .regularTab,
                parentID: tab.folderID,
                depth: depth
            )
        )
    }
}

private struct FolderTree: View {
    let model: BrowserWindowModel
    let reorderState: SidebarReorderState
    let parentID: TabFolderID?
    let depth: Int
    var visibleItemCount: Int? = nil

    var body: some View {
        let items = model.sidebarItems(in: parentID)
        let displayedItems = Array(items.prefix(min(visibleItemCount ?? items.count, items.count)))
        ForEach(Array(displayedItems.enumerated()), id: \.element.id) { _, item in
            switch item {
            case let .tab(tab):
                TabRow(
                    model: model,
                    tab: tab,
                    reorderState: reorderState,
                    depth: depth
                )
                    .padding(.leading, CGFloat(depth) * 15)
                    .transition(.staggeredListItem)
            case let .folder(folder):
                FolderRow(
                    model: model,
                    folder: folder,
                    reorderState: reorderState,
                    depth: depth
                )
                    .transition(.staggeredListItem)
            }
        }
    }
}

extension AnyTransition {
    /// Used where a list reveals its rows one after another.
    static var staggeredListItem: AnyTransition {
        .asymmetric(
            insertion: .opacity
                .combined(with: .offset(y: -6))
                .combined(with: .scale(scale: 0.975, anchor: .top)),
            removal: .opacity
                .combined(with: .offset(y: -3))
                .combined(with: .scale(scale: 0.99, anchor: .top))
        )
    }
}

private struct FolderRow: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let reorderState: SidebarReorderState
    let depth: Int

    @State private var draftName = ""
    @FocusState private var isRenameFocused: Bool
    @State private var dropPlacement: SidebarDropPlacement?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsChildren = false
    @State private var visibleChildCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(folder.isExpanded ? 90 : 0))
                    .frame(width: 13, height: 22)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.72),
                        value: folder.isExpanded
                    )

                Image(systemName: folder.symbolName)
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
                    .scaleEffect(folder.isExpanded ? 1.06 : 1)
                    .animation(
                        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.68),
                        value: folder.isExpanded
                    )

                if !folder.isSplit, model.renamingFolderID == folder.id {
                    TextField(
                        BrowserLocalization.string("folder_name_placeholder"),
                        text: $draftName
                    )
                        .textFieldStyle(.plain)
                        .font(.callout.weight(.medium))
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
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text("\(model.tabCount(in: folder.id))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(.quaternary, in: Capsule())
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 7)
            .frame(minHeight: 34)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        (reorderState.placement(for: .folder(folder.id)) ?? dropPlacement) == .inside
                            ? Color.accentColor.opacity(0.16)
                            : Color.primary.opacity(0.035)
                    )
            }
            .overlay {
                SidebarDropIndicator(
                    placement: reorderState.placement(for: .folder(folder.id)) ?? dropPlacement,
                    cornerRadius: 9
                )
            }
            .opacity(reorderState.anchorFolder?.id == folder.id ? 0 : 1)
            .background {
                SidebarItemLayoutReader(
                    layout: SidebarItemLayout(
                        key: .folder(folder.id),
                        kind: .folder,
                        parentID: folder.parentID,
                        depth: depth
                    )
                )
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard model.renamingFolderID != folder.id else { return }
                model.toggleFolder(folder.id)
            }
            .onDrop(
                of: [.browserSidebarItem],
                delegate: FolderLiveDropDelegate(
                    model: model,
                    targetID: folder.id,
                    targetHeight: 34,
                    placement: $dropPlacement
                )
            )
            .contextMenu {
                if !folder.isSplit {
                    Button(BrowserLocalization.string("rename")) {
                        beginRenaming()
                    }
                    Menu(BrowserLocalization.string("folder_icon")) {
                        ForEach(FolderSymbolOption.popular) { option in
                            Button {
                                model.setFolderSymbol(option.symbolName, for: folder.id)
                            } label: {
                                Label(option.title, systemImage: option.symbolName)
                            }
                        }
                    }
                }
                if !folder.isSplit {
                    Button(BrowserLocalization.string("new_nested_folder")) {
                        model.createFolder(inside: folder.id)
                    }
                }
                if model.selectedTabCount > 0, !folder.isSplit {
                    Button(BrowserLocalization.string("move_selected_here")) {
                        model.moveSelectedTabs(to: folder.id)
                    }
                }
                Menu(BrowserLocalization.string("move_folder")) {
                    Button(BrowserLocalization.string("move_to_top_level")) {
                        model.moveFolder(folder.id, inside: nil)
                    }
                    Divider()
                    ForEach(
                        model.folders
                            .filter { model.canMoveFolder(folder.id, inside: $0.id) }
                            .sorted { model.folderPath($0.id) < model.folderPath($1.id) }
                    ) { destination in
                        Button(model.folderPath(destination.id)) {
                            model.moveFolder(folder.id, inside: destination.id)
                        }
                    }
                }
                if model.spaces.count > 1 {
                    Menu(BrowserLocalization.string("move_to_space")) {
                        ForEach(model.sortedSpaces.filter { $0.id != folder.spaceID }) { space in
                            Button {
                                model.moveFolder(folder.id, toSpace: space.id)
                            } label: {
                                Label(space.name, systemImage: space.symbolName)
                            }
                        }
                    }
                }
                Divider()
                Button(BrowserLocalization.string("delete_folder"), role: .destructive) {
                    model.deleteFolder(folder.id)
                }
                Button(BrowserLocalization.string("delete_folder_contents"), role: .destructive) {
                    model.deleteFolderWithContents(folder.id)
                }
            }

            if showsChildren {
                FolderTree(
                    model: model,
                    reorderState: reorderState,
                    parentID: folder.id,
                    depth: depth + 1,
                    visibleItemCount: visibleChildCount
                )
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 1)
                            .padding(.leading, 13)
                    }
                    .transition(.opacity)
            }
        }
        .padding(.leading, CGFloat(depth) * 15)
        .onAppear {
            showsChildren = folder.isExpanded
            visibleChildCount = folder.isExpanded ? childCount : 0
        }
        .onChange(of: folder.isExpanded) { _, isExpanded in
            animateChildren(expanding: isExpanded)
        }
        .onChange(of: childCount) { _, count in
            guard folder.isExpanded, showsChildren else { return }
            visibleChildCount = count
        }
    }

    private func beginRenaming() {
        draftName = folder.name
        model.renamingFolderID = folder.id
        isRenameFocused = true
    }

    private func finishRenaming() {
        model.renameFolder(folder.id, to: draftName)
        isRenameFocused = false
    }

    private func cancelRenaming() {
        model.renamingFolderID = nil
        isRenameFocused = false
    }

    private var childCount: Int {
        model.sidebarItems(in: folder.id).count
    }

    private func animateChildren(expanding: Bool) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            showsChildren = expanding
            visibleChildCount = expanding ? childCount : 0
        }
    }

}

struct FolderSymbolOption: Identifiable {
    let symbolName: String
    let title: String

    var id: String { symbolName }

    static let popular: [FolderSymbolOption] = [
        FolderSymbolOption(symbolName: "folder.fill", title: BrowserLocalization.string("folder")),
        FolderSymbolOption(symbolName: "briefcase.fill", title: BrowserLocalization.string("work")),
        FolderSymbolOption(symbolName: "book.closed.fill", title: BrowserLocalization.string("reading")),
        FolderSymbolOption(symbolName: "graduationcap.fill", title: BrowserLocalization.string("study")),
        FolderSymbolOption(symbolName: "star.fill", title: BrowserLocalization.string("favorites")),
        FolderSymbolOption(symbolName: "heart.fill", title: BrowserLocalization.string("personal")),
        FolderSymbolOption(symbolName: "person.2.fill", title: BrowserLocalization.string("team")),
        FolderSymbolOption(symbolName: "cart.fill", title: BrowserLocalization.string("shopping")),
        FolderSymbolOption(symbolName: "airplane", title: BrowserLocalization.string("travel")),
        FolderSymbolOption(symbolName: "gamecontroller.fill", title: BrowserLocalization.string("games")),
        FolderSymbolOption(symbolName: "play.rectangle.fill", title: BrowserLocalization.string("video")),
        FolderSymbolOption(symbolName: "terminal.fill", title: BrowserLocalization.string("development")),
        FolderSymbolOption(symbolName: "doc.text.fill", title: BrowserLocalization.string("documents")),
        FolderSymbolOption(symbolName: "tray.full.fill", title: BrowserLocalization.string("archive"))
    ]
}

private enum SidebarDragPayload {
    case folder(TabFolderID)

    var rawValue: String {
        switch self {
        case let .folder(id):
            "folder:" + id.rawValue.uuidString
        }
    }
}

private extension UTType {
    static let browserSidebarItem = UTType(
        exportedAs: "com.browser.sidebar-item"
    )
}

private extension NSItemProvider {
    static func sidebarItem(_ payload: SidebarDragPayload) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(payload.rawValue.utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.browserSidebarItem.identifier,
            visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }
}

enum SidebarDropPlacement: Equatable {
    case before
    case inside
    case after

    static func besideItem(at y: CGFloat, height: CGFloat) -> Self {
        y < height / 2 ? .before : .after
    }

    static func overFolder(at y: CGFloat, height: CGFloat) -> Self {
        let edge = height * 0.25
        if y <= edge { return .before }
        if y >= height - edge { return .after }
        return .inside
    }
}

private struct SidebarDropIndicator: View {
    let placement: SidebarDropPlacement?
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if placement == .inside {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.accentColor.opacity(0.5), lineWidth: 1)
                    .background(
                        Color.accentColor.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: placement)
    }
}

private struct FolderLiveDropDelegate: DropDelegate {
    let model: BrowserWindowModel
    let targetID: TabFolderID
    let targetHeight: CGFloat
    let placement: Binding<SidebarDropPlacement?>

    func dropEntered(info: DropInfo) {
        updateTarget(for: info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateTarget(for: info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        Task { @MainActor in
            placement.wrappedValue = nil
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        Task { @MainActor in
            placement.wrappedValue = nil
            model.finishDragReordering()
        }
        return true
    }

    private func updateTarget(for info: DropInfo) {
        let proposedPlacement = SidebarDropPlacement.overFolder(
            at: info.location.y,
            height: targetHeight
        )
        Task { @MainActor in
            guard placement.wrappedValue != proposedPlacement else { return }
            if !model.draggingTabIDs.isEmpty {
                placement.wrappedValue = proposedPlacement
                withAnimation(.snappy(duration: 0.12)) {
                    if proposedPlacement == .inside {
                        model.moveTabs(
                            model.draggingTabIDs,
                            to: targetID,
                            persistChange: false
                        )
                    } else {
                        model.moveTabs(
                            model.draggingTabIDs,
                            relativeTo: targetID,
                            insertAfter: proposedPlacement == .after,
                            persistChange: false
                        )
                    }
                }
            } else if let draggingFolderID = model.draggingFolderID,
                      draggingFolderID != targetID {
                guard proposedPlacement != .inside
                        || model.canMoveFolder(draggingFolderID, inside: targetID)
                else {
                    placement.wrappedValue = nil
                    return
                }
                placement.wrappedValue = proposedPlacement
                if proposedPlacement == .inside {
                    model.moveFolder(draggingFolderID, inside: targetID)
                } else {
                    withAnimation(.snappy(duration: 0.12)) {
                        _ = model.moveFolder(
                            draggingFolderID,
                            relativeTo: targetID,
                            insertAfter: proposedPlacement == .after,
                            persistChange: false
                        )
                    }
                }
            } else {
                placement.wrappedValue = nil
            }
        }
    }
}

private struct RootAppendDropDelegate: DropDelegate {
    let model: BrowserWindowModel
    let isTargeted: Binding<Bool>

    func dropEntered(info: DropInfo) {
        Task { @MainActor in
            isTargeted.wrappedValue = true
            if !model.draggingTabIDs.isEmpty {
                withAnimation(.snappy(duration: 0.12)) {
                    model.moveTabs(model.draggingTabIDs, to: nil, persistChange: false)
                }
            } else if let folderID = model.draggingFolderID {
                model.moveFolder(folderID, inside: nil)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        Task { @MainActor in isTargeted.wrappedValue = false }
    }

    func performDrop(info: DropInfo) -> Bool {
        Task { @MainActor in
            isTargeted.wrappedValue = false
            model.finishDragReordering()
        }
        return true
    }
}

private struct FloatingTabRow: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let count: Int

    var body: some View {
        HStack(spacing: 9) {
            TabFavicon(tab: tab, size: 22)
            Text(tab.displayTitle)
                .lineLimit(1)
            Spacer(minLength: 4)
            if count > 1 {
                Text("\(count)")
                    .font(.caption2.bold().monospacedDigit())
                    .padding(.horizontal, 6)
                    .frame(height: 18)
                    .background(.quaternary, in: Capsule())
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background {
            if model.selectedTabIDs.contains(tab.id) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        model.selectedTabID == tab.id
                            ? Color.primary.opacity(0.11)
                            : Color.accentColor.opacity(0.13)
                    )
            }
        }
    }
}

private struct FloatingPinnedTabCard: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    let count: Int

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    model.selectedTabIDs.contains(tab.id)
                        ? Color.primary.opacity(0.12)
                        : Color.primary.opacity(0.055)
                )

            TabFavicon(tab: tab, size: 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if count > 1 {
                Text("\(count)")
                    .font(.caption2.bold().monospacedDigit())
                    .padding(.horizontal, 5)
                    .frame(height: 17)
                    .background(.regularMaterial, in: Capsule())
                    .padding(5)
            }
        }
    }
}

private struct FolderDragPreview: View {
    let title: String
    let symbolName: String

    var body: some View {
        Label(title, systemImage: symbolName)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .frame(height: 38)
            .frame(maxWidth: 220)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }
}

private struct NewTabRow: View {
    let model: BrowserWindowModel
    let reorderState: SidebarReorderState

    @State private var isHovering = false
    @State private var isDropTargeted = false

    var body: some View {
        let isReorderTargeted = reorderState.placement(for: .rootEnd) != nil
        let showsDropTarget = isDropTargeted || isReorderTargeted
        Button {
            model.newTab()
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(.quaternary)
                    Image(systemName: showsDropTarget ? "arrow.down" : "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 22, height: 22)

                Text(showsDropTarget
                    ? BrowserLocalization.string("move_to_top_level")
                    : BrowserLocalization.string("new_tab"))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if !showsDropTarget {
                    Text("⌘T")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
            .background {
                if showsDropTarget {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.accentColor.opacity(0.45), lineWidth: 1)
                        }
                } else if isHovering {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(.primary.opacity(0.055))
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .background {
            SidebarItemLayoutReader(
                layout: SidebarItemLayout(
                    key: .rootEnd,
                    kind: .rootEnd,
                    parentID: nil,
                    depth: 0
                )
            )
        }
        .onDrop(
            of: [.browserSidebarItem],
            delegate: RootAppendDropDelegate(
                model: model,
                isTargeted: $isDropTargeted
            )
        )
        .accessibilityLabel(BrowserLocalization.string("new_tab"))
    }
}

struct TabFavicon: View {
    let tab: BrowserTab
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(.quaternary)
            if tab.isSettings {
                Image(systemName: "gearshape")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.secondary)
            } else if tab.lifecycleState == .crashed {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.orange)
            } else if let favicon = tab.favicon {
                FaviconArtwork(image: favicon)
                    .padding(size * 0.14)
            } else {
                Image(systemName: "globe")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct EvictedTabIndicator: View {
    var body: some View {
        Image(systemName: "moon.fill")
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(.tertiary)
            .frame(width: 16, height: 16)
            .help(BrowserLocalization.string("tab_unloaded_help"))
            .accessibilityLabel(BrowserLocalization.string("tab_unloaded"))
    }
}

private struct SidebarOmniboxButton: View {
    let model: BrowserWindowModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlActiveState) private var controlActiveState
    @State private var isHovering = false

    private var surface: HorizontalTabSurfaceStyle {
        HorizontalTabSurfaceStyle(
            colorScheme: colorScheme,
            controlActiveState: controlActiveState,
            isPrivate: model.isPrivate
        )
    }

    var body: some View {
        Button {
            model.presentOmnibox(clearText: false)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: model.activeTab?.url?.scheme == "https" ? "lock.fill" : "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(model.activeTab?.domain ?? BrowserLocalization.string("search_or_address"))
                    .font(.system(size: 12.5, weight: model.activeTab?.domain == nil ? .regular : .medium))
                    .foregroundStyle(model.activeTab?.domain == nil ? .secondary : .primary)
                    .lineLimit(1)
                Spacer()
                Text("⌘L")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            }
            .padding(.horizontal, 11)
            .frame(height: 34)
            .browserInteractiveGlass(cornerRadius: 10, tint: surface.activeGlassTint)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .accessibilityLabel(BrowserLocalization.string("address_and_search"))
    }
}

private struct SidebarNavigationHeader: View {
    let model: BrowserWindowModel

    var body: some View {
        HStack(spacing: 2) {
            Button {
                model.toggleSidebarMode()
            } label: {
                Image(systemName: "sidebar.left")
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .help(model.sidebarMode == .autoHide
                ? BrowserLocalization.string("pin_sidebar_shortcut")
                : BrowserLocalization.string("hide_sidebar_shortcut"))
            .accessibilityLabel(model.sidebarMode == .autoHide
                ? BrowserLocalization.string("pin_sidebar")
                : BrowserLocalization.string("hide_sidebar"))

            Button {
                guard let id = model.selectedTabID else { return }
                model.dispatch(.goBack(id))
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .disabled(!(model.activeTab?.canGoBack ?? false))
            .help(BrowserLocalization.string("back"))

            Button {
                guard let id = model.selectedTabID else { return }
                model.dispatch(.goForward(id))
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .disabled(!(model.activeTab?.canGoForward ?? false))
            .help(BrowserLocalization.string("forward"))

            Button {
                guard let tab = model.activeTab else { return }
                if tab.isLoading {
                    model.dispatch(.stop(tab.id))
                } else {
                    model.dispatch(.reload(tab.id, bypassCache: false))
                }
            } label: {
                Image(systemName: model.activeTab?.isLoading == true ? "xmark" : "arrow.clockwise")
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .disabled(model.activeTab?.url == nil)
            .help(model.activeTab?.isLoading == true
                ? BrowserLocalization.string("stop")
                : BrowserLocalization.string("reload"))

            BrowserExtensionsMenu(model: model)

            Spacer()

            Button {
                model.toggleLastSideApp()
            } label: {
                Image(
                    systemName: model.isSideAppPanelOpen
                        ? "sidebar.right"
                        : "sidebar.right"
                )
                .foregroundStyle(model.isSideAppPanelOpen ? Color.accentColor : Color.primary)
                .frame(width: 28, height: 32)
                .contentShape(Rectangle())
            }
            .disabled(model.sideApps.isEmpty)
            .help(BrowserLocalization.string("side_apps_toggle_shortcut"))
            .accessibilityLabel(BrowserLocalization.string("side_apps_toggle"))

            Button {
                model.toggleDownloads()
            } label: {
                Image(
                    systemName: model.isDownloadsPresented
                        ? "arrow.down.circle.fill"
                        : "arrow.down.circle"
                )
                .frame(width: 28, height: 32)
                .contentShape(Rectangle())
            }
            .help(BrowserLocalization.string("downloads_shortcut"))
            .accessibilityLabel(BrowserLocalization.string("downloads"))
            .popover(
                isPresented: Binding(
                    get: { model.isDownloadsPresented },
                    set: { model.isDownloadsPresented = $0 }
                ),
                arrowEdge: .bottom
            ) {
                DownloadsPopoverView(
                    manager: model.downloadManager,
                    onResume: model.resumeDownload
                )
                .frame(width: 380)
            }
        }
        .buttonStyle(SidebarControlStyle())
    }
}

private struct SidebarMediaSection: View {
    let model: BrowserWindowModel

    var body: some View {
        if let mediaTab = model.sidebarMediaTab {
            SidebarMediaPlayer(model: model, tab: mediaTab)
                .padding(.horizontal, 10)
                .padding(.top, 7)
                .padding(.bottom, 4)
        }
    }
}

private struct SidebarDragOverlayView: View {
    let model: BrowserWindowModel
    let reorderState: SidebarReorderState

    var body: some View {
        if let frame = reorderState.overlayFrame {
            Group {
                switch reorderState.sourceVisual {
                case .regular:
                    if let tab = reorderState.anchorTab {
                        FloatingTabRow(
                            model: model,
                            tab: tab,
                            count: reorderState.draggedTabIDs.count
                        )
                    }
                case .pinned:
                    if let tab = reorderState.anchorTab {
                        FloatingPinnedTabCard(
                            model: model,
                            tab: tab,
                            count: reorderState.draggedTabIDs.count
                        )
                    }
                case .folder:
                    if let folder = reorderState.anchorFolder {
                        FolderDragPreview(
                            title: model.displayName(for: folder),
                            symbolName: folder.symbolName
                        )
                    }
                }
            }
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
            .zIndex(100)
        }
    }
}

private struct VerticalScrollMetrics: Equatable {
    static let zero = VerticalScrollMetrics(offsetY: 0, contentHeight: 0, containerHeight: 0)

    let offsetY: CGFloat
    let contentHeight: CGFloat
    let containerHeight: CGFloat

    var isOverflowing: Bool {
        contentHeight > containerHeight + 2
    }

    var showsTopFade: Bool {
        isOverflowing && offsetY > 3
    }

    var showsBottomFade: Bool {
        isOverflowing && (contentHeight - containerHeight - offsetY) > 3
    }
}

private struct SidebarScrollFadeMask: View {
    let fadeTop: Bool
    let fadeBottom: Bool

    var body: some View {
        VStack(spacing: 0) {
            if fadeTop {
                LinearGradient(
                    colors: [.clear, .black],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 16)
            }
            Rectangle().fill(.black)
            if fadeBottom {
                LinearGradient(
                    colors: [.black, .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 20)
            }
        }
    }
}
