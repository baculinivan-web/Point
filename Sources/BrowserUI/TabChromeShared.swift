@preconcurrency import AppKit
import BrowserCore
import SwiftUI

/// Renders a tab's favicon with loading and media-capture indicators.
struct TabLoadingFavicon: View {
    let tab: BrowserTab
    let size: CGFloat
    var showsLoadingSpinner = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpinning = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                if showsLoadingSpinner, tab.isLoading {
                    RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                        .fill(.quaternary)
                    loadingRing
                } else {
                    TabFavicon(tab: tab, size: size)
                }
            }
            .frame(width: size, height: size)

            if tab.hasCameraCapture || tab.hasMicrophoneCapture {
                Circle()
                    .fill(.red)
                    .frame(width: 6, height: 6)
                    .overlay {
                        Circle()
                            .stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1)
                    }
                    .offset(x: 2, y: -2)
                    .help(BrowserLocalization.string("camera_or_mic_active"))
            }
        }
        .opacity(tab.lifecycleState == .evicted ? 0.58 : 1)
    }

    @ViewBuilder
    private var loadingRing: some View {
        let ringSize = size * 0.68
        if reduceMotion {
            Circle()
                .trim(from: 0, to: max(0.22, min(tab.progress, 0.95)))
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: ringSize, height: ringSize)
        } else {
            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                )
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .frame(width: ringSize, height: ringSize)
                .onAppear {
                    isSpinning = false
                    withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                        isSpinning = true
                    }
                }
                .onDisappear {
                    isSpinning = false
                }
        }
    }
}

/// Clickable audio indicator for tabs currently playing or pausing media.
struct TabAudioIndicatorButton: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    var size: CGFloat = 20

    var body: some View {
        if let playback = tab.mediaPlayback {
            Button {
                model.toggleMediaPlayback(for: tab.id)
            } label: {
                Image(systemName: playback.isPlaying ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(playback.isPlaying ? Color.accentColor : .secondary)
                    .frame(width: size, height: size)
                    .contentShape(Circle())
            }
            .buttonStyle(SidebarControlStyle(showsHover: true))
            .help(BrowserLocalization.string(playback.isPlaying ? "media_pause" : "media_play"))
            .accessibilityLabel(
                BrowserLocalization.string(playback.isPlaying ? "media_pause" : "media_play")
            )
        }
    }
}

/// Back, forward, and reload/stop navigation buttons shared between sidebar and top bar.
struct BrowserNavigationButtons: View {
    let model: BrowserWindowModel
    var buttonWidth: CGFloat = 28
    var buttonHeight: CGFloat = 28
    var showsReload = true

    var body: some View {
        HStack(spacing: 1) {
            Button {
                guard let id = model.selectedTabID else { return }
                model.dispatch(.goBack(id))
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: buttonWidth, height: buttonHeight)
                    .contentShape(Rectangle())
            }
            .disabled(!(model.activeTab?.canGoBack ?? false))
            .help(BrowserLocalization.string("back"))
            .accessibilityLabel(BrowserLocalization.string("back"))

            Button {
                guard let id = model.selectedTabID else { return }
                model.dispatch(.goForward(id))
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: buttonWidth, height: buttonHeight)
                    .contentShape(Rectangle())
            }
            .disabled(!(model.activeTab?.canGoForward ?? false))
            .help(BrowserLocalization.string("forward"))
            .accessibilityLabel(BrowserLocalization.string("forward"))

            if showsReload {
                Button {
                    guard let tab = model.activeTab else { return }
                    if tab.isLoading {
                        model.dispatch(.stop(tab.id))
                    } else {
                        model.dispatch(.reload(tab.id, bypassCache: false))
                    }
                } label: {
                    Image(systemName: model.activeTab?.isLoading == true ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(width: buttonWidth, height: buttonHeight)
                        .contentShape(Rectangle())
                }
                .disabled(model.activeTab?.url == nil)
                .help(
                    model.activeTab?.isLoading == true
                        ? BrowserLocalization.string("stop")
                        : BrowserLocalization.string("reload")
                )
                .accessibilityLabel(
                    model.activeTab?.isLoading == true
                        ? BrowserLocalization.string("stop")
                        : BrowserLocalization.string("reload")
                )
            }
        }
        .buttonStyle(SidebarControlStyle())
    }
}

/// Toggle button for the configured Side App, shared across vertical sidebar and horizontal top bars.
struct SideAppToolbarButton: View {
    let model: BrowserWindowModel
    var buttonWidth: CGFloat = 28
    var buttonHeight: CGFloat = 28

    var body: some View {
        Button {
            model.toggleSideApp()
        } label: {
            Image(systemName: "sidebar.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(model.isSideAppPanelOpen ? Color.accentColor : Color.primary)
                .frame(width: buttonWidth, height: buttonHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(SidebarControlStyle())
        .help(BrowserShortcutPreferences.shared.hint(
            BrowserLocalization.string("side_app_toggle_named", model.sideApp.displayTitle), for: .sideApp
        ))
        .accessibilityLabel(BrowserLocalization.string("side_apps_toggle"))
        .accessibilityAddTraits(model.isSideAppPanelOpen ? .isSelected : [])
    }
}

/// Downloads icon button with its attached popover.
struct DownloadsToolbarButton: View {
    let model: BrowserWindowModel
    var buttonWidth: CGFloat = 28
    var buttonHeight: CGFloat = 28

    var body: some View {
        Button {
            model.toggleDownloads()
        } label: {
            Image(
                systemName: model.isDownloadsPresented
                    ? "arrow.down.circle.fill"
                    : "arrow.down.circle"
            )
            .font(.system(size: 13, weight: .medium))
            .frame(width: buttonWidth, height: buttonHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarControlStyle())
        .help(BrowserShortcutPreferences.shared.hint(
            BrowserLocalization.string("downloads"), for: .downloads
        ))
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
}

/// Compact Liquid Glass media playback pill for the horizontal toolbar.
struct CompactMediaPill: View {
    let model: BrowserWindowModel
    let tab: BrowserTab
    var showsTitle = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                model.selectTab(tab.id)
            } label: {
                HStack(spacing: 5) {
                    TabFavicon(tab: tab, size: 16)
                    if showsTitle {
                        Text(tab.displayTitle)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .frame(maxWidth: 110, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(BrowserLocalization.string("media_open_tab"))

            Button {
                model.toggleMediaPlayback(for: tab.id)
            } label: {
                Image(
                    systemName: tab.mediaPlayback?.isPlaying == true
                        ? "pause.fill"
                        : "play.fill"
                )
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Circle())
            }
            .buttonStyle(SidebarControlStyle())
            .help(
                BrowserLocalization.string(
                    tab.mediaPlayback?.isPlaying == true ? "media_pause" : "media_play"
                )
            )
            .accessibilityLabel(
                BrowserLocalization.string(
                    tab.mediaPlayback?.isPlaying == true ? "media_pause" : "media_play"
                )
            )

            if isHovering {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        model.dismissMediaPlayer(for: tab.id)
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(SidebarControlStyle())
                .help(BrowserLocalization.string("media_hide_player"))
                .accessibilityLabel(BrowserLocalization.string("media_hide_player"))
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, isHovering ? 4 : 3)
        .frame(height: 26)
        .browserInteractiveGlass(cornerRadius: 13)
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

/// Compact update availability indicator for the horizontal toolbar.
struct CompactUpdateButton: View {
    let release: AvailableRelease
    let downloadState: BrowserUpdateDownloadState
    let onShowDetails: () -> Void
    let onCancelDownload: () -> Void

    var body: some View {
        Button(action: onShowDetails) {
            HStack(spacing: 4) {
                Image(systemName: iconName)
                    .font(.system(size: 11.5, weight: .semibold))
                if case let .downloading(progress) = downloadState, let progress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Color.blue.gradient, in: Capsule())
        }
        .buttonStyle(.plain)
        .help(
            BrowserLocalization.string(
                "update_available_message",
                release.version.description
            )
        )
        .accessibilityLabel(
            BrowserLocalization.string(
                "update_available_message",
                release.version.description
            )
        )
        .contextMenu {
            if case .downloading = downloadState {
                Button(BrowserLocalization.string("cancel"), role: .destructive) {
                    onCancelDownload()
                }
            }
        }
    }

    private var iconName: String {
        switch downloadState {
        case .idle: "arrow.down.circle.fill"
        case .downloading: "arrow.down.circle"
        case .ready: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }
}

/// Shared tab context menu used by both sidebar rows and horizontal tab items.
struct TabContextMenuContent: View {
    let model: BrowserWindowModel
    let tab: BrowserTab

    private var sortedFolders: [TabFolder] {
        model.currentSpaceFolders.sorted { model.folderPath($0.id) < model.folderPath($1.id) }
    }

    var body: some View {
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
            if !tab.isPinned {
                Button(BrowserLocalization.string("no_folder")) {
                    model.moveTab(tab.id, to: nil)
                }
                Divider()
            }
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

        if tab.spaceID != .bookmarks {
            Button(
                tab.isPinned
                    ? BrowserLocalization.string("unpin")
                    : BrowserLocalization.string("pin")
            ) {
                model.setPinned(!tab.isPinned, for: tab.id)
            }
        }

        Button(BrowserLocalization.string("close")) {
            model.closeTab(tab.id)
        }
    }
}

/// Shared folder context menu for sidebar folders and horizontal folder chips.
struct FolderContextMenuContent: View {
    let model: BrowserWindowModel
    let folder: TabFolder
    let onRename: () -> Void

    var body: some View {
        if !folder.isSplit {
            Button(BrowserLocalization.string("rename"), action: onRename)
            Menu(BrowserLocalization.string("folder_icon")) {
                ForEach(FolderSymbolOption.popular) { option in
                    Button {
                        model.setFolderSymbol(option.symbolName, for: folder.id)
                    } label: {
                        Label(option.title, systemImage: option.symbolName)
                    }
                }
            }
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
}

/// Transparent AppKit region that allows dragging the window by empty chrome areas.
struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggingView {
        DraggingView()
    }

    func updateNSView(_ nsView: DraggingView, context: Context) {}

    final class DraggingView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}
