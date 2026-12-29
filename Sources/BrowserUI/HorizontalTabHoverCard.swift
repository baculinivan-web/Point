import BrowserCore
import SwiftUI

/// Floating Liquid Glass preview card displayed below a hovered horizontal tab
/// after a short dwell delay. Non-hit-testing so it never intercepts clicks or
/// steals pointer focus.
struct HorizontalTabHoverCard: View {
    let tab: BrowserTab
    let anchorFrame: CGRect
    let containerWidth: CGFloat

    private let cardWidth: CGFloat = 256

    var body: some View {
        let clampedX = min(
            max(anchorFrame.midX - cardWidth / 2, 10),
            max(10, containerWidth - cardWidth - 10)
        )
        let originY = anchorFrame.maxY + 8

        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                TabFavicon(tab: tab, size: 18)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    if let host = displayHost {
                        HStack(spacing: 4) {
                            if tab.url?.scheme == "https" {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            Text(host)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            if !statusBadges.isEmpty {
                HStack(spacing: 5) {
                    ForEach(statusBadges) { badge in
                        HStack(spacing: 3.5) {
                            Image(systemName: badge.symbol)
                                .font(.system(size: 9, weight: .semibold))
                            Text(badge.label)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(badge.tint)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(badge.tint.opacity(0.13), in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(width: cardWidth, alignment: .leading)
        .browserGlassSurface(cornerRadius: 12)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.primary.opacity(0.10), lineWidth: 0.75)
        }
        .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        .offset(x: clampedX, y: originY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var displayHost: String? {
        if let domain = tab.domain, !domain.isEmpty {
            return domain
        }
        if tab.isSettings {
            return BrowserLocalization.string("settings_title")
        }
        return nil
    }

    private var statusBadges: [StatusBadge] {
        var badges: [StatusBadge] = []
        if tab.isPinned {
            badges.append(
                StatusBadge(
                    id: "pinned",
                    symbol: "pin.fill",
                    label: BrowserLocalization.string("tab_status_pinned"),
                    tint: .secondary
                )
            )
        }
        if let playback = tab.mediaPlayback {
            badges.append(
                StatusBadge(
                    id: "audio",
                    symbol: playback.isPlaying ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    label: BrowserLocalization.string(
                        playback.isPlaying ? "tab_status_audio_playing" : "tab_status_audio_muted"
                    ),
                    tint: playback.isPlaying ? .accentColor : .secondary
                )
            )
        }
        if tab.hasCameraCapture || tab.hasMicrophoneCapture {
            badges.append(
                StatusBadge(
                    id: "capture",
                    symbol: "video.fill",
                    label: BrowserLocalization.string("camera_or_mic_active"),
                    tint: .red
                )
            )
        }
        if tab.lifecycleState == .crashed {
            badges.append(
                StatusBadge(
                    id: "crashed",
                    symbol: "exclamationmark.triangle.fill",
                    label: BrowserLocalization.string("tab_status_crashed"),
                    tint: .orange
                )
            )
        } else if tab.lifecycleState == .evicted || tab.lifecycleState == .suspended {
            badges.append(
                StatusBadge(
                    id: "sleeping",
                    symbol: "moon.fill",
                    label: BrowserLocalization.string("tab_status_sleeping"),
                    tint: .secondary
                )
            )
        }
        return badges
    }

    private struct StatusBadge: Identifiable {
        let id: String
        let symbol: String
        let label: String
        let tint: Color
    }
}
