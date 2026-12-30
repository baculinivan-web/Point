import AppKit
import BrowserCore
import Metal
import MetalKit
import SwiftUI

private enum SideAppAuraMode: Float {
    case connecting = 0
    case succeeded = 1
    case needsAttention = 2
}

/// Translucent GPU-rendered ambient silk aura with twinkling starlight sparkles.
/// Layered above native macOS vibrancy so the blurred backdrop feels alive without exposing transient UI flicker.
private struct SideAppMetalAuraView: NSViewRepresentable {
    let isDark: Bool
    let mode: SideAppAuraMode

    func makeCoordinator() -> Coordinator {
        Coordinator(isDark: isDark, mode: mode)
    }

    func makeNSView(context: Context) -> NSView {
        guard let device = MTLCreateSystemDefaultDevice(),
              context.coordinator.preparePipeline(device: device)
        else {
            let fallback = NSView()
            fallback.wantsLayer = true
            fallback.layer?.backgroundColor = (isDark
                ? NSColor(srgbRed: 0.06, green: 0.065, blue: 0.08, alpha: 0.86)
                : NSColor(srgbRed: 0.96, green: 0.965, blue: 0.975, alpha: 0.86)
            ).cgColor
            return fallback
        }

        let view = MTKView(frame: .zero, device: device)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isDark = isDark
        context.coordinator.setMode(mode)
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private struct Uniforms {
            var time: Float
            var isDark: Float
            var mode: Float
            var stateElapsed: Float
            var resolution: SIMD2<Float>
            var padding: SIMD2<Float> = .zero
        }

        var isDark: Bool
        private var currentMode: SideAppAuraMode
        private var modeChangedAt = CACurrentMediaTime()
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private let startTime = CACurrentMediaTime()

        init(isDark: Bool, mode: SideAppAuraMode) {
            self.isDark = isDark
            self.currentMode = mode
        }

        func setMode(_ newMode: SideAppAuraMode) {
            guard newMode != currentMode else { return }
            currentMode = newMode
            modeChangedAt = CACurrentMediaTime()
        }

        func preparePipeline(device: MTLDevice) -> Bool {
            guard let queue = device.makeCommandQueue() else { return false }
            do {
                let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
                guard let vertexFn = library.makeFunction(name: "sideAppAuraVertex"),
                      let fragmentFn = library.makeFunction(name: "sideAppAuraFragment")
                else { return false }

                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = vertexFn
                descriptor.fragmentFunction = fragmentFn
                let attachment = descriptor.colorAttachments[0]
                attachment?.pixelFormat = .bgra8Unorm
                attachment?.isBlendingEnabled = true
                attachment?.sourceRGBBlendFactor = .sourceAlpha
                attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment?.sourceAlphaBlendFactor = .one
                attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
                commandQueue = queue
                return true
            } catch {
                return false
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipelineState,
                  let commandQueue,
                  let drawable = view.currentDrawable,
                  let passDescriptor = view.currentRenderPassDescriptor,
                  let commandBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor)
            else { return }

            let size = view.drawableSize
            guard size.width > 0, size.height > 0 else {
                encoder.endEncoding()
                return
            }

            let now = CACurrentMediaTime()
            var uniforms = Uniforms(
                time: Float(now - startTime),
                isDark: isDark ? 1.0 : 0.0,
                mode: currentMode.rawValue,
                stateElapsed: Float(max(0, now - modeChangedAt)),
                resolution: SIMD2<Float>(Float(size.width), Float(size.height))
            )

            encoder.setRenderPipelineState(pipelineState)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        private static let shaderSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
        };

        struct Uniforms {
            float time;
            float isDark;
            float mode;
            float stateElapsed;
            float2 resolution;
            float2 padding;
        };

        vertex VertexOut sideAppAuraVertex(uint vertexID [[vertex_id]]) {
            float2 pos[3] = {
                float2(-1.0, -1.0),
                float2( 3.0, -1.0),
                float2(-1.0,  3.0)
            };
            VertexOut out;
            out.position = float4(pos[vertexID], 0.0, 1.0);
            out.uv = pos[vertexID] * 0.5 + 0.5;
            return out;
        }

        static float hash12(float2 p) {
            float3 p3 = fract(float3(p.xyx) * 0.1031);
            p3 += dot(p3, p3.yzx + 33.33);
            return fract((p3.x + p3.y) * p3.z);
        }

        fragment float4 sideAppAuraFragment(
            VertexOut in [[stage_in]],
            constant Uniforms &u [[buffer(0)]]
        ) {
            float2 uv = in.uv;
            float aspect = u.resolution.x / max(u.resolution.y, 1.0);
            float2 p = (uv - 0.5) * float2(aspect, 1.0);
            float t = u.time * 0.72;

            // Lively organic silk warp.
            float2 w = p;
            w.x += 0.16 * sin(p.y * 2.5 + t * 1.25) + 0.05 * cos(p.x * 3.8 - t * 0.9);
            w.y += 0.14 * cos(p.x * 2.7 - t * 1.05) + 0.05 * sin(p.y * 3.4 + t * 1.1);

            float2 c1 = float2(0.28 * cos(t * 0.90), 0.26 * sin(t * 0.72));
            float2 c2 = float2(-0.26 * sin(t * 0.78), 0.22 * cos(t * 1.02));
            float2 c3 = float2(0.10 * sin(t * 0.65), -0.08 * cos(t * 0.85));

            float g1 = exp(-dot(w - c1, w - c1) * 2.5);
            float g2 = exp(-dot(w - c2, w - c2) * 3.0);
            float g3 = exp(-dot(p - c3, p - c3) * 4.4) * (0.72 + 0.28 * sin(t * 1.9));

            // Expanding celebratory light ring on success.
            float successPulse = 0.0;
            if (u.mode > 0.5 && u.mode < 1.5) {
                float r = length(p);
                float waveRadius = u.stateElapsed * 0.95;
                float ring = exp(-pow(r - waveRadius, 2.0) * 32.0) * exp(-u.stateElapsed * 1.45);
                float centerGlow = exp(-r * r * 6.0) * exp(-u.stateElapsed * 1.1);
                successPulse = ring * 0.75 + centerGlow * 0.55;
            }

            // Palette by mode (connecting / succeeded / needsAttention).
            float3 mistA;
            float3 mistB;
            float3 core;
            float3 sparkleTint;

            if (u.mode > 1.5) {
                // Warm amber/rose glow for guidance/error.
                mistA = u.isDark > 0.5 ? float3(0.36, 0.22, 0.14) : float3(0.98, 0.88, 0.80);
                mistB = u.isDark > 0.5 ? float3(0.30, 0.15, 0.20) : float3(0.97, 0.84, 0.86);
                core  = u.isDark > 0.5 ? float3(0.24, 0.18, 0.15) : float3(1.0, 0.96, 0.92);
                sparkleTint = u.isDark > 0.5 ? float3(1.0, 0.88, 0.74) : float3(0.75, 0.45, 0.22);
            } else if (u.mode > 0.5) {
                // Fresh emerald/mint silk on success.
                mistA = u.isDark > 0.5 ? float3(0.12, 0.34, 0.28) : float3(0.78, 0.96, 0.89);
                mistB = u.isDark > 0.5 ? float3(0.14, 0.28, 0.36) : float3(0.82, 0.94, 0.98);
                core  = u.isDark > 0.5 ? float3(0.22, 0.42, 0.34) : float3(0.94, 1.0, 0.97);
                sparkleTint = u.isDark > 0.5 ? float3(0.78, 1.0, 0.90) : float3(0.15, 0.58, 0.42);
            } else {
                // Lively iridescent sapphire / lavender mist while connecting.
                mistA = u.isDark > 0.5 ? float3(0.19, 0.27, 0.46) : float3(0.80, 0.88, 0.99);
                mistB = u.isDark > 0.5 ? float3(0.29, 0.21, 0.42) : float3(0.88, 0.83, 0.98);
                core  = u.isDark > 0.5 ? float3(0.20, 0.24, 0.32) : float3(0.98, 0.99, 1.0);
                sparkleTint = u.isDark > 0.5 ? float3(0.88, 0.93, 1.0) : float3(0.34, 0.44, 0.68);
            }

            float3 col;
            if (u.isDark > 0.5) {
                float3 base = float3(0.055, 0.060, 0.075);
                col = base + mistA * (g1 * 0.72) + mistB * (g2 * 0.64) + core * (g3 * 0.52);
                col += sparkleTint * (successPulse * 0.45);
                float vignette = 1.0 - smoothstep(0.38, 1.18, length(p));
                col *= mix(0.85, 1.0, vignette);
            } else {
                float3 base = float3(0.955, 0.962, 0.978);
                col = mix(base, mistA, g1 * 0.58);
                col = mix(col, mistB, g2 * 0.50);
                col = mix(col, core, g3 * 0.42);
                col = mix(col, float3(1.0), successPulse * 0.42);
            }

            float grain = (hash12(in.position.xy + fract(u.time) * 100.0) - 0.5) * 0.014;
            col = clamp(col + grain, 0.0, 1.0);
            float alpha = u.isDark > 0.5 ? 0.84 : 0.82;
            return float4(col, alpha);
        }
        """
    }
}

/// Lively translucent blur + Metal sparkle veil shown over a Side App during MCP auto-connect,
/// with a celebratory success animation and actionable guidance on error.
struct SideAppConnectingOverlayView: View {
    let state: PointMCPAutoConnectOverlayState
    let onReveal: () -> Void
    let onBeginSignIn: () -> Void
    let onCancel: () -> Void
    let onCopyURL: () -> Bool
    let onRetry: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var successAppeared = false
    @State private var copiedFeedback = false

    private var auraMode: SideAppAuraMode {
        switch state {
        case .hidden, .connecting, .signInRequired: .connecting
        case .succeeded: .succeeded
        case .needsAttention: .needsAttention
        }
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(BrowserMaterial(.ultraThinMaterial))
                .allowsHitTesting(false)

            SideAppMetalAuraView(
                isDark: colorScheme == .dark,
                mode: auraMode
            )
            .allowsHitTesting(false)

            // Background click reveals the underlying web view (or starts sign-in when prompted).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    if case .signInRequired = state {
                        onBeginSignIn()
                    } else {
                        onReveal()
                    }
                }

            content
                .padding(.horizontal, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { hovering in
            isHovering = hovering
            if case .needsAttention = state { return }
            if case .signInRequired = state { return }
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHovering {
                isHovering = false
                NSCursor.pop()
            }
        }
        .onChange(of: state) { _, newState in
            if case .succeeded = newState {
                successAppeared = false
                withAnimation(.spring(response: 0.44, dampingFraction: 0.68)) {
                    successAppeared = true
                }
            } else {
                successAppeared = false
            }
        }
        .onAppear {
            if case .succeeded = state {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.68)) {
                    successAppeared = true
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .hidden:
            EmptyView()

        case .connecting(let providerName):
            VStack(spacing: 10) {
                SideAppShimmerText(
                    text: BrowserLocalization.string("mcp_connecting_overlay_provider", providerName),
                    isDark: colorScheme == .dark
                )

                Text(BrowserLocalization.string("mcp_connecting_overlay_reveal_hint"))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.42) : Color.black.opacity(0.42))
                    .opacity(isHovering ? 0.95 : 0.72)
                    .animation(.easeInOut(duration: 0.2), value: isHovering)
            }
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))

        case .signInRequired(let providerName):
            VStack(spacing: 14) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.92) : Color.accentColor)

                Text(BrowserLocalization.string("mcp_overlay_signin_title", providerName))
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.90))

                Text(BrowserLocalization.string("mcp_overlay_signin_detail", providerName))
                    .font(.system(size: 12.5))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.70) : Color.black.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 8) {
                    Button(action: onBeginSignIn) {
                        Text(BrowserLocalization.string("mcp_overlay_signin_button", providerName))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    Button(BrowserLocalization.string("cancel"), action: onCancel)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: 290)
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.56))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                                lineWidth: 0.75
                            )
                    )
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96)))

        case .succeeded(let providerName, let alreadyConnected):
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.green.opacity(colorScheme == .dark ? 0.18 : 0.14))
                        .frame(width: 48, height: 48)
                        .scaleEffect(successAppeared ? 1.0 : 0.5)

                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(colorScheme == .dark ? Color(red: 0.45, green: 0.95, blue: 0.72) : Color(red: 0.10, green: 0.56, blue: 0.36))
                        .scaleEffect(successAppeared ? 1.0 : 0.35)
                        .opacity(successAppeared ? 1 : 0)
                }

                Text(
                    BrowserLocalization.string(
                        alreadyConnected ? "mcp_overlay_already_connected" : "mcp_overlay_connected",
                        providerName
                    )
                )
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.15)
                .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.88))
                .opacity(successAppeared ? 1 : 0)
                .offset(y: successAppeared ? 0 : 6)
            }
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.94)))

        case .needsAttention(_, let title, let guidance):
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.orange.opacity(0.92) : Color.orange)

                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.95) : Color.black.opacity(0.90))

                Text(guidance)
                    .font(.system(size: 12.5))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.70) : Color.black.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)

                Text(BrowserLocalization.string("mcp_overlay_url_ready_hint"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.55))
                    .multilineTextAlignment(.center)

                VStack(spacing: 8) {
                    Button(action: onReveal) {
                        Text(BrowserLocalization.string("mcp_overlay_show_page"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)

                    HStack(spacing: 8) {
                        Button {
                            if onCopyURL() {
                                copiedFeedback = true
                                Task { @MainActor in
                                    try? await Task.sleep(for: .seconds(1.5))
                                    copiedFeedback = false
                                }
                            }
                        } label: {
                            Label(
                                BrowserLocalization.string(
                                    copiedFeedback ? "mcp_url_copied_short" : "mcp_copy_url"
                                ),
                                systemImage: copiedFeedback ? "checkmark" : "doc.on.doc"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button(action: onRetry) {
                            Label(
                                BrowserLocalization.string("mcp_overlay_retry"),
                                systemImage: "arrow.clockwise"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: 290)
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black.opacity(0.32) : Color.white.opacity(0.56))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08),
                                lineWidth: 0.75
                            )
                    )
            )
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}

private struct SideAppShimmerText: View {
    let text: String
    let isDark: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let phase = shimmerPhase(for: context.date)
            let baseColor = isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.36)
            let highlightColor = isDark ? Color.white.opacity(0.98) : Color.black.opacity(0.94)

            Text(text)
                .font(.system(size: 15, weight: .medium, design: .default))
                .tracking(-0.15)
                .foregroundStyle(baseColor)
                .overlay {
                    GeometryReader { proxy in
                        let width = max(proxy.size.width, 1)
                        let bandWidth = max(width * 0.56, 72)
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: highlightColor, location: 0.5),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: bandWidth)
                        .offset(x: -bandWidth + (width + bandWidth * 2) * phase)
                    }
                    .mask(
                        Text(text)
                            .font(.system(size: 15, weight: .medium, design: .default))
                            .tracking(-0.15)
                    )
                }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func shimmerPhase(for date: Date) -> CGFloat {
        let cycleSeconds = 1.85
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycleSeconds)
        let normalized = (t < 0 ? t + cycleSeconds : t) / cycleSeconds
        let eased = normalized * normalized * (3.0 - 2.0 * normalized)
        return CGFloat(eased)
    }
}
