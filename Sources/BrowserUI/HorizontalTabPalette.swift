import BrowserCore
import SwiftUI

/// Adaptive visual styling for horizontal tabs across Light Mode, Dark Mode,
/// Private Browsing, and active/inactive window states.
struct HorizontalTabSurfaceStyle {
    let colorScheme: ColorScheme
    let controlActiveState: ControlActiveState
    let isPrivate: Bool

    var isWindowActive: Bool {
        controlActiveState != .inactive
    }

    var activeTabFill: Color {
        if isPrivate {
            return colorScheme == .dark
                ? Color(red: 0.34, green: 0.24, blue: 0.48).opacity(isWindowActive ? 0.56 : 0.36)
                : Color.white.opacity(isWindowActive ? 0.88 : 0.62)
        }
        if colorScheme == .dark {
            return Color.white.opacity(isWindowActive ? 0.165 : 0.10)
        }
        return Color.white.opacity(isWindowActive ? 0.90 : 0.64)
    }

    var activeTabBorder: LinearGradient {
        if colorScheme == .dark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(isWindowActive ? 0.24 : 0.12),
                    Color.white.opacity(isWindowActive ? 0.07 : 0.04)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [
                Color.black.opacity(isWindowActive ? 0.075 : 0.05),
                Color.black.opacity(isWindowActive ? 0.105 : 0.07)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var activeTabShadowColor: Color {
        colorScheme == .dark
            ? Color.black.opacity(isWindowActive ? 0.28 : 0.14)
            : Color.black.opacity(isWindowActive ? 0.08 : 0.04)
    }

    var hoveredTabFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.085)
            : Color.black.opacity(0.055)
    }

    var multiSelectedTabFill: Color {
        Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.15)
    }

    var omniboxFill: Color {
        if colorScheme == .dark {
            return Color.white.opacity(0.085)
        }
        return Color.white.opacity(0.76)
    }

    var omniboxHoverFill: Color {
        if colorScheme == .dark {
            return Color.white.opacity(0.13)
        }
        return Color.white.opacity(0.92)
    }

    var omniboxBorder: Color {
        if colorScheme == .dark {
            return Color.white.opacity(0.12)
        }
        return Color.black.opacity(0.09)
    }

    var dividerColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.12)
    }
}
