import AppKit
import BrowserCore
import BrowserEngine
import SwiftUI

enum GlassWindowFrameLayout {
    static let inset: CGFloat = 8
    static let pageCornerRadius: CGFloat = 14
}

enum SidebarLayout {
    static let defaultsKey = "BrowserSidebarWidth"
    static let defaultWidth = 300.0
    static let widthRange = 240.0...480.0
    static let floatingInset: CGFloat = 10
    static let resizeHandleWidth: CGFloat = 10

    static func clamp(_ width: Double) -> Double {
        min(max(width, widthRange.lowerBound), widthRange.upperBound)
    }
}

public enum BrowserUpdateDownloadState: Equatable, Sendable {
    case idle
    case downloading(progress: Double?)
    case ready
    case failed
}

public struct BrowserWindowView: View {
    @Bindable private var model: BrowserWindowModel
    @Binding private var isOnboardingPresented: Bool
    private let availableUpdate: AvailableRelease?
    private let updateDownloadState: BrowserUpdateDownloadState
    private let onInstallUpdate: (AvailableRelease) -> Void
    private let onCancelUpdateDownload: () -> Void
    private let onRevealDownloadedUpdate: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SidebarLayout.defaultsKey) private var storedSidebarWidth =
        SidebarLayout.defaultWidth
    @State private var liveSidebarWidth: Double?
    @AppStorage(SideAppSettings.panelWidthDefaultsKey) private var storedSideAppPanelWidth =
        SideAppSettings.defaultPanelWidth
    @State private var liveSideAppPanelWidth: Double?
    @State private var hideTask: Task<Void, Never>?
    @State private var isFullScreen = false
    @State private var hostWindow: NSWindow?
    @State private var bookmarkTargetFrame = CGRect.zero
    @State private var bookmarkFlightProgress: CGFloat = 0
    @State private var animatingBookmarkID: UUID?
    @State private var bookmarkAnimationTask: Task<Void, Never>?
    @State private var isUpdateDetailsPresented = false

    public init(
        model: BrowserWindowModel,
        isOnboardingPresented: Binding<Bool> = .constant(false),
        availableUpdate: AvailableRelease? = nil,
        updateDownloadState: BrowserUpdateDownloadState = .idle,
        onInstallUpdate: @escaping (AvailableRelease) -> Void = { _ in },
        onCancelUpdateDownload: @escaping () -> Void = {},
        onRevealDownloadedUpdate: @escaping () -> Void = {}
    ) {
        self.model = model
        _isOnboardingPresented = isOnboardingPresented
        self.availableUpdate = availableUpdate
        self.updateDownloadState = updateDownloadState
        self.onInstallUpdate = onInstallUpdate
        self.onCancelUpdateDownload = onCancelUpdateDownload
        self.onRevealDownloadedUpdate = onRevealDownloadedUpdate
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            if model.showsGlassWindowFrame || model.isGlassWindowFrameActive {
                Color.clear
                    .browserTintedGlass(
                        tint: model.isPrivate
                            ? Color.purple.opacity(0.08)
                            : Color.accentColor.opacity(0.04)
                    )
                    .background {
                        if isFullScreen, !reduceTransparency {
                            FullScreenPanelBackdropView()
                        }
                    }
                    .opacity(model.isGlassWindowFrameActive ? 1 : 0)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            webPageSurface
                .padding(.leading, webLeadingInset)
                .padding(.top, webTopInset)
                .padding(.trailing, webTrailingInset)
                .padding(.bottom, webBottomInset)
                .ignoresSafeArea()

            if let app = model.activeSideApp {
                SideAppPanelView(
                    app: app,
                    isFramed: model.isGlassWindowFrameActive
                )
                .frame(width: sideAppPanelWidth)
                .overlay(alignment: .leading) {
                    SideAppResizeHandle(width: sideAppPanelWidth) { proposedWidth in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            liveSideAppPanelWidth = SideAppSettings.clampPanelWidth(
                                Double(proposedWidth)
                            )
                        }
                    } onCommit: { proposedWidth in
                        let resolvedWidth = SideAppSettings.clampPanelWidth(
                            Double(proposedWidth)
                        )
                        storedSideAppPanelWidth = resolvedWidth
                        liveSideAppPanelWidth = nil
                    }
                    .offset(x: -(SideAppSettings.resizeHandleWidth / 2 + sideAppGap / 2))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.top, webTopInset)
                .padding(.trailing, glassFrameInset)
                .padding(.bottom, webBottomInset)
                .ignoresSafeArea()
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(6)
            }

            if let panel = model.extensionSidePanel, !model.isPrivate {
                BrowserExtensionSidePanelView(model: model, panel: panel)
                    .frame(width: extensionSidePanelWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.top, webTopInset)
                    .padding(.trailing, sideAppPanelWidth + sideAppGap + glassFrameInset)
                    .padding(.bottom, glassFrameInset)
                    .ignoresSafeArea()
                    .zIndex(6)
            }

            ChromeWebStoreInstallBanner(model: model)
                .padding(.leading, webLeadingInset)
                .padding(.top, webTopInset)
                .padding(.trailing, webTrailingInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .zIndex(5)

            if model.tabBarLayout == .vertical {
                if model.sidebarMode == .autoHide, model.previewTab == nil {
                    edgeSensor
                }

                SidebarView(
                    model: model,
                    isFullScreen: isFullScreen,
                    width: sidebarWidth,
                    availableUpdate: availableUpdate,
                    updateDownloadState: updateDownloadState,
                    onCancelUpdateDownload: onCancelUpdateDownload
                ) {
                    isUpdateDetailsPresented = true
                }
                    .frame(width: sidebarWidth)
                    .overlay(alignment: .trailing) {
                        SidebarResizeHandle(
                            width: sidebarWidth
                        ) { proposedWidth in
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                liveSidebarWidth = SidebarLayout.clamp(Double(proposedWidth))
                            }
                        } onCommit: { proposedWidth in
                            let resolvedWidth = SidebarLayout.clamp(Double(proposedWidth))
                            storedSidebarWidth = resolvedWidth
                            liveSidebarWidth = nil
                        }
                        .offset(x: SidebarLayout.resizeHandleWidth / 2)
                    }
                    .padding(
                        .leading,
                        model.sidebarMode == .pinned ? 0 : SidebarLayout.floatingInset
                    )
                    .padding(
                        .vertical,
                        model.sidebarMode == .pinned ? 0 : SidebarLayout.floatingInset
                    )
                    .ignoresSafeArea()
                    .offset(x: sidebarOffset)
                    .opacity(model.isSidebarVisible ? 1 : 0)
                    .allowsHitTesting(model.isSidebarVisible && model.previewTab == nil)
                    .accessibilityHidden(!model.isSidebarVisible || model.previewTab != nil)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active:
                            hideTask?.cancel()
                        case .ended:
                            scheduleHide()
                        }
                    }
            } else {
                TopTabBarView(
                    model: model,
                    isFullScreen: isFullScreen,
                    availableUpdate: availableUpdate,
                    updateDownloadState: updateDownloadState,
                    onCancelUpdateDownload: onCancelUpdateDownload
                ) {
                    isUpdateDetailsPresented = true
                }
                    .frame(maxWidth: .infinity)
                    .frame(height: topBarHeight)
                    .ignoresSafeArea()
                    .allowsHitTesting(model.previewTab == nil)
                    .accessibilityHidden(model.previewTab != nil)
                    .zIndex(7)
            }

            if model.previewTab != nil {
                WebPreviewOverlay(
                    model: model,
                    sidebarWidth: pinnedLeadingInset,
                    topInset: pinnedTopInset
                )
                    .ignoresSafeArea()
                    .zIndex(30)
            }

            ActiveTabLoadingBar(model: model, topInset: pinnedTopInset)

            ActiveDownloadIndicator(
                model: model,
                leadingInset: downloadIndicatorLeadingInset,
                topInset: pinnedTopInset
            )

            if let message = model.toastMessage {
                CopyToast(message: message)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, pinnedTopInset + (isFullScreen ? 24 : 14))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .allowsHitTesting(false)
                    .zIndex(20)
            }

            if let prompt = model.mediaPermissionPrompt {
                MediaPermissionOverlay(prompt: prompt) { action in
                    model.resolveMediaPermission(action)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 72)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
                .zIndex(40)
            }

            if model.isOmniboxPresented {
                if model.usesInlineTopOmnibox {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture { model.dismissOmnibox() }
                        .zIndex(6.5)
                } else {
                    Color.black.opacity(0.08)
                        .ignoresSafeArea()
                        .onTapGesture { model.dismissOmnibox() }
                        .zIndex(24)
                    Group {
                        if model.isComposingNewTab {
                            GeometryReader { geometry in
                                // Anchor the 56-point input row, independently of the results below it.
                                let topInset = max(0, geometry.size.height / 2 - 28)
                                OmniboxOverlay(
                                    model: model,
                                    maximumSuggestionsHeight: max(0, geometry.size.height - topInset - 56 - 14)
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .padding(.top, topInset)
                            }
                        } else {
                            OmniboxOverlay(model: model)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                .padding(.top, 72)
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(25)
                }
            }

            if model.isFindPresented {
                FindOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, pinnedTopInset + 14)
                    .padding(.trailing, webTrailingInset + 14)
                    .zIndex(15)
            }

            if model.isSitePermissionsPresented {
                Color.black.opacity(0.08)
                    .ignoresSafeArea()
                    .onTapGesture { model.dismissSitePermissions() }
                    .zIndex(8)

                SitePermissionsOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(9)
            }

            if model.isBrowsingHistoryPresented {
                Color.black.opacity(0.08)
                    .ignoresSafeArea()
                    .onTapGesture { model.dismissBrowsingHistory() }
                    .zIndex(10)

                BrowsingHistoryOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(11)
            }

            if model.isClearBrowsingDataPresented {
                Color.black.opacity(0.08)
                    .ignoresSafeArea()
                    .onTapGesture { model.dismissClearBrowsingData() }
                    .zIndex(12)

                ClearBrowsingDataOverlay(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(13)
            }

            if let animation = model.bookmarkSaveAnimation,
               bookmarkTargetFrame != .zero {
                GeometryReader { proxy in
                    BookmarkFlightView(
                        animation: animation,
                        source: animation.sourcePoint ?? CGPoint(
                            x: proxy.size.width * 0.68,
                            y: proxy.size.height * 0.46
                        ),
                        destination: CGPoint(
                            x: bookmarkTargetFrame.midX,
                            y: bookmarkTargetFrame.midY
                        ),
                        progress: bookmarkFlightProgress
                    )
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(55)
            }

            if isOnboardingPresented {
                OnboardingOverlay(model: model) {
                    isOnboardingPresented = false
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(60)
            }

            if let availableUpdate, isUpdateDetailsPresented {
                Color.black.opacity(0.18)
                    .ignoresSafeArea()
                    .onTapGesture { isUpdateDetailsPresented = false }
                    .zIndex(70)

                ReleaseUpdateOverlay(
                    release: availableUpdate,
                    downloadState: updateDownloadState,
                    onUpdate: {
                        onInstallUpdate(availableUpdate)
                        isUpdateDetailsPresented = false
                    },
                    onCancelDownload: onCancelUpdateDownload,
                    onRevealDownloadedUpdate: onRevealDownloadedUpdate,
                    onClose: { isUpdateDetailsPresented = false }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .zIndex(71)
            }



        }
        .frame(minWidth: 760, minHeight: 520)
        .background(
            WindowAccessor(
                model: model,
                showsTrafficLights: model.showsWindowTrafficLights,
                tabBarLayout: model.tabBarLayout,
                horizontalTabBarStyle: model.horizontalTabBarStyle,
                isFloatingChrome: isFloatingChrome,
                isPrivate: model.isPrivate,
                isFullScreen: $isFullScreen,
                hostWindow: $hostWindow
            )
        )
        .overlay {
            TabSwitcherOverlay(
                model: model,
                isEnabled: !isOnboardingPresented && !model.isOmniboxPresented
                    && model.mediaPermissionPrompt == nil
                    && !isUpdateDetailsPresented
            )
        }
        .focusedSceneValue(\.browserWindowModel, model)
        .animation(
            reduceMotion ? nil : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28),
            value: model.isSidebarVisible
        )
        .animation(
            reduceMotion ? nil : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28),
            value: model.sidebarMode
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.20),
            value: model.tabBarLayout
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.18),
            value: model.horizontalTabBarStyle
        )
        .animation(
            reduceMotion ? nil : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28),
            value: model.isGlassWindowFrameActive
        )
        .animation(
            reduceMotion ? nil : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24),
            value: model.isSideAppPanelOpen
        )
        .onChange(of: model.sidebarMode) { _, mode in
            if mode == .pinned {
                hideTask?.cancel()
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.isOmniboxPresented)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.mediaPermissionPrompt?.id)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.isSitePermissionsPresented)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.isBrowsingHistoryPresented)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: model.isClearBrowsingDataPresented)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: model.toastMessage)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: isOnboardingPresented)
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.18),
            value: model.presentedSettingsSection
        )
        .onPreferenceChange(BookmarkSpaceFramePreferenceKey.self) { frame in
            bookmarkTargetFrame = frame
            startBookmarkAnimationIfReady()
        }
        .onChange(of: model.bookmarkSaveAnimation?.id) {
            startBookmarkAnimationIfReady()
        }
        .onChange(of: scenePhase) { _, phase in
            model.setApplicationActive(phase == .active)
            refreshPictureInPictureVisibility()
        }
        .onChange(of: hostWindow) {
            refreshPictureInPictureVisibility()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: NSWindow.didChangeOcclusionStateNotification
            )
        ) { notification in
            guard let window = notification.object as? NSWindow,
                  window === hostWindow else { return }
            refreshPictureInPictureVisibility()
        }
        .onReceive(
            NSWorkspace.shared.notificationCenter.publisher(
                for: NSWorkspace.activeSpaceDidChangeNotification
            )
        ) { _ in
            // The notification can arrive before AppKit updates occlusion.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                refreshPictureInPictureVisibility()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: BrowserOnboarding.replayRequest)
        ) { _ in
            guard !model.isPrivate, !isOnboardingPresented else { return }
            guard BrowserOnboarding.claimReplay() else { return }
            isOnboardingPresented = true
            // The request comes from Settings, which is in front of this window.
            NSApp.activate()
            hostWindow?.makeKeyAndOrderFront(nil)
        }
        .onDisappear {
            bookmarkAnimationTask?.cancel()
            if let id = model.bookmarkSaveAnimation?.id {
                model.completeBookmarkSaveAnimation(id)
            }
            model.stopLifecycleMonitoring()
        }
    }

    /// Reading the observable width here keeps the page inset in sync while
    /// the panel edge is dragged.
    private var extensionSidePanelWidth: CGFloat {
        model.extensionSidePanel != nil && !model.isPrivate ? 380 : 0
    }

    private func refreshPictureInPictureVisibility() {
        guard let hostWindow else { return }
        let visible = NSApp.isActive &&
            hostWindow.occlusionState.contains(.visible)
        model.setPictureInPictureWindowVisible(visible)
    }

    private var sidebarWidth: CGFloat {
        CGFloat(SidebarLayout.clamp(liveSidebarWidth ?? storedSidebarWidth))
    }

    @ViewBuilder
    private var webPageSurface: some View {
        WebSurface(
            model: model,
            sidebarWidth: sidebarWidth,
            topBarHeight: topBarHeight
        )
    }

    private var glassFrameInset: CGFloat {
        model.isGlassWindowFrameActive ? GlassWindowFrameLayout.inset : 0
    }

    private var webLeadingInset: CGFloat {
        pinnedLeadingInset > 0 ? pinnedLeadingInset : glassFrameInset
    }

    private var webTopInset: CGFloat {
        pinnedTopInset > 0 ? pinnedTopInset : glassFrameInset
    }

    private var sideAppPanelWidth: CGFloat {
        guard model.isSideAppPanelOpen else { return 0 }
        return CGFloat(SideAppSettings.clampPanelWidth(
            liveSideAppPanelWidth ?? storedSideAppPanelWidth
        ))
    }

    private var sideAppGap: CGFloat {
        model.isSideAppPanelOpen && model.isGlassWindowFrameActive
            ? GlassWindowFrameLayout.inset
            : 0
    }

    private var webTrailingInset: CGFloat {
        sideAppPanelWidth + sideAppGap + extensionSidePanelWidth + glassFrameInset
    }

    private var webBottomInset: CGFloat {
        glassFrameInset
    }

    private var isFloatingChrome: Bool {
        model.tabBarLayout == .vertical && model.sidebarMode == .autoHide
    }

    private var topBarHeight: CGFloat {
        TopTabBarLayout.height(for: model.horizontalTabBarStyle)
    }

    private var pinnedLeadingInset: CGFloat {
        model.tabBarLayout == .vertical && model.sidebarMode == .pinned ? sidebarWidth : 0
    }

    private var pinnedTopInset: CGFloat {
        model.tabBarLayout == .horizontal ? topBarHeight : 0
    }

    private var downloadIndicatorLeadingInset: CGFloat {
        if model.tabBarLayout == .horizontal {
            return glassFrameInset + 14
        }
        return model.sidebarMode == .pinned
            ? sidebarWidth + 14
            : max(SidebarLayout.floatingInset + 4, glassFrameInset + 14)
    }

    private var sidebarOffset: CGFloat {
        guard !reduceMotion else { return 0 }
        return model.isSidebarVisible
            ? 0
            : -(sidebarWidth + SidebarLayout.floatingInset * 2)
    }

    private var edgeSensor: some View {
        EdgeHoverSensor {
            hideTask?.cancel()
            model.showAutoHideSidebar()
        }
            // In full screen the reveal target must be the physical screen edge.
            // A wider invisible hover strip makes the sidebar appear while the
            // pointer is merely near the edge of the page.
            .frame(width: isFullScreen ? 1 : 36)
            .frame(maxHeight: .infinity)
            .onTapGesture {
                model.showAutoHideSidebar()
            }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            model.hideAutoHideSidebar()
        }
    }

    private func startBookmarkAnimationIfReady() {
        guard let animation = model.bookmarkSaveAnimation,
              bookmarkTargetFrame != .zero,
              animatingBookmarkID != animation.id
        else { return }

        bookmarkAnimationTask?.cancel()
        animatingBookmarkID = animation.id
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            bookmarkFlightProgress = 0
        }

        bookmarkAnimationTask = Task { @MainActor in
            await Task.yield()
            if reduceMotion {
                bookmarkFlightProgress = 1
            } else {
                withAnimation(.timingCurve(0.22, 0.72, 0.18, 1, duration: 0.72)) {
                    bookmarkFlightProgress = 1
                }
            }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 240 : 780))
            guard !Task.isCancelled else { return }
            model.completeBookmarkSaveAnimation(animation.id)
            animatingBookmarkID = nil
        }
    }
}

private struct SidebarResizeHandle: View {
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    let onCommit: (CGFloat) -> Void

    @State private var widthAtDragStart: CGFloat?
    @State private var isHovering = false

    var body: some View {
        Rectangle()
        .fill(.clear)
        .frame(width: SidebarLayout.resizeHandleWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active:
                isHovering = true
                NSCursor.resizeLeftRight.set()
            case .ended:
                isHovering = false
                NSCursor.arrow.set()
            }
        }
        .onDisappear {
            if isHovering { NSCursor.arrow.set() }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    NSCursor.resizeLeftRight.set()
                    let start = widthAtDragStart ?? width
                    widthAtDragStart = start
                    onResize(start + value.translation.width)
                }
                .onEnded { value in
                    let start = widthAtDragStart ?? width
                    onCommit(start + value.translation.width)
                    widthAtDragStart = nil
                    if isHovering {
                        NSCursor.resizeLeftRight.set()
                    } else {
                        NSCursor.arrow.set()
                    }
                }
        )
        .accessibilityLabel(BrowserLocalization.string("resize_sidebar"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onCommit(width + 20)
            case .decrement:
                onCommit(width - 20)
            @unknown default:
                break
            }
        }
    }
}

private struct BookmarkFlightView: View {
    let animation: BookmarkSaveAnimation
    let source: CGPoint
    let destination: CGPoint
    let progress: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
            Circle()
                .stroke(Color.accentColor.opacity(0.38), lineWidth: 1)

            if let favicon = animation.favicon {
                Image(nsImage: favicon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(5)
            } else {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: 30, height: 30)
        .shadow(color: .black.opacity(0.2), radius: 9, y: 4)
        .scaleEffect(1 - progress * 0.38)
        .opacity(progress < 0.9 ? 1 : max(0, (1 - progress) * 10))
        .position(flightPosition)
        .accessibilityHidden(true)
    }

    private var flightPosition: CGPoint {
        let x = source.x + (destination.x - source.x) * progress
        let linearY = source.y + (destination.y - source.y) * progress
        let distance = hypot(destination.x - source.x, destination.y - source.y)
        let arcHeight = min(72, max(28, distance * 0.16))
        return CGPoint(
            x: x,
            y: linearY - sin(.pi * progress) * arcHeight
        )
    }
}

private struct ReleaseUpdateOverlay: View {
    let release: AvailableRelease
    let downloadState: BrowserUpdateDownloadState
    let onUpdate: () -> Void
    let onCancelDownload: () -> Void
    let onRevealDownloadedUpdate: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(BrowserLocalization.string(
                        "update_details_title",
                        release.version.description
                    ))
                    .font(.headline)
                    Text(BrowserLocalization.string("release_notes"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(BrowserLocalization.string("close"))
            }
            .padding(.horizontal, 20)
            .frame(height: 64)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    downloadStatusCard

                    if release.releaseNotes.trimmingCharacters(
                        in: .whitespacesAndNewlines
                    ).isEmpty {
                        ContentUnavailableView(
                            BrowserLocalization.string("release_notes"),
                            systemImage: "note.text",
                            description: Text(BrowserLocalization.string(
                                "release_notes_unavailable"
                            ))
                        )
                        .frame(maxWidth: .infinity)
                        .padding(32)
                    } else {
                        Text(
                            (try? AttributedString(
                                markdown: release.releaseNotes,
                                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                            )) ?? AttributedString(release.releaseNotes)
                        )
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
            .frame(maxHeight: .infinity)

            Divider()

            HStack {
                Button(BrowserLocalization.string("later"), action: onClose)
                Spacer()
                switch downloadState {
                case .idle, .failed:
                    Button(BrowserLocalization.string("update"), action: onUpdate)
                        .buttonStyle(.borderedProminent)
                case .downloading:
                    Button(
                        BrowserLocalization.string("cancel"),
                        role: .destructive,
                        action: onCancelDownload
                    )
                case .ready:
                    Button(
                        BrowserLocalization.string("update_show_in_finder"),
                        action: onRevealDownloadedUpdate
                    )
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 62)
        }
        .frame(width: 500, height: 470)
        .browserGlassSurface(cornerRadius: 20)
        .shadow(color: .black.opacity(0.2), radius: 30, y: 16)
        .onExitCommand(perform: onClose)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(BrowserLocalization.string(
            "update_details_title",
            release.version.description
        ))
    }

    @ViewBuilder
    private var downloadStatusCard: some View {
        switch downloadState {
        case .idle:
            EmptyView()
        case let .downloading(progress):
            VStack(alignment: .leading, spacing: 8) {
                Text(downloadProgressText(progress))
                    .font(.subheadline.weight(.semibold))
                if let progress {
                    ProgressView(value: progress)
                } else {
                    ProgressView()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        case .ready:
            Label {
                Text(BrowserLocalization.string("update_ready_instructions"))
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            .font(.subheadline)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        case .failed:
            Label(
                BrowserLocalization.string("update_download_failed"),
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.subheadline)
            .foregroundStyle(.red)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func downloadProgressText(_ progress: Double?) -> String {
        guard let progress else {
            return BrowserLocalization.string("update_downloading_title")
        }
        return BrowserLocalization.string(
            "update_downloading_percent",
            Int((progress * 100).rounded())
        )
    }
}

private struct LeadingRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let cornerRadius = min(radius, rect.width / 2, rect.height / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + cornerRadius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - cornerRadius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cornerRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

private struct CopyToast: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "checkmark.circle.fill")
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(.regularMaterial, in: Capsule())
            .overlay {
                Capsule()
                    .stroke(.primary.opacity(0.08), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
            .accessibilityAddTraits(.isStaticText)
    }
}

private struct EdgeHoverSensor: NSViewRepresentable {
    let onMouseEntered: @MainActor () -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onMouseEntered = onMouseEntered
        return view
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.onMouseEntered = onMouseEntered
    }

    @MainActor
    final class TrackingView: NSView {
        var onMouseEntered: (@MainActor () -> Void)?
        private var edgeTrackingArea: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()

            if let edgeTrackingArea {
                removeTrackingArea(edgeTrackingArea)
            }

            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            edgeTrackingArea = area
        }

        override func mouseEntered(with event: NSEvent) {
            onMouseEntered?()
        }
    }
}

private struct DownloadProgressBubble: View {
    let download: DownloadItem
    let onOpenDownloads: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var rotates = false

    var body: some View {
        Button(action: onOpenDownloads) {
            ZStack {
                glassCore
                progressRing

                Image(systemName: "arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 48, height: 48)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(BrowserLocalization.string("downloads"))
        .accessibilityLabel(BrowserLocalization.string(
            "download_progress_label",
            download.suggestedFilename,
            progressLabel
        ))
        .task(id: download.id) {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                rotates = true
            }
        }
    }

    @ViewBuilder
    private var glassCore: some View {
        let core = Circle()
            .fill(.clear)
            .frame(width: 40, height: 40)

        if reduceTransparency {
            core
                .background(Color(nsColor: .windowBackgroundColor), in: Circle())
                .overlay(Circle().stroke(.separator, lineWidth: 1))
        } else if #available(macOS 26, *) {
            core.glassEffect(.regular.interactive(), in: .circle)
        } else {
            core.background(.ultraThinMaterial, in: Circle())
        }
    }

    @ViewBuilder
    private var progressRing: some View {
        Circle()
            .stroke(.primary.opacity(0.16), lineWidth: 2)
            .frame(width: 46, height: 46)

        if let fraction = download.fractionCompleted {
            Circle()
                .trim(from: 0, to: max(0.025, min(fraction, 1)))
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: 46, height: 46)
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.16),
                    value: fraction
                )
        } else {
            Circle()
                .trim(from: 0.08, to: 0.72)
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(rotates ? 270 : -90))
                .frame(width: 46, height: 46)
        }
    }

    private var progressLabel: String {
        guard let fraction = download.fractionCompleted else {
            return BrowserLocalization.string("in_progress")
        }
        return fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}

private struct WebSurface: View {
    let model: BrowserWindowModel
    let sidebarWidth: CGFloat
    let topBarHeight: CGFloat

    private var isFramed: Bool {
        model.isGlassWindowFrameActive
    }

    var body: some View {
        ZStack {
            if model.activeTab?.isSettings == true {
                BrowserSettingsView(model: model)
                    .webPaneFrameStyle(isFramed: isFramed)
            } else if let folderID = model.activeSplitFolderID,
               model.activeSplitTabs.count == 2 {
                SplitWebSurface(
                    model: model,
                    folderID: folderID,
                    tabs: model.activeSplitTabs,
                    ratio: model.activeSplitRatio,
                    blockedLeadingWidth: blockedWebInteractionWidth,
                    blockedTopHeight: blockedWebInteractionTopHeight,
                    isFramed: isFramed
                )
            } else {
                singlePage
                    .webPaneFrameStyle(isFramed: isFramed)
            }

            if let side = model.splitDropSide {
                SplitDropPreview(side: side)
                    .padding(.leading, blockedWebInteractionWidth)
                    .padding(.top, blockedWebInteractionTopHeight)
            }
        }
        .background {
            // The sidebar drag runs as a SwiftUI gesture rather than an AppKit drag
            // session, because the WKWebView swallows drops before they reach us.
            // It needs this frame to tell which pane the pointer is over.
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.frame(in: .global), initial: true) {
                    model.webSurfaceFrame = proxy.frame(in: .global)
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(isFramed ? 0 : 1))
    }

    @ViewBuilder
    private var singlePage: some View {
        ZStack {
            if let tab = model.activeTab,
               let engine = tab.engine {
                WKWebViewHost(
                    webView: engine.webView,
                    blockedLeadingWidth: blockedWebInteractionWidth,
                    blockedTopHeight: blockedWebInteractionTopHeight,
                    onSwipeBack: { [weak model] in
                        model?.handleNavigationSwipe(.back) ?? false
                    },
                    onSwipeForward: { [weak model] in
                        model?.handleNavigationSwipe(.forward) ?? false
                    }
                )

                if tab.isShowingRestorationPlaceholder {
                    RestoringTabPlaceholder()
                        .transition(.opacity)
                }
            } else {
                Color(nsColor: .textBackgroundColor)
            }
        }
    }

    private var blockedWebInteractionWidth: CGFloat {
        model.tabBarLayout == .vertical && model.sidebarMode == .autoHide && model.isSidebarVisible
            ? sidebarWidth + SidebarLayout.floatingInset
            : 0
    }

    private var blockedWebInteractionTopHeight: CGFloat {
        0
    }
}

private extension View {
    func webPaneFrameStyle(isFramed: Bool, isFocused: Bool = false) -> some View {
        let cornerRadius: CGFloat = isFramed ? GlassWindowFrameLayout.pageCornerRadius : 0
        return self
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isFocused ? Color.primary.opacity(0.16) : Color.primary.opacity(0.08),
                        lineWidth: isFocused ? 0.75 : 0.5
                    )
                    .opacity(isFramed ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .shadow(
                color: .black.opacity(isFramed ? 0.14 : 0),
                radius: isFramed ? 8 : 0,
                y: isFramed ? 2 : 0
            )
    }
}

private struct SplitWebSurface: View {
    let model: BrowserWindowModel
    let folderID: TabFolderID
    let tabs: [BrowserTab]
    let ratio: Double
    let blockedLeadingWidth: CGFloat
    let blockedTopHeight: CGFloat
    let isFramed: Bool

    var body: some View {
        GeometryReader { geometry in
            let dividerWidth: CGFloat = isFramed ? GlassWindowFrameLayout.inset : 8
            let contentWidth = max(0, geometry.size.width - dividerWidth)
            let leftWidth = contentWidth * ratio

            HStack(spacing: 0) {
                SplitWebPane(
                    tab: tabs[0],
                    blockedLeadingWidth: blockedLeadingWidth,
                    blockedTopHeight: blockedTopHeight,
                    isFramed: isFramed,
                    isFocused: model.selectedTabID == tabs[0].id
                )
                .frame(width: leftWidth)

                SplitResizeHandle(
                    ratio: ratio,
                    availableWidth: contentWidth,
                    isFramed: isFramed,
                    onChange: { value in
                        model.setSplitRatio(value, for: folderID, persistChange: false)
                    },
                    onCommit: { value in
                        model.setSplitRatio(value, for: folderID)
                    }
                )
                .frame(width: dividerWidth)

                SplitWebPane(
                    tab: tabs[1],
                    blockedLeadingWidth: 0,
                    blockedTopHeight: blockedTopHeight,
                    isFramed: isFramed,
                    isFocused: model.selectedTabID == tabs[1].id
                )
                    .frame(width: max(0, contentWidth - leftWidth))
            }
        }
    }
}

private struct SplitWebPane: View {
    let tab: BrowserTab
    let blockedLeadingWidth: CGFloat
    let blockedTopHeight: CGFloat
    let isFramed: Bool
    let isFocused: Bool

    var body: some View {
        ZStack {
            if let engine = tab.engine {
                WKWebViewHost(
                    webView: engine.webView,
                    blockedLeadingWidth: blockedLeadingWidth,
                    blockedTopHeight: blockedTopHeight,
                    onSwipeBack: { false },
                    onSwipeForward: { false }
                )
            } else {
                Color(nsColor: .textBackgroundColor)
            }

            if tab.isShowingRestorationPlaceholder {
                RestoringTabPlaceholder()
                    .transition(.opacity)
            }
        }
        .clipped()
        .webPaneFrameStyle(isFramed: isFramed, isFocused: isFocused)
    }
}

private struct SplitResizeHandle: View {
    let ratio: Double
    let availableWidth: CGFloat
    let isFramed: Bool
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var startRatio: Double?
    @State private var isDragging = false
    @State private var isHovering = false

    var body: some View {
        ZStack {
            if !isFramed {
                Rectangle()
                    .fill(.separator.opacity(isDragging ? 0.95 : 0.55))
                    .frame(width: isDragging ? 2 : 1)
            }
            Capsule()
                .fill(.primary.opacity(handleOpacity))
                .frame(width: isDragging ? 3.5 : 3, height: isHovering || isDragging ? 44 : 32)
                .animation(.easeOut(duration: 0.14), value: isHovering)
                .animation(.easeOut(duration: 0.14), value: isDragging)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.resizeLeftRight.set()
            } else if !isDragging {
                NSCursor.arrow.set()
            }
        }
        .onDisappear {
            if isHovering || isDragging { NSCursor.arrow.set() }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    NSCursor.resizeLeftRight.set()
                    if startRatio == nil { startRatio = ratio }
                    isDragging = true
                    guard let startRatio, availableWidth > 0 else { return }
                    onChange(startRatio + value.translation.width / availableWidth)
                }
                .onEnded { value in
                    let resolved = (startRatio ?? ratio)
                        + value.translation.width / max(availableWidth, 1)
                    onCommit(resolved)
                    startRatio = nil
                    isDragging = false
                    if !isHovering { NSCursor.arrow.set() }
                }
        )
        .accessibilityLabel("Resize split view")
        .accessibilityHint("Drag left or right to change the page widths")
    }

    private var handleOpacity: Double {
        if isDragging { return 0.55 }
        if isHovering { return 0.38 }
        return isFramed ? 0.18 : 0.28
    }
}

private struct SplitDropPreview: View {
    let side: SplitPaneSide

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 6) {
                SplitDropZone(isHighlighted: side == .left)
                SplitDropZone(isHighlighted: side == .right)
            }
            .padding(18)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .background(Color.black.opacity(0.16))
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

private struct SplitDropZone: View {
    let isHighlighted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(isHighlighted ? Color.accentColor.opacity(0.28) : .black.opacity(0.16))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        isHighlighted ? Color.accentColor.opacity(0.95) : .white.opacity(0.24),
                        lineWidth: isHighlighted ? 2 : 1
                    )
            }
    }
}

private struct WebPreviewOverlay: View {
    let model: BrowserWindowModel
    let sidebarWidth: CGFloat
    let topInset: CGFloat

    var body: some View {
        GeometryReader { geometry in
            let availableWidth = max(0, geometry.size.width - sidebarWidth)
            let availableHeight = max(0, geometry.size.height - topInset)
            let plateWidth = max(0, availableWidth - 48)
            let plateHeight = max(0, availableHeight - 48)
            let previewWidth = max(0, plateWidth - 16)
            let previewHeight = max(0, plateHeight - 16)

            ZStack {
                Color.black.opacity(0.22)

                if let preview = model.previewTab,
                   let engine = preview.engine {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(.clear)
                            .browserGlassSurface(cornerRadius: 26)

                        WKWebViewHost(
                            webView: engine.webView,
                            onSwipeBack: { false },
                            onSwipeForward: { false }
                        )
                        .frame(width: previewWidth, height: previewHeight)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 19, style: .continuous)
                        )
                        .padding(8)

                        PreviewControls(
                            onClose: model.dismissPreview,
                            onExpand: model.expandPreviewToTab
                        )
                        .padding(14)
                    }
                    .frame(
                        width: plateWidth,
                        height: plateHeight
                    )
                    .shadow(color: .black.opacity(0.28), radius: 28, y: 12)
                    .accessibilityElement(children: .contain)
                }
            }
            .frame(width: availableWidth, height: availableHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }
}

private struct PreviewControls: View {
    let onClose: () -> Void
    let onExpand: () -> Void

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                PreviewGlassButton(
                    symbol: "xmark",
                    help: BrowserLocalization.string("close_preview"),
                    action: onClose
                )
                PreviewGlassButton(
                    symbol: "arrow.up.left.and.arrow.down.right",
                    help: BrowserLocalization.string("expand_preview"),
                    action: onExpand
                )
            }
        }
    }
}

private struct PreviewGlassButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .previewGlassBubble(reduceTransparency: reduceTransparency)
    }
}

private extension View {
    @ViewBuilder
    func previewGlassBubble(reduceTransparency: Bool) -> some View {
        if reduceTransparency {
            background(Color(nsColor: .windowBackgroundColor), in: Circle())
                .overlay(Circle().stroke(.separator, lineWidth: 1))
        } else if #available(macOS 26, *) {
            glassEffect(.regular.interactive(), in: .circle)
        } else {
            background(.ultraThinMaterial, in: Circle())
        }
    }
}

private struct RestoringTabPlaceholder: View {
    var body: some View {
        ZStack {
            Color(nsColor: .textBackgroundColor)

            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)

                Text(BrowserLocalization.string("restoring_unloaded_tab"))
                    .font(.headline)

                Text(BrowserLocalization.string("restoring_unloaded_tab_detail"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .browserGlassSurface(cornerRadius: 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct LoadingBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.accentColor.opacity(0.16))
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(
                        width: geometry.size.width * min(max(progress, 0), 1)
                    )
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

private struct ActiveTabLoadingBar: View {
    let model: BrowserWindowModel
    let topInset: CGFloat

    var body: some View {
        if let tab = model.activeTab, tab.isLoading {
            LoadingBar(progress: tab.progress)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, topInset)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .zIndex(8)
        }
    }
}

private struct ActiveDownloadIndicator: View {
    let model: BrowserWindowModel
    let leadingInset: CGFloat
    let topInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var indicatorDownload: DownloadItem? {
        model.downloadManager.items.first { $0.state.isActive }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let download = indicatorDownload {
                DownloadProgressBubble(download: download) {
                    model.presentDownloads()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, leadingInset)
                .padding(.top, topInset + 14)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: indicatorDownload?.id)
        .zIndex(4)
    }
}

private struct WindowAccessor: NSViewRepresentable {
    let model: BrowserWindowModel
    let showsTrafficLights: Bool
    let tabBarLayout: TabBarLayout
    let horizontalTabBarStyle: HorizontalTabBarStyle
    let isFloatingChrome: Bool
    let isPrivate: Bool
    @Binding var isFullScreen: Bool
    @Binding var hostWindow: NSWindow?

    @MainActor
    final class Coordinator: NSObject {
        weak var window: NSWindow?
        weak var observedCloseButton: NSButton?
        var showsTrafficLights = true
        var tabBarLayout: TabBarLayout = .vertical
        var horizontalTabBarStyle: HorizontalTabBarStyle = .standard
        var isFloatingChrome = false
        var isPrivate = false
        var onFullScreenChange: (@MainActor (Bool) -> Void)?
        var lastReportedFullScreen: Bool?
        private var baseTitlebarHeight: CGFloat?
        private var measuredButtonPitch: CGFloat?
        private var isApplyingTrafficLights = false
        private var isAnimatingTrafficLights = false
        private var isRelayoutScheduled = false
        private var lastAppliedShowsTrafficLights: Bool?
        private var lastAppliedTabBarLayout: TabBarLayout?
        private var lastAppliedHorizontalStyle: HorizontalTabBarStyle?
        private var lastAppliedIsFloatingChrome: Bool?
        private var lastAppliedIsPrivate: Bool?

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func configure(
            _ window: NSWindow?,
            showsTrafficLights: Bool,
            tabBarLayout: TabBarLayout,
            horizontalTabBarStyle: HorizontalTabBarStyle,
            isFloatingChrome: Bool,
            isPrivate: Bool,
            onFullScreenChange: @escaping @MainActor (Bool) -> Void
        ) {
            guard let window else { return }
            let windowChanged = self.window !== window
            let configChanged = windowChanged
                || lastAppliedShowsTrafficLights != showsTrafficLights
                || lastAppliedTabBarLayout != tabBarLayout
                || lastAppliedHorizontalStyle != horizontalTabBarStyle
                || lastAppliedIsFloatingChrome != isFloatingChrome
                || lastAppliedIsPrivate != isPrivate
            self.showsTrafficLights = showsTrafficLights
            self.tabBarLayout = tabBarLayout
            self.horizontalTabBarStyle = horizontalTabBarStyle
            self.isFloatingChrome = isFloatingChrome
            self.isPrivate = isPrivate
            self.onFullScreenChange = onFullScreenChange

            if windowChanged {
                removeObservers()
                self.window = window
                baseTitlebarHeight = nil
                measuredButtonPitch = nil
                lastReportedFullScreen = nil
                installObservers(for: window)
            }

            guard configChanged else { return }
            let shouldAnimateTrafficLights = !windowChanged
                && lastAppliedShowsTrafficLights == true
                && showsTrafficLights
                && (lastAppliedIsFloatingChrome != isFloatingChrome
                    || lastAppliedTabBarLayout != tabBarLayout
                    || lastAppliedHorizontalStyle != horizontalTabBarStyle)
            lastAppliedShowsTrafficLights = showsTrafficLights
            lastAppliedTabBarLayout = tabBarLayout
            lastAppliedHorizontalStyle = horizontalTabBarStyle
            lastAppliedIsFloatingChrome = isFloatingChrome
            lastAppliedIsPrivate = isPrivate
            applyWindowConfiguration(animateTrafficLights: shouldAnimateTrafficLights)
            if windowChanged {
                scheduleTrafficLightRelayout()
            }
        }

        private func removeObservers() {
            NotificationCenter.default.removeObserver(self)
            observedCloseButton = nil
        }

        private func installObservers(for window: NSWindow) {
            let center = NotificationCenter.default
            let windowNotifications: [Notification.Name] = [
                NSWindow.didEnterFullScreenNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didResizeNotification,
                NSWindow.didEndLiveResizeNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.didResignKeyNotification,
                NSWindow.didChangeScreenNotification
            ]
            for name in windowNotifications {
                center.addObserver(
                    self,
                    selector: #selector(windowLayoutDidChange),
                    name: name,
                    object: window
                )
            }
            observeCloseButtonIfNeeded(in: window)
        }

        private func observeCloseButtonIfNeeded(in window: NSWindow) {
            guard let closeButton = window.standardWindowButton(.closeButton),
                  observedCloseButton !== closeButton
            else { return }
            if let previous = observedCloseButton {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSView.frameDidChangeNotification,
                    object: previous
                )
            }
            observedCloseButton = closeButton
            closeButton.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(trafficLightFrameDidChange),
                name: NSView.frameDidChangeNotification,
                object: closeButton
            )
        }

        @objc private func windowLayoutDidChange(_ notification: Notification) {
            isAnimatingTrafficLights = false
            applyWindowConfiguration(animateTrafficLights: false)
            if notification.name == NSWindow.didExitFullScreenNotification {
                scheduleTrafficLightRelayout()
            }
        }

        @objc private func trafficLightFrameDidChange(_ notification: Notification) {
            guard !isApplyingTrafficLights, !isAnimatingTrafficLights else { return }
            scheduleTrafficLightRelayout()
        }

        private func scheduleTrafficLightRelayout() {
            guard !isRelayoutScheduled else { return }
            isRelayoutScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isRelayoutScheduled = false
                self.applyTrafficLightsLayout(animated: false)
            }
        }

        private func applyWindowConfiguration(animateTrafficLights: Bool = false) {
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            // Glass surfaces sample what is behind the window, so the desktop
            // shows through the chat panel and the sidebar's floating edges.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.minSize = NSSize(width: 760, height: 520)
            window.title = isPrivate
                ? BrowserLocalization.string("private_window_title")
                : "Point"
            window.representedURL = nil

            let isFullScreen = window.styleMask.contains(.fullScreen)
            if lastReportedFullScreen != isFullScreen {
                lastReportedFullScreen = isFullScreen
                onFullScreenChange?(isFullScreen)
            }

            observeCloseButtonIfNeeded(in: window)
            applyTrafficLightsLayout(animated: animateTrafficLights)
        }

        private func applyTrafficLightsLayout(animated: Bool) {
            guard let window, !isApplyingTrafficLights else { return }
            isApplyingTrafficLights = true
            defer { isApplyingTrafficLights = false }

            let isFullScreen = window.styleMask.contains(.fullScreen)
            let buttonTypes: [NSWindow.ButtonType] = [
                .closeButton,
                .miniaturizeButton,
                .zoomButton
            ]
            let buttons = buttonTypes.compactMap { window.standardWindowButton($0) }
            guard buttons.count == 3 else { return }

            if measuredButtonPitch == nil {
                let delta = buttons[1].frame.origin.x - buttons[0].frame.origin.x
                if delta >= 16 && delta <= 32 {
                    measuredButtonPitch = delta
                }
            }
            let pitch = measuredButtonPitch ?? WindowTrafficLightLayout.defaultButtonPitch

            if let titlebarView = buttons[0].superview,
               let titlebarContainer = titlebarView.superview,
               !isFullScreen {
                if baseTitlebarHeight == nil, titlebarContainer.frame.height > 0 {
                    baseTitlebarHeight = titlebarContainer.frame.height
                }
                let layout = WindowTrafficLightLayout.metrics(
                    tabBarLayout: tabBarLayout,
                    horizontalStyle: horizontalTabBarStyle,
                    isFloatingChrome: isFloatingChrome
                )
                let baseHeight = baseTitlebarHeight ?? titlebarContainer.frame.height
                let targetHeight = showsTrafficLights
                    ? layout.requiredTitlebarHeight(
                        baseHeight: baseHeight,
                        buttonHeight: buttons[0].frame.height
                    )
                    : baseHeight

                let shouldAnimate = animated
                    && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

                if shouldAnimate {
                    let currentHeight = titlebarContainer.frame.height
                    let workingHeight = max(currentHeight, targetHeight)
                    if abs(workingHeight - currentHeight) > 0.5 {
                        resizeTitlebar(
                            titlebarContainer,
                            titlebarView: titlebarView,
                            toHeight: workingHeight,
                            preservingScreenPositionsOf: buttons
                        )
                    }
                    let targetOrigins = buttons.enumerated().map { index, button in
                        layout.origin(
                            forButtonIndex: index,
                            buttonSize: button.frame.size,
                            buttonPitch: pitch,
                            superviewHeight: titlebarView.bounds.height,
                            isSuperviewFlipped: titlebarView.isFlipped
                        )
                    }
                    isAnimatingTrafficLights = true
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.28
                        context.timingFunction = CAMediaTimingFunction(
                            controlPoints: 0.22, 1.0, 0.36, 1.0
                        )
                        context.allowsImplicitAnimation = true
                        for (button, origin) in zip(buttons, targetOrigins) {
                            if button.frame.origin != origin {
                                button.animator().setFrameOrigin(origin)
                            }
                        }
                    } completionHandler: { [weak self] in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.isAnimatingTrafficLights = false
                            self.applyTrafficLightsLayout(animated: false)
                        }
                    }
                } else {
                    if abs(titlebarContainer.frame.height - targetHeight) > 0.5 {
                        resizeTitlebar(
                            titlebarContainer,
                            titlebarView: titlebarView,
                            toHeight: targetHeight,
                            preservingScreenPositionsOf: nil
                        )
                    }
                    for (index, button) in buttons.enumerated() {
                        let targetOrigin = layout.origin(
                            forButtonIndex: index,
                            buttonSize: button.frame.size,
                            buttonPitch: pitch,
                            superviewHeight: titlebarView.bounds.height,
                            isSuperviewFlipped: titlebarView.isFlipped
                        )
                        if button.frame.origin != targetOrigin {
                            button.setFrameOrigin(targetOrigin)
                        }
                    }
                }
            }

            // In full screen AppKit owns the traffic-light reveal on top-edge hover.
            for button in buttons {
                button.isHidden = isFullScreen ? false : !showsTrafficLights
            }
        }

        private func resizeTitlebar(
            _ titlebarContainer: NSView,
            titlebarView: NSView,
            toHeight targetHeight: CGFloat,
            preservingScreenPositionsOf buttons: [NSButton]?
        ) {
            guard let themeFrame = titlebarContainer.superview else { return }
            let deltaHeight = targetHeight - titlebarContainer.frame.height
            let newY = themeFrame.isFlipped
                ? 0
                : themeFrame.bounds.height - targetHeight
            titlebarContainer.frame = NSRect(
                x: titlebarContainer.frame.origin.x,
                y: newY,
                width: titlebarContainer.frame.width,
                height: targetHeight
            )
            titlebarView.frame = titlebarContainer.bounds
            if let buttons, !titlebarView.isFlipped, abs(deltaHeight) > 0.01 {
                for button in buttons {
                    button.setFrameOrigin(
                        NSPoint(x: button.frame.origin.x, y: button.frame.origin.y + deltaHeight)
                    )
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            model.setHostWindow(view.window)
            context.coordinator.configure(
                view.window,
                showsTrafficLights: showsTrafficLights,
                tabBarLayout: tabBarLayout,
                horizontalTabBarStyle: horizontalTabBarStyle,
                isFloatingChrome: isFloatingChrome,
                isPrivate: isPrivate,
                onFullScreenChange: { isFullScreen = $0 }
            )
            if hostWindow !== view.window {
                hostWindow = view.window
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let currentWindow = nsView.window
        guard currentWindow != nil else { return }
        if context.coordinator.window !== currentWindow {
            DispatchQueue.main.async {
                model.setHostWindow(nsView.window)
                context.coordinator.configure(
                    nsView.window,
                    showsTrafficLights: showsTrafficLights,
                    tabBarLayout: tabBarLayout,
                    horizontalTabBarStyle: horizontalTabBarStyle,
                    isFloatingChrome: isFloatingChrome,
                    isPrivate: isPrivate,
                    onFullScreenChange: { isFullScreen = $0 }
                )
                if hostWindow !== nsView.window {
                    hostWindow = nsView.window
                }
            }
        } else {
            context.coordinator.configure(
                currentWindow,
                showsTrafficLights: showsTrafficLights,
                tabBarLayout: tabBarLayout,
                horizontalTabBarStyle: horizontalTabBarStyle,
                isFloatingChrome: isFloatingChrome,
                isPrivate: isPrivate,
                onFullScreenChange: { isFullScreen = $0 }
            )
        }
    }
}
