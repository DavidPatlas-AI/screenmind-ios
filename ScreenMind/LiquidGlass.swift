import SwiftUI
import UIKit

/// Liquid Glass for cards, the tab bar and sheets.
///
/// iOS 26 and later use the system glass (`glassEffect`). iOS 17 to 25 get a layered
/// fallback: a translucent material, a soft tint, a rim light, and a specular sheen
/// that slides with the phone's tilt. Reduce Transparency swaps the glass for a solid
/// surface. Reduce Motion and Low Power Mode keep the sheen still.
struct LiquidGlass<S: InsettableShape>: ViewModifier {
    var shape: S
    var tint: Color? = nil
    var interactive = false
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(NativeTheme.surface, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        } else {
            glass(content)
        }
    }

    @ViewBuilder private func glass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(systemGlass, in: shape)
                .overlay(GlassSheen(shape: shape, strength: 0.45).allowsHitTesting(false))
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var systemGlass: Glass {
        var value = Glass.regular
        if let tint { value = value.tint(tint.opacity(0.18)) }
        if interactive { value = value.interactive() }
        return value
    }
    #endif

    private func fallback(_ content: Content) -> some View {
        let dark = scheme == .dark
        return content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(
                        LinearGradient(
                            colors: [
                                (tint ?? NativeTheme.accent).opacity(dark ? 0.16 : 0.08),
                                Color.white.opacity(dark ? 0.02 : 0.22)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay(GlassSheen(shape: shape, strength: 1).allowsHitTesting(false))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(dark ? 0.32 : 0.85),
                            Color.white.opacity(dark ? 0.04 : 0.18),
                            Color.white.opacity(dark ? 0.14 : 0.45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            )
    }
}

/// A specular highlight that follows the device tilt. One shared motion manager drives
/// every sheen, so a screen full of cards still reads the gyroscope once.
struct GlassSheen<S: Shape>: View {
    var shape: S
    var strength: Double
    @ObservedObject private var tilt = DeviceTilt.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let still = reduce || MotionGate.quiet
        // Roll and pitch are clamped to ±0.3 rad; map them to ±1.
        let x = still ? 0 : Double(tilt.roll) / 0.3
        let y = still ? 0 : Double(tilt.pitch) / 0.3
        let peak = (scheme == .dark ? 0.16 : 0.34) * strength
        let center = UnitPoint(x: 0.22 - x * 0.32, y: 0.06 - y * 0.22)
        ZStack {
            shape.fill(
                RadialGradient(
                    colors: [Color.white.opacity(peak), Color.white.opacity(0)],
                    center: center,
                    startRadius: 2,
                    endRadius: 190
                )
            )
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: max(0, 0.30 + x * 0.18)),
                        .init(color: Color.white.opacity(peak * 0.42), location: max(0.01, min(0.98, 0.40 + x * 0.18))),
                        .init(color: .clear, location: min(1, 0.52 + x * 0.18))
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
        .accessibilityHidden(true)
        .onAppear { DeviceTilt.shared.retain() }
        .onDisappear { DeviceTilt.shared.release() }
    }
}

extension View {
    /// A rounded Liquid Glass card.
    func liquidGlass(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LiquidGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint, interactive: interactive))
    }

    /// A capsule of Liquid Glass, for input bars and pills.
    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(LiquidGlass(shape: Capsule(style: .continuous), tint: tint, interactive: interactive))
    }

    /// Sheets get a glass backdrop on iOS 17 to 25. iOS 26 sheets are already glass.
    func glassSheet() -> some View { modifier(GlassSheetStyle()) }
}

struct GlassSheetStyle: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else if reduceTransparency {
            content
        } else {
            content
                .presentationBackground {
                    ZStack {
                        Rectangle().fill(.regularMaterial)
                        GlassSheen(shape: Rectangle(), strength: 0.8)
                    }
                }
                .presentationCornerRadius(30)
        }
    }
}

/// A moving sheen over the system tab bar on iOS 17 to 25. On iOS 26 the tab bar is
/// already Liquid Glass, so this draws nothing. It never takes touches.
struct TabBarGlassSheen: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if #available(iOS 26.0, *) {
            Color.clear.frame(width: 0, height: 0)
        } else if reduceTransparency {
            Color.clear.frame(width: 0, height: 0)
        } else {
            GeometryReader { proxy in
                let inset = proxy.safeAreaInsets.bottom
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0), Color.white.opacity(scheme == .dark ? 0.28 : 0.9), Color.white.opacity(0)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 0.75)
                    GlassSheen(shape: Rectangle(), strength: 0.55)
                }
                .frame(height: 49 + inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: inset)
            }
            .ignoresSafeArea(.keyboard)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
