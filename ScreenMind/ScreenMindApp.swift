import SwiftUI
import UIKit
@main struct ScreenMindApp: App {
    init() {
        FirstRunTourStore.applyLaunchArguments()
        UITestLaunch.configureCloudForTests()
    }
    @StateObject private var library = NativeLibrary()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            NativeHome().environmentObject(library)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
                .tint(NativeTheme.accent)
                .preferredColorScheme(UITestLaunch.colorScheme ?? .dark)
                .modifier(UITestLaunch.DynamicType())
                .task { await library.start() }
                .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await library.start() } } }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                    Task { await library.captureForegroundScreenshot() }
                }
        }
    }
}
enum GlassTabBar {
    static func install() {
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.shadowColor = .clear
        appearance.backgroundImage = capsule()
        let item = UITabBarItemAppearance()
        let idle = UIColor.white.withAlphaComponent(0.72)
        let lime = UIColor(red: 0.839, green: 1, blue: 0.239, alpha: 1)
        let font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        item.normal.titleTextAttributes = [.foregroundColor: idle, .font: font]
        item.selected.titleTextAttributes = [.foregroundColor: lime, .font: UIFont.systemFont(ofSize: 10, weight: .bold)]
        appearance.stackedLayoutAppearance = item
        appearance.inlineLayoutAppearance = item
        appearance.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    private static func capsule() -> UIImage {
        let canvas = CGSize(width: 390, height: 72)
        let renderer = UIGraphicsImageRenderer(size: canvas)
        let image = renderer.image { _ in
            let rect = CGRect(x: 12, y: 4, width: canvas.width - 24, height: canvas.height - 10)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.height / 2)
            // Nearly opaque: at 0.82 the photos under the bar showed through the labels.
            UIColor(red: 0.06, green: 0.08, blue: 0.16, alpha: 0.96).setFill()
            path.fill()
            UIColor.white.withAlphaComponent(0.16).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        return image.resizableImage(withCapInsets: UIEdgeInsets(top: 30, left: 36, bottom: 30, right: 36), resizingMode: .stretch)
    }
}

enum NativeTheme {
    /// Aurora Dark is the only appearance. Both trait branches stay on the same ink so a forced light screenshot cannot fall back to cream.
    static let accent = Color(red: 0.769, green: 0.710, blue: 0.992) // #C4B5FD
    static let accentFill = Color(red: 0.486, green: 0.227, blue: 0.929) // #7C3AED
    static let canvas = Color(red: 0.016, green: 0.024, blue: 0.051) // #04060D
    static let surface = Color.white.opacity(0.06)
    static let ink = Color.white
    static let secondary = Color(red: 0.78, green: 0.75, blue: 0.90)
    static let hairline = Color.white.opacity(0.14)
    static let mint = Color.white.opacity(0.08)
    static let violet = Color(red: 0.545, green: 0.361, blue: 0.965)
    static let pink = Color(red: 0.925, green: 0.282, blue: 0.600)
    static let teal = Color(red: 0.369, green: 0.918, blue: 0.831)
    static let cyan = Color(red: 0.404, green: 0.910, blue: 0.976)
    static let lime = Color(red: 0.839, green: 1.0, blue: 0.239) // #D6FF3D

    static var brand: LinearGradient {
        LinearGradient(colors: [violet, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Lavender, pink, cyan. Applied on the text's own width so a short title keeps all three stops.
    static var title: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.769, green: 0.710, blue: 0.992),
                Color(red: 0.941, green: 0.671, blue: 0.988),
                Color(red: 0.404, green: 0.910, blue: 0.976)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    static func category(_ label: String?) -> Color {
        switch label {
        case "מתכונים": return Color(red: 1.0, green: 0.62, blue: 0.35)
        case "קבלות": return Color(red: 1.0, green: 0.827, blue: 0.420)
        case "קניות": return pink
        case "לימודים": return cyan
        case "ציטוטים": return Color(red: 0.655, green: 0.545, blue: 0.980)
        case "קישורים": return teal
        case "מסמכים": return Color(red: 0.75, green: 0.78, blue: 0.95)
        case "נסיעות": return Color(red: 0.45, green: 0.78, blue: 1.0)
        case "עבודה": return Color(red: 0.62, green: 0.55, blue: 0.98)
        case "דירות": return Color(red: 0.55, green: 0.85, blue: 0.72)
        case "קוד": return teal
        case "שיחות": return pink
        case "כתבות": return cyan
        default: return accent
        }
    }
}
struct CaptureSelection: Identifiable {
    let ids: Set<String>
    let id = UUID()
}
