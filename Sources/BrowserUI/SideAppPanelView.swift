import AppKit
import BrowserCore
import BrowserEngine
import SwiftUI

/// Control-free, full-height Side App web pane that adapts to both the
/// Glass Window Frame (rounded card) and edge-to-edge layouts.
struct SideAppPanelView: View {
    let app: BrowserSideApp
    let isFramed: Bool

    private let mcp = PointMCPService.shared

    var body: some View {
        VStack(spacing: isFramed ? 8 : 0) {
            if mcp.shouldShowSignInBanner, let provider = mcp.awaitingSignInProvider {
                SideAppSignInBannerView(
                    providerName: provider.displayName,
                    isFramed: isFramed,
                    onConnect: {
                        mcp.continueAfterSignIn()
                    },
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.24)) {
                            mcp.cancelSignInWait()
                        }
                    }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            webPane
        }
        .animation(.easeOut(duration: 0.38), value: mcp.shouldShowAutoConnectOverlay)
        .animation(.easeOut(duration: 0.28), value: mcp.shouldShowSignInBanner)
        .animation(.easeInOut(duration: 0.32), value: mcp.autoConnectOverlayState)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(app.displayTitle)
    }

    private var webPane: some View {
        ZStack {
            if let engine = app.engine {
                WKWebViewHost(
                    webView: engine.webView,
                    onSwipeBack: { false },
                    onSwipeForward: { false }
                )
            } else {
                Color(nsColor: .textBackgroundColor)
            }

            if mcp.shouldShowAutoConnectOverlay {
                SideAppConnectingOverlayView(
                    state: mcp.autoConnectOverlayState,
                    onReveal: {
                        withAnimation(.easeOut(duration: 0.36)) {
                            mcp.revealAutoConnectOverlay()
                        }
                    },
                    onBeginSignIn: {
                        withAnimation(.easeOut(duration: 0.32)) {
                            mcp.beginSignInFlow()
                        }
                    },
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.28)) {
                            mcp.cancelSignInWait()
                        }
                    },
                    onCopyURL: {
                        mcp.copyCapabilityURL()
                    },
                    onRetry: {
                        mcp.retryLastAutoConnect()
                    }
                )
                .transition(
                    .asymmetric(
                        insertion: .opacity,
                        removal: .opacity.combined(with: .scale(scale: 1.03))
                    )
                )
                .zIndex(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .clipShape(
            RoundedRectangle(
                cornerRadius: isFramed ? GlassWindowFrameLayout.pageCornerRadius : 0,
                style: .continuous
            )
        )
        .overlay(alignment: .leading) {
            if !isFramed {
                Rectangle()
                    .fill(.separator.opacity(0.6))
                    .frame(width: 0.75)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: isFramed ? GlassWindowFrameLayout.pageCornerRadius : 0,
                style: .continuous
            )
            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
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

struct SideAppResizeHandle: View {
    let width: CGFloat
    let onResize: (CGFloat) -> Void
    let onCommit: (CGFloat) -> Void

    @State private var widthAtDragStart: CGFloat?
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(.clear)
            .frame(width: SideAppSettings.resizeHandleWidth)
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
                        // Dragging left widens a trailing-edge panel.
                        onResize(start - value.translation.width)
                    }
                    .onEnded { value in
                        let start = widthAtDragStart ?? width
                        onCommit(start - value.translation.width)
                        widthAtDragStart = nil
                        if isHovering {
                            NSCursor.resizeLeftRight.set()
                        } else {
                            NSCursor.arrow.set()
                        }
                    }
            )
            .accessibilityLabel(BrowserLocalization.string("side_apps_resize"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    onCommit(width + 24)
                case .decrement:
                    onCommit(width - 24)
                @unknown default:
                    break
                }
            }
    }
}

struct SideAppSignInBannerView: View {
    let providerName: String
    let isFramed: Bool
    let onConnect: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)

            Text(BrowserLocalization.string("mcp_signin_banner_waiting", providerName))
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(BrowserLocalization.string("mcp_signin_banner_connect"), action: onConnect)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            Button(action: onCancel) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(BrowserLocalization.string("cancel"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background {
            if isFramed {
                RoundedRectangle(cornerRadius: GlassWindowFrameLayout.pageCornerRadius, style: .continuous)
                    .fill(BrowserMaterial(.thinMaterial))
                    .overlay(
                        RoundedRectangle(cornerRadius: GlassWindowFrameLayout.pageCornerRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            } else {
                Rectangle()
                    .fill(BrowserMaterial(.regularMaterial))
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(.separator.opacity(0.6))
                            .frame(height: 0.75)
                    }
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(.separator.opacity(0.6))
                            .frame(width: 0.75)
                    }
            }
        }
        .shadow(
            color: .black.opacity(isFramed ? 0.10 : 0),
            radius: isFramed ? 6 : 0,
            y: isFramed ? 2 : 0
        )
    }
}

struct SideAppIconView: View {
    let app: BrowserSideApp
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(.quaternary)

            if let preset = SideAppPreset.catalog.first(where: { $0.matches(app.url) }) {
                SideAppServiceIcon(preset: preset, size: size * 0.8)
            } else if let favicon = app.favicon {
                FaviconArtwork(image: favicon)
                    .padding(size * 0.14)
            } else {
                Image(systemName: app.fallbackSymbolName)
                    .font(.system(size: size * 0.52, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}
