import AppKit
import BrowserCore
import Metal
import MetalKit
import SwiftUI

/// Minimalist GPU-rendered ambient silk aura backed by a compiled Metal fragment shader.
/// Falls back cleanly to a subtle SwiftUI gradient when Metal is unavailable.
private struct SideAppMetalAuraView: NSViewRepresentable {
    let isDark: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isDark: isDark)
    }

    func makeNSView(context: Context) -> NSView {
        guard let device = MTLCreateSystemDefaultDevice(),
              context.coordinator.preparePipeline(device: device)
        else {
            let fallback = NSView()
            fallback.wantsLayer = true
            fallback.layer?.backgroundColor = (isDark
                ? NSColor(srgbRed: 0.06, green: 0.065, blue: 0.08, alpha: 1)
                : NSColor(srgbRed: 0.96, green: 0.965, blue: 0.975, alpha: 1)
            ).cgColor
            return fallback
        }

        let view = MTKView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.clearColor = MTLClearColor(red: 0.055, green: 0.058, blue: 0.070, alpha: 1)
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isDark = isDark
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private struct Uniforms {
            var time: Float
            var isDark: Float
            var resolution: SIMD2<Float>
        }

        var isDark: Bool
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private let startTime = CACurrentMediaTime()

        init(isDark: Bool) {
            self.isDark = isDark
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
                descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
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

            var uniforms = Uniforms(
                time: Float(CACurrentMediaTime() - startTime),
                isDark: isDark ? 1.0 : 0.0,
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
            float2 resolution;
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
            float t = u.time * 0.42;

            // Subtle silk domain warp for smooth, organic breathing motion.
            float2 w = p;
            w.x += 0.12 * sin(p.y * 2.1 + t * 1.15);
            w.y += 0.10 * cos(p.x * 2.3 - t * 0.90);

            float2 c1 = float2(0.24 * cos(t * 0.85), 0.22 * sin(t * 0.65));
            float2 c2 = float2(-0.22 * sin(t * 0.70), 0.18 * cos(t * 0.95));
            float2 c3 = float2(0.06 * sin(t * 0.50), -0.04 * cos(t * 0.60));

            float g1 = exp(-dot(w - c1, w - c1) * 3.1);
            float g2 = exp(-dot(w - c2, w - c2) * 3.6);
            float g3 = exp(-dot(p - c3, p - c3) * 5.2) * (0.72 + 0.28 * sin(t * 1.5));

            float3 col;
            if (u.isDark > 0.5) {
                float3 base = float3(0.052, 0.056, 0.068);
                float3 mistA = float3(0.16, 0.21, 0.34);
                float3 mistB = float3(0.22, 0.18, 0.32);
                float3 core = float3(0.16, 0.18, 0.23);
                col = base + mistA * (g1 * 0.58) + mistB * (g2 * 0.52) + core * (g3 * 0.48);
                float vignette = 1.0 - smoothstep(0.35, 1.15, length(p));
                col *= mix(0.84, 1.0, vignette);
            } else {
                float3 base = float3(0.955, 0.960, 0.972);
                float3 mistA = float3(0.84, 0.89, 0.98);
                float3 mistB = float3(0.89, 0.86, 0.97);
                float3 core = float3(0.99, 0.992, 1.0);
                col = mix(base, mistA, g1 * 0.48);
                col = mix(col, mistB, g2 * 0.42);
                col = mix(col, core, g3 * 0.36);
            }

            // Fine film grain to eliminate 8-bit gradient banding.
            float grain = (hash12(in.position.xy + fract(u.time) * 100.0) - 0.5) * 0.012;
            col = clamp(col + grain, 0.0, 1.0);
            return float4(col, 1.0);
        }
        """
    }
}

/// Minimalist veil shown over a Side App while Point automates MCP connector setup,
/// hiding transient settings redirects and modal clicks. Clicking anywhere reveals the web view.
struct SideAppConnectingOverlayView: View {
    let providerName: String?
    let onReveal: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    private var titleText: String {
        if let providerName, !providerName.isEmpty {
            return BrowserLocalization.string("mcp_connecting_overlay_provider", providerName)
        }
        return BrowserLocalization.string("mcp_connecting_overlay_generic")
    }

    var body: some View {
        ZStack {
            SideAppMetalAuraView(isDark: colorScheme == .dark)
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                SideAppShimmerText(
                    text: titleText,
                    isDark: colorScheme == .dark
                )

                Text(BrowserLocalization.string("mcp_connecting_overlay_reveal_hint"))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.36) : Color.black.opacity(0.38))
                    .opacity(isHovering ? 0.9 : 0.65)
                    .animation(.easeInOut(duration: 0.2), value: isHovering)
            }
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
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
        .onTapGesture(perform: onReveal)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(titleText)
        .accessibilityHint(BrowserLocalization.string("mcp_connecting_overlay_reveal_hint"))
        .accessibilityAddTraits(.isButton)
    }
}

private struct SideAppShimmerText: View {
    let text: String
    let isDark: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let phase = shimmerPhase(for: context.date)
            let baseColor = isDark ? Color.white.opacity(0.38) : Color.black.opacity(0.34)
            let highlightColor = isDark ? Color.white.opacity(0.96) : Color.black.opacity(0.92)

            Text(text)
                .font(.system(size: 15, weight: .medium, design: .default))
                .tracking(-0.15)
                .foregroundStyle(baseColor)
                .overlay {
                    GeometryReader { proxy in
                        let width = max(proxy.size.width, 1)
                        let bandWidth = max(width * 0.52, 64)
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
        let cycleSeconds = 2.0
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycleSeconds)
        let normalized = (t < 0 ? t + cycleSeconds : t) / cycleSeconds
        let eased = normalized * normalized * (3.0 - 2.0 * normalized)
        return CGFloat(eased)
    }
}
