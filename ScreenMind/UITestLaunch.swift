import SwiftUI
import UIKit

// Launch arguments used only by ScreenMindUITests. A normal launch ignores them.
enum FirstRunTourStore {
    static let key = "screenmind.firstRunTour.v1"

    /// UI tests that are not about the tour mark it seen before the first frame.
    /// `-UITestTour` forces it open on an otherwise reset launch.
    static func applyLaunchArguments() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-UITestTour") {
            UserDefaults.standard.set(false, forKey: key)
        } else if arguments.contains("-UITestSeed") || arguments.contains("-UITestReset") {
            UserDefaults.standard.set(true, forKey: key)
        }
        #endif
    }
}

enum UITestLaunch {
    static var colorScheme: ColorScheme? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestDark") { return .dark }
        #endif
        return nil
    }

    static func prepare(_ vault: Vault) throws {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let seed = arguments.contains("-UITestSeed")
        guard seed || arguments.contains("-UITestReset") else { return }
        wipe(vault)
        if seed { try seedLibrary(vault) }
        #endif
    }

    struct DynamicType: ViewModifier {
        func body(content: Content) -> some View {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestLargeText") {
                content.dynamicTypeSize(.accessibility2)
            } else {
                content
            }
            #else
            content
            #endif
        }
    }

    #if DEBUG
    private static func wipe(_ vault: Vault) {
        let manager = FileManager.default
        for name in ["Records", "Originals"] {
            let directory = vault.root.appendingPathComponent(name, isDirectory: true)
            guard let urls = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { continue }
            for url in urls { try? manager.removeItem(at: url) }
        }
        try? manager.removeItem(at: vault.root.appendingPathComponent("scan-ledger.json"))
        try? manager.removeItem(at: vault.root.appendingPathComponent("space-cursor.json"))
    }

    private struct Sample {
        var title: String
        var text: String
        var collection = "כללי"
        var intent: SaveIntent = .remember
        var task: String?
        var due: Date?
        var reviewed = true
    }

    private static func seedLibrary(_ vault: Vault) throws {
        let yesterday = Date().addingTimeInterval(-86_400)
        let later = Date().addingTimeInterval(86_400 * 5)
        var samples = [
            Sample(title: "שולחן אלון", text: "מידות של הרהיט", collection: "הבית"),
            Sample(title: "פסטה סדנה", text: "מתכון פסטה", intent: .act, task: "להתקשר", due: yesterday),
            Sample(title: "ספק פסטה", text: "מחיר פסטה", intent: .act, task: "להשוות", due: later),
            Sample(title: "ספק אחר", text: "טלפון של הספק"),
            Sample(title: "ספק נוסף", text: "כתובת של הספק"),
            Sample(title: "ממתין לסקירה", text: "טיוטה יחידה", reviewed: false)
        ]
        for name in ["מנורה", "כורסה", "שטיח", "וילון", "מדף", "כרית", "שידה"] {
            samples.append(Sample(title: name, text: "פריט \(name)", collection: "הבית"))
        }
        for name in ["רוטב", "ניוקי", "לזניה", "רביולי"] {
            samples.append(Sample(title: "פסטה \(name)", text: "מתכון \(name) ופסטה"))
        }
        for name in ["חשבונית", "דרכון", "מצפן", "מזוודה", "פתק"] {
            samples.append(Sample(title: name, text: name))
        }
        samples.append(Sample(title: "בלי טקסט", text: ""))
        samples.append(Sample(title: "עוגת שוקולד", text: "מתכון לעוגת שמרים עם שוקולד\n40 דקות\nבצק שמרים ומלית שוקולד"))
        for (index, sample) in samples.enumerated() {
            let saved = try vault.save(data: png(index: index), name: "seed-\(index).png", photoIdentifier: nil, source: "uitest")
            try vault.update(saved.id) { capture in
                capture.title = sample.title
                capture.text = sample.text
                capture.collection = sample.collection
                capture.intent = sample.intent
                capture.taskTitle = sample.task
                capture.taskDueAt = sample.due
                capture.reviewedAt = sample.reviewed ? Date(timeIntervalSince1970: 1_700_000_000) : nil
                capture.textStatus = sample.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "noText" : "complete"
                capture.photoIdentifier = "uitest-\(index)"
                capture.createdAt = sample.title == "שולחן אלון"
                    ? Date(timeIntervalSince1970: 1_900_000_000)
                    : Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
            }
        }
        let saved = try vault.all()
        var fingerprints: [String: UInt64] = [:]
        let shared: UInt64 = 0x1111_1111_1111_1111
        for capture in saved where capture.title == "מנורה" || capture.title == "כורסה" {
            fingerprints[capture.id] = shared
        }
        var ledger = ScanLedger()
        ledger.status = .finished
        ledger.total = saved.count
        ledger.processed = Set(saved.compactMap(\.photoIdentifier))
        ledger.fingerprints = fingerprints
        ScanLedgerStore.save(ledger, vault: vault)
    }

    private static func png(index: Int) -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 280, height: 200))
        return renderer.pngData { context in
            let tone = CGFloat(index % 6) / 6
            UIColor(red: 0.93, green: 0.90 - tone * 0.08, blue: 0.82, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 280, height: 200))
            UIColor(red: 0.42 + tone * 0.25, green: 0.26, blue: 0.16, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 70, y: 36, width: 140, height: 108))
            UIColor.white.withAlphaComponent(0.35).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: CGFloat(12 + index % 20)))
        }
    }
    #endif
}
