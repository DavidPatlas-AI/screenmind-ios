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

    /// A query that lights the brain map without sending the question.
    static var brainQuery: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-UITestBrainQuery"), arguments.count > index + 1 else { return nil }
        return arguments[index + 1]
        #else
        return nil
        #endif
    }

    /// Opens the focus sheet on the first node, since the map ignores taps during UI tests.
    static var brainFocus: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestBrainFocus")
        #else
        false
        #endif
    }

    /// Shows the home widget, lock widget, and Live Activity together for a simulator snap.
    static var widgetGallery: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestWidgets")
        #else
        false
        #endif
    }

    /// UI tests that opt into a fake Grok answer. Every other UI launch forces the provider off
    /// so a previous test cannot leave a cloud key active.
    static func configureCloudForTests() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains(where: { $0.hasPrefix("-UITest") }) else { return }
        CloudMemory.resetCache()
        if arguments.contains("-UITestAIMock") {
            AIPreferences.provider = .grok
            let store = MemorySecretStore()
            try? store.save("ui-test-key", account: AISecrets.account(.grok))
            AISecrets.store = store
            let content = "{\"sentence\":\"מצאתי תשובה מהמודל על המתכונים.\",\"ids\":[]}"
            let envelope: [String: Any] = ["choices": [["message": ["content": content]]]]
            let data = (try? JSONSerialization.data(withJSONObject: envelope)) ?? Data()
            CloudMemory.transport = ScriptedAITransport(payload: data)
        } else {
            AIPreferences.provider = .off
        }
        #endif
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
        samples.append(Sample(title: "דירת דיזנגוף", text: "דירה להשכרה\nרחוב דיזנגוף 42 תל אביב\n3 חדרים\nסה\"כ ₪6800\n14.11.2026"))
        samples.append(Sample(title: "אוזניות", text: "מוצר Sony WH-1000XM5\nמחיר\nסה\"כ ₪749\n24.10.2026"))
        samples.append(Sample(title: "השוואת אוזניות", text: "מוצר Sony WH-1000XM5\nמחיר ירד\nסה\"כ ₪879\n14.11.2026"))
        samples.append(Sample(title: "קבלה ממלון", text: "קבלה\nמלון דן\nסה\"כ ₪2400\n14.11.2026\nרחוב הנמל"))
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

    /// Dark mini screenshots for the harness. Six kinds, shifted per index so neighbors don't match.
    private static func png(index: Int) -> Data {
        let size = CGSize(width: 360, height: 480)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.pngData { context in
            let ctx = context.cgContext
            UIColor(red: 0.04, green: 0.04, blue: 0.07, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let kind = index % 6
            let shift = CGFloat(index % 5) * 0.04
            switch kind {
            case 0: drawRecipe(ctx, shift: shift)
            case 1: drawReceipt(ctx, shift: shift)
            case 2: drawApartment(ctx, shift: shift)
            case 3: drawProduct(ctx, shift: shift)
            case 4: drawChat(ctx, shift: shift)
            default: drawArticle(ctx, shift: shift)
            }
        }
    }

    private static func drawRecipe(_ ctx: CGContext, shift: CGFloat) {
        UIColor(red: 0.85, green: 0.28 + shift, blue: 0.18, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 360, height: 250))
        UIColor(red: 0.95, green: 0.62, blue: 0.18, alpha: 1).setFill()
        ctx.fillEllipse(in: CGRect(x: 90, y: 48, width: 180, height: 150))
        UIColor(red: 0.18, green: 0.55, blue: 0.28, alpha: 1).setFill()
        ctx.fillEllipse(in: CGRect(x: 150, y: 90, width: 70, height: 46))
        bar(ctx, x: 24, y: 280, w: 200, h: 18, color: UIColor(white: 1, alpha: 0.9))
        bar(ctx, x: 24, y: 314, w: 140, h: 10, color: UIColor(white: 1, alpha: 0.35))
        pill(ctx, x: 24, y: 350, w: 88, h: 28, color: UIColor(red: 1, green: 0.55, blue: 0.25, alpha: 1))
    }

    private static func drawReceipt(_ ctx: CGContext, shift: CGFloat) {
        UIColor(red: 0.10, green: 0.11, blue: 0.16, alpha: 1).setFill()
        ctx.fill(CGRect(x: 28, y: 36, width: 304, height: 408))
        bar(ctx, x: 52, y: 64, w: 120, h: 14, color: UIColor(red: 0.4, green: 0.95, blue: 0.9, alpha: 1))
        for row in 0..<6 {
            let y = CGFloat(110 + row * 36)
            bar(ctx, x: 52, y: y, w: 160, h: 8, color: UIColor(white: 1, alpha: 0.75))
            bar(ctx, x: 240, y: y, w: 64, h: 8, color: UIColor(white: 1, alpha: 0.45))
        }
        bar(ctx, x: 52, y: 360, w: 256, h: 2, color: UIColor(white: 1, alpha: 0.2))
        bar(ctx, x: 180, y: 384, w: 120, h: 22, color: UIColor(red: 1, green: 0.82 - shift, blue: 0.35, alpha: 1))
    }

    private static func drawApartment(_ ctx: CGContext, shift: CGFloat) {
        UIColor(red: 0.12, green: 0.28 + shift, blue: 0.36, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 360, height: 280))
        UIColor(red: 0.95, green: 0.72, blue: 0.32, alpha: 0.9).setFill()
        ctx.fillEllipse(in: CGRect(x: 40, y: 36, width: 70, height: 70))
        UIColor(red: 0.18, green: 0.16, blue: 0.28, alpha: 1).setFill()
        ctx.fill(CGRect(x: 70, y: 150, width: 220, height: 130))
        UIColor(red: 0.45, green: 0.75, blue: 0.95, alpha: 0.85).setFill()
        ctx.fill(CGRect(x: 92, y: 168, width: 70, height: 70))
        ctx.fill(CGRect(x: 180, y: 168, width: 70, height: 70))
        bar(ctx, x: 24, y: 310, w: 180, h: 18, color: UIColor(white: 1, alpha: 0.92))
        bar(ctx, x: 24, y: 344, w: 120, h: 12, color: UIColor(red: 0.4, green: 0.9, blue: 0.75, alpha: 1))
        pill(ctx, x: 24, y: 390, w: 110, h: 32, color: UIColor(red: 0.35, green: 0.78, blue: 0.62, alpha: 1))
    }

    private static func drawProduct(_ ctx: CGContext, shift: CGFloat) {
        UIColor(red: 0.16, green: 0.08, blue: 0.22, alpha: 1).setFill()
        ctx.fill(CGRect(origin: .zero, size: CGSize(width: 360, height: 480)))
        UIColor(red: 0.93, green: 0.28 + shift, blue: 0.55, alpha: 1).setFill()
        ctx.fillEllipse(in: CGRect(x: 70, y: 50, width: 220, height: 220))
        UIColor(red: 0.35, green: 0.85, blue: 0.95, alpha: 1).setFill()
        ctx.fillEllipse(in: CGRect(x: 130, y: 110, width: 90, height: 90))
        bar(ctx, x: 28, y: 310, w: 210, h: 18, color: UIColor(white: 1, alpha: 0.92))
        bar(ctx, x: 28, y: 344, w: 90, h: 22, color: UIColor(red: 0.98, green: 0.45, blue: 0.7, alpha: 1))
        pill(ctx, x: 28, y: 400, w: 140, h: 36, color: UIColor(red: 0.55, green: 0.36, blue: 0.96, alpha: 1))
    }

    private static func drawChat(_ ctx: CGContext, shift: CGFloat) {
        pill(ctx, x: 24, y: 40, w: 210, h: 64, color: UIColor(red: 0.45, green: 0.28 + shift, blue: 0.9, alpha: 1))
        pill(ctx, x: 130, y: 124, w: 200, h: 52, color: UIColor(red: 0.1, green: 0.55, blue: 0.58, alpha: 1))
        pill(ctx, x: 24, y: 196, w: 240, h: 72, color: UIColor(red: 0.55, green: 0.32, blue: 0.95, alpha: 1))
        pill(ctx, x: 150, y: 288, w: 180, h: 48, color: UIColor(red: 0.15, green: 0.62, blue: 0.6, alpha: 1))
        pill(ctx, x: 24, y: 356, w: 160, h: 44, color: UIColor(red: 0.85, green: 0.3, blue: 0.55, alpha: 1))
    }

    private static func drawArticle(_ ctx: CGContext, shift: CGFloat) {
        UIColor(red: 0.15, green: 0.35 + shift, blue: 0.72, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 360, height: 200))
        UIColor(white: 1, alpha: 0.25).setFill()
        ctx.fillEllipse(in: CGRect(x: 220, y: 24, width: 100, height: 100))
        bar(ctx, x: 24, y: 230, w: 280, h: 18, color: UIColor(white: 1, alpha: 0.92))
        bar(ctx, x: 24, y: 262, w: 200, h: 18, color: UIColor(white: 1, alpha: 0.75))
        for row in 0..<5 {
            bar(ctx, x: 24, y: CGFloat(310 + row * 26), w: row == 4 ? 180 : 310, h: 8, color: UIColor(white: 1, alpha: 0.35))
        }
    }

    private static func bar(_ ctx: CGContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: UIColor) {
        color.setFill()
        ctx.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    private static func pill(_ ctx: CGContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: h / 2).fill()
    }
    #endif
}
