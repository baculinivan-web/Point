import SwiftUI

/// Lightweight visual tokens for non-glass hover, multi-selection, divider,
/// and private-window tint states shared by sidebar and horizontal tabs.
struct HorizontalTabSurfaceStyle {
    let colorScheme: ColorScheme
    let controlActiveState: ControlActiveState
    let isPrivate: Bool

    var activeGlassTint: Color? {
        guard isPrivate else { return nil }
        return Color.purple.opacity(colorScheme == .dark ? 0.22 : 0.14)
    }

    var hoveredTabFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.055)
    }

    var multiSelectedTabFill: Color {
        Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.15)
    }

    var dividerColor: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.14)
            : Color.black.opacity(0.12)
    }
}
