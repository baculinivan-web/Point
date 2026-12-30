import AppKit
import BrowserCore
import SwiftUI

extension SideAppPreset {
    var supportsPointMCP: Bool {
        aiProvider.flatMap(PointMCPProviderDescriptor.descriptor(for:)) != nil
    }
}

struct OnboardingServicePicker: View {
    @Binding var selection: SideAppPreset?

    var body: some View {
        VStack(spacing: 12) {
            row(SideAppPreset.catalog.prefix(4))
            row(SideAppPreset.catalog.dropFirst(4))
        }
    }

    private func row(_ presets: ArraySlice<SideAppPreset>) -> some View {
        HStack(spacing: 12) {
            ForEach(presets) { preset in
                let selected = selection == preset
                Button {
                    selection = preset
                } label: {
                    VStack(spacing: 8) {
                        SideAppServiceIcon(preset: preset, size: 38)
                        Text(preset.title)
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(selected ? .black : .white)
                    .frame(width: 136, height: 88)
                    .background(.white.opacity(selected ? 1 : 0.13), in: .rect(cornerRadius: 16))
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.blue)
                                .font(.system(size: 16))
                                .padding(8)
                        }
                    }
                    .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

struct OnboardingMCPArtwork: View {
    let preset: SideAppPreset

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
            Rectangle().fill(.white.opacity(0.45)).frame(width: 48, height: 2)
            Image(systemName: "link")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(.white.opacity(0.18), in: .circle)
            Rectangle().fill(.white.opacity(0.45)).frame(width: 48, height: 2)
            SideAppServiceIcon(preset: preset, size: 72)
                .frame(width: 92, height: 92)
                .background(.white, in: .rect(cornerRadius: 22))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                .padding(10)
        }
    }
}
