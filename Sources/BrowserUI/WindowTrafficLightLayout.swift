import AppKit
import BrowserCore
import CoreGraphics

/// Deterministic geometry for macOS window traffic light buttons across every
/// chrome layout (vertical sidebar, horizontal regular, horizontal minimal,
/// pinned, and floating auto-hide).
///
/// Using absolute coordinates from the window's top-left corner eliminates
/// cumulative relative-offset drift and keeps the buttons optically centered
/// in their chrome strip across macOS releases and window resizes.
struct WindowTrafficLightLayout: Equatable {
    static let defaultButtonSize = CGSize(width: 14, height: 14)
    static let defaultButtonPitch: CGFloat = 23
    static let trailingBreathingRoom: CGFloat = 14

    let leadingX: CGFloat
    let centerYFromTop: CGFloat

    static func metrics(
        tabBarLayout: TabBarLayout,
        horizontalStyle: HorizontalTabBarStyle,
        isFloatingChrome: Bool
    ) -> WindowTrafficLightLayout {
        switch tabBarLayout {
        case .vertical:
            if isFloatingChrome {
                return WindowTrafficLightLayout(
                    leadingX: SidebarLayout.floatingInset + 14,
                    centerYFromTop: SidebarLayout.floatingInset + 19
                )
            }
            return WindowTrafficLightLayout(
                leadingX: 16,
                centerYFromTop: 19
            )

        case .horizontal:
            let topRowHeight = TopTabBarLayout.topRowHeight(for: horizontalStyle)
            if isFloatingChrome {
                return WindowTrafficLightLayout(
                    leadingX: TopTabBarLayout.floatingInset + 14,
                    centerYFromTop: TopTabBarLayout.floatingInset + topRowHeight / 2
                )
            }
            let leadingX: CGFloat = horizontalStyle == .minimal ? 16 : 15
            return WindowTrafficLightLayout(
                leadingX: leadingX,
                centerYFromTop: topRowHeight / 2
            )
        }
    }

    /// Leading spacer width inside the horizontal tab bar so controls never
    /// collide with the green zoom button.
    static func horizontalLeadingInset(
        style: HorizontalTabBarStyle,
        isFloating: Bool,
        isFullScreen: Bool,
        buttonSize: CGSize = defaultButtonSize,
        buttonPitch: CGFloat = defaultButtonPitch
    ) -> CGFloat {
        guard !isFullScreen else { return 10 }
        let layout = metrics(
            tabBarLayout: .horizontal,
            horizontalStyle: style,
            isFloatingChrome: isFloating
        )
        let localLeadingX = isFloating
            ? layout.leadingX - TopTabBarLayout.floatingInset
            : layout.leadingX
        let buttonsSpan = buttonPitch * 2 + buttonSize.width
        return ceil(localLeadingX + buttonsSpan + trailingBreathingRoom)
    }

    /// Computes the button origin in `superview` coordinates for button index
    /// `0` (close), `1` (miniaturize), or `2` (zoom).
    func origin(
        forButtonIndex index: Int,
        buttonSize: CGSize,
        buttonPitch: CGFloat,
        superviewHeight: CGFloat,
        isSuperviewFlipped: Bool
    ) -> NSPoint {
        let x = leadingX + CGFloat(index) * buttonPitch
        let topY = centerYFromTop - buttonSize.height / 2
        let y: CGFloat
        if isSuperviewFlipped {
            y = topY
        } else {
            y = superviewHeight - topY - buttonSize.height
        }
        return NSPoint(x: round(x), y: round(y))
    }

    /// Minimum `NSTitlebarContainerView` height needed so the full circular
    /// hit-test and hover-glyph region of every button stays inside the
    /// titlebar view bounds.
    func requiredTitlebarHeight(
        baseHeight: CGFloat,
        buttonHeight: CGFloat = defaultButtonSize.height
    ) -> CGFloat {
        let requiredBottom = ceil(centerYFromTop + buttonHeight / 2 + 4)
        return max(baseHeight, requiredBottom)
    }
}
