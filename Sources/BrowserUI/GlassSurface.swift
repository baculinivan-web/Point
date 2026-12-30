import SwiftUI

private struct BrowserGlassSurface<SurfaceShape: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.browserTheme) private var theme
    let shape: SurfaceShape
    var tint: Color?
    var isInteractive = false
    var isClear = false

    func body(content: Content) -> some View {
        if !theme.usesGlass {
            content
                .background {
                    shape.fill(isInteractive ? theme.raisedSurface : Color(nsColor: theme.windowBackground))
                        .overlay { shape.fill(tint ?? .clear) }
                }
                .clipShape(shape)
        } else if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(shape)
                .overlay { shape.stroke(.separator, lineWidth: 1) }
        } else if #available(macOS 26, *) {
            content.glassEffect(glass, in: shape)
        } else {
            content
                .background(.ultraThinMaterial)
                .clipShape(shape)
        }
    }

    @available(macOS 26, *)
    private var glass: Glass {
        let style: Glass = isClear ? .clear : .regular
        let base = isInteractive ? style.interactive() : style
        return tint.map { base.tint($0) } ?? base
    }
}

private struct BrowserGlassButtonStyle: ViewModifier {
    @Environment(\.browserTheme) private var theme
    let prominent: Bool

    func body(content: Content) -> some View {
        if theme.usesGlass {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

extension View {
    func browserGlassSurface(cornerRadius: CGFloat = 20) -> some View {
        modifier(BrowserGlassSurface(shape: RoundedRectangle(cornerRadius: cornerRadius)))
    }

    func browserTintedGlass(
        cornerRadius: CGFloat = 0,
        tint: Color? = nil,
        isInteractive: Bool = false
    ) -> some View {
        modifier(
            BrowserGlassSurface(
                shape: RoundedRectangle(cornerRadius: cornerRadius),
                tint: tint,
                isInteractive: isInteractive
            )
        )
    }

    func browserInteractiveGlass(
        cornerRadius: CGFloat = 10,
        tint: Color? = nil,
        isClear: Bool = false
    ) -> some View {
        modifier(
            BrowserGlassSurface(
                shape: RoundedRectangle(cornerRadius: cornerRadius),
                tint: tint,
                isInteractive: true,
                isClear: isClear
            )
        )
    }

    func browserGlassCircle() -> some View {
        modifier(BrowserGlassSurface(shape: Circle(), isInteractive: true))
    }

    func browserGlassButtonStyle(prominent: Bool = false) -> some View {
        modifier(BrowserGlassButtonStyle(prominent: prominent))
    }
}
