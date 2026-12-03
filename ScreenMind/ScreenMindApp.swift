import SwiftUI
import UIKit
@main struct ScreenMindApp: App {
    init() { FirstRunTourStore.applyLaunchArguments() }
    @StateObject private var library = NativeLibrary()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            NativeHome().environmentObject(library)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
                .tint(NativeTheme.accent)
                .preferredColorScheme(UITestLaunch.colorScheme)
                .modifier(UITestLaunch.DynamicType())
                .task { await library.start() }
                .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await library.start() } } }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                    Task { await library.captureForegroundScreenshot() }
                }
        }
    }
}
enum NativeTheme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.86, blue: 0.80, alpha: 1)
            : UIColor(red: 0.07, green: 0.36, blue: 0.33, alpha: 1)
    })
    /// Fill behind white labels. Dark mode keeps `accent` light for icons, and this deeper teal for buttons.
    static let accentFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.46, blue: 0.42, alpha: 1)
            : UIColor(red: 0.07, green: 0.36, blue: 0.33, alpha: 1)
    })
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.07, green: 0.075, blue: 0.073, alpha: 1)
            : UIColor(red: 0.965, green: 0.957, blue: 0.937, alpha: 1)
    })
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.14, green: 0.145, blue: 0.142, alpha: 1)
            : UIColor(white: 1, alpha: 1)
    })
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1)
            : UIColor(red: 0.10, green: 0.11, blue: 0.105, alpha: 1)
    })
    static let secondary = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.74, green: 0.78, blue: 0.76, alpha: 1)
            : UIColor(red: 0.33, green: 0.36, blue: 0.35, alpha: 1)
    })
    static let hairline = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(red: 0.10, green: 0.11, blue: 0.105, alpha: 0.10)
    })
    static let mint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.22, blue: 0.20, alpha: 1)
            : UIColor(red: 0.90, green: 0.95, blue: 0.93, alpha: 1)
    })
}
struct CaptureSelection: Identifiable {
    let ids: Set<String>
    let id = UUID()
}
