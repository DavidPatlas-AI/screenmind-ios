import CoreText
import SwiftUI
import UIKit

/// The display face: Frank Ruhl Libre (SIL Open Font License), bundled in `Fonts/`.
/// Registered at first use, so no Info.plist entry is needed. Falls back to the
/// system font if the file is missing.
enum BrandFont {
    static let postScriptName: String? = {
        guard let url = Bundle.main.url(forResource: "FrankRuhlLibre", withExtension: "ttf", subdirectory: "Fonts")
                ?? Bundle.main.url(forResource: "FrankRuhlLibre", withExtension: "ttf"),
              let provider = CGDataProvider(url: url as CFURL),
              let font = CGFont(provider) else { return nil }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(font, &error)
        return font.postScriptName as String?
    }()

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        guard let name = postScriptName else { return .system(size: size, weight: .bold) }
        return .custom(name, size: size, relativeTo: style).weight(.bold)
    }
}

/// The colored world behind every screen. Glass needs color behind it to read as glass;
/// flat cream made it look like grey plastic. Static, drawn once, no motion.
struct Atmosphere: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.05, green: 0.07, blue: 0.10), Color(red: 0.04, green: 0.12, blue: 0.11)]
                        : [Color(red: 0.98, green: 0.95, blue: 0.91), Color(red: 0.90, green: 0.95, blue: 0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                blob(dark ? Color(red: 0.16, green: 0.42, blue: 0.38) : Color(red: 0.62, green: 0.88, blue: 0.80),
                     size: w * 1.1, x: w * 0.85, y: h * 0.10, opacity: dark ? 0.55 : 0.65)
                blob(dark ? Color(red: 0.32, green: 0.22, blue: 0.52) : Color(red: 0.98, green: 0.78, blue: 0.68),
                     size: w * 1.0, x: w * 0.05, y: h * 0.38, opacity: dark ? 0.45 : 0.55)
                blob(dark ? Color(red: 0.10, green: 0.30, blue: 0.44) : Color(red: 0.80, green: 0.76, blue: 0.97),
                     size: w * 1.2, x: w * 0.75, y: h * 0.78, opacity: dark ? 0.40 : 0.45)
            }
            .frame(width: w, height: h)
        }
        .drawingGroup()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func blob(_ color: Color, size: CGFloat, x: CGFloat, y: CGFloat, opacity: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(opacity), color.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
            .position(x: x, y: y)
    }
}

extension View {
    /// The shared colored background. Reduce Transparency keeps the plain canvas.
    func atmosphere() -> some View { modifier(AtmosphereBackground()) }
}

struct AtmosphereBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(NativeTheme.canvas)
        } else {
            content.background { Atmosphere() }
        }
    }
}
