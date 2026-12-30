import AppKit
import BrowserCore
import SwiftUI

struct BrowserTheme: Equatable {
    static let defaultsKey = "BrowserTheme"
    static let solidColorDefaultsKey = "BrowserSolidColor"
    static let unsetColor = -1
    static let white = 0xFFFFFF
    static let black = 0x000000
    static let glass = Self()

    enum Mode: String, CaseIterable, Identifiable {
        case glass
        case solid

        var id: Self { self }
        var titleKey: String { "browser_theme_\(rawValue)" }
        var title: String { BrowserLocalization.string(titleKey) }
    }

    let mode: Mode
    let solidColor: Int

    init(storedMode: String = Mode.glass.rawValue, storedColor: Int = unsetColor) {
        let isLegacySolid = storedMode == "white" || storedMode == "black"
        mode = Mode(rawValue: storedMode) ?? (isLegacySolid ? .solid : .glass)
        if (Self.black...Self.white).contains(storedColor) {
            solidColor = storedColor
        } else {
            solidColor = storedMode == "black" ? Self.black : Self.white
        }
    }

    var usesGlass: Bool { mode == .glass }

    var colorScheme: ColorScheme? {
        guard !usesGlass else { return nil }
        let rgb = solidBackground
        let luminance = 0.2126 * Self.linearComponent(rgb.redComponent)
            + 0.7152 * Self.linearComponent(rgb.greenComponent)
            + 0.0722 * Self.linearComponent(rgb.blueComponent)
        return luminance > 0.179 ? .light : .dark
    }

    var windowBackground: NSColor {
        usesGlass ? .clear : solidBackground
    }

    var raisedSurface: Color {
        let isDark = colorScheme == .dark
        let background = solidBackground
        let foreground = isDark ? NSColor.white : NSColor.black
        return Color(nsColor: background.blended(withFraction: isDark ? 0.15 : 0.08, of: foreground) ?? background)
    }

    var solidBackground: NSColor {
        NSColor(
            srgbRed: CGFloat((solidColor >> 16) & 0xFF) / 255,
            green: CGFloat((solidColor >> 8) & 0xFF) / 255,
            blue: CGFloat(solidColor & 0xFF) / 255,
            alpha: 1
        )
    }

    static func storedColor(_ color: Color) -> Int? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let red = Int((rgb.redComponent * 255).rounded())
        let green = Int((rgb.greenComponent * 255).rounded())
        let blue = Int((rgb.blueComponent * 255).rounded())
        return (red << 16) | (green << 8) | blue
    }

    private static func linearComponent(_ component: CGFloat) -> CGFloat {
        if component <= 0.04045 {
            return component / 12.92
        }
        return pow((component + 0.055) / 1.055, 2.4)
    }
}

extension EnvironmentValues {
    @Entry var browserTheme = BrowserTheme.glass
}

struct BrowserMaterial: ShapeStyle {
    let material: Material

    init(_ material: Material) {
        self.material = material
    }

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        let theme = environment.browserTheme
        if theme.usesGlass {
            return AnyShapeStyle(material)
        }
        return AnyShapeStyle(theme.raisedSurface)
    }
}
