import AppKit
import BrowserCore
import SwiftUI

extension SideAppPreset {
    func matches(_ configuredURL: URL) -> Bool {
        url.host?.lowercased() == configuredURL.host?.lowercased()
            && url.path == configuredURL.path
    }
}

struct SideAppServiceIcon: View {
    let preset: SideAppPreset
    let size: CGFloat

    static let images: [String: NSImage] = Dictionary(
        uniqueKeysWithValues: SideAppPreset.catalog.compactMap { preset in
            let bundle = Bundle.browserUIResources
            let url = bundle.url(forResource: preset.id, withExtension: "png", subdirectory: "SideApps")
                ?? bundle.url(forResource: preset.id, withExtension: "png")
            guard let url, let image = NSImage(contentsOf: url) else { return nil }
            return (preset.id, image)
        }
    )

    var body: some View {
        Group {
            if let image = Self.images[preset.id] {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: preset.symbolName)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.22))
        .accessibilityHidden(true)
    }
}
