import SwiftUI
import UIKit
@main struct ScreenMindApp: App {
    init() { FirstRunTourStore.applyLaunchArguments() }
    @StateObject private var library = NativeLibrary()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            root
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

    @ViewBuilder private var root: some View {
        #if DEBUG
        if UITestLaunch.showsWidgetGallery {
            AuditWidgetGallery()
        } else {
            NativeHome().environmentObject(library)
        }
        #else
        NativeHome().environmentObject(library)
        #endif
    }
}
enum NativeTheme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 1)
            : UIColor(red: 0.11, green: 0.40, blue: 0.36, alpha: 1)
    })
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.11, blue: 0.10, alpha: 1)
            : UIColor(red: 0.925, green: 0.906, blue: 0.863, alpha: 1)
    })
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.17, green: 0.18, blue: 0.17, alpha: 1)
            : UIColor(white: 1, alpha: 1)
    })
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .white : UIColor(red: 0.11, green: 0.14, blue: 0.13, alpha: 1)
    })
    static let mint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.24, blue: 0.22, alpha: 1)
            : UIColor(red: 0.86, green: 0.93, blue: 0.90, alpha: 1)
    })
}
struct CaptureSelection: Identifiable {
    let ids: Set<String>
    let id = UUID()
}
