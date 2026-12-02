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
        } else if arguments.contains("-UITestSeed") || arguments.contains("-UITestReset") || arguments.contains("-UITestAudit") {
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

    static var showsWidgetGallery: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-UITestWidgetGallery")
        #else
        return false
        #endif
    }

    static func prepare(_ vault: Vault) throws {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let seed = arguments.contains("-UITestSeed")
        let audit = arguments.contains("-UITestAudit")
        guard seed || audit || arguments.contains("-UITestReset") else { return }
        wipe(vault)
        if audit { try seedAuditLibrary(vault) }
        else if seed { try seedLibrary(vault) }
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

    private struct AuditSample {
        var title: String
        var text: String
        var kind: String
        var daysAgo: Double
        var lines: [String]
    }

    /// A populated Hebrew library used only by the design-audit screenshots.
    private static func seedAuditLibrary(_ vault: Vault) throws {
        let samples = [
            AuditSample(
                title: "עוגת שמרים של אמא",
                text: "מתכון לעוגת שמרים עם הבצק של אמא\nמצרכים\n500 גרם קמח\n25 גרם שמרים\n80 גרם סוכר\nבישול ואפייה\n40 דקות",
                kind: "recipe", daysAgo: 1,
                lines: ["מתכון", "עוגת שמרים של אמא", "500 גרם קמח", "25 גרם שמרים", "40 דקות בתנור"]
            ),
            AuditSample(
                title: "פסטה ברוטב עגבניות",
                text: "מתכון לפסטה ברוטב עגבניות\nמצרכים\nפסטה, עגבניות, שום, שמן זית\nבישול 20 דקות",
                kind: "recipe", daysAgo: 12,
                lines: ["מתכון", "פסטה ברוטב עגבניות", "עגבניות ושום", "20 דקות"]
            ),
            AuditSample(
                title: "קבלה משופרסל",
                text: "קבלה\nשופרסל דיל\nחלב 5.90 ₪\nלחם 8.50 ₪\nסה\"כ 86.40 ₪\nחשבונית מס 4412",
                kind: "receipt", daysAgo: 0,
                lines: ["קבלה", "שופרסל דיל", "חלב 5.90 ₪", "לחם 8.50 ₪", "סה\"כ 86.40 ₪"]
            ),
            AuditSample(
                title: "חשבונית חשמל",
                text: "חשבונית\nחברת החשמל\nתשלום 312.40 ₪\nקבלה על חשבון ינואר",
                kind: "receipt", daysAgo: 20,
                lines: ["חשבונית", "חברת החשמל", "312.40 ₪", "ינואר"]
            ),
            AuditSample(
                title: "שיחה עם דנה",
                text: "וואטסאפ\nדנה: ראית את השולחן?\nאני: כן, שולחן אלון 160 על 80\nנשלח 19:42\nהודעה",
                kind: "chat", daysAgo: 2,
                lines: ["וואטסאפ", "דנה", "ראית את השולחן?", "שולחן אלון 160 על 80", "19:42"]
            ),
            AuditSample(
                title: "איך לזכור מה שצילמת",
                text: "מאמר\nאיך לזכור את מה שצילמת\n8 דקות קריאה\nכתבה על זיכרון חזותי ועל שמירת צילומי מסך",
                kind: "article", daysAgo: 6,
                lines: ["כתבה", "איך לזכור את מה שצילמת", "8 דקות קריאה", "זיכרון חזותי"]
            ),
            AuditSample(
                title: "אוזניות אלחוטיות",
                text: "אוזניות אלחוטיות Sony\nמחיר 349 ₪\nמוצר\nמשלוח חינם\nמבצע עד יום ראשון\nקניות",
                kind: "product", daysAgo: 3,
                lines: ["מוצר", "אוזניות אלחוטיות", "349 ₪", "משלוח חינם"]
            ),
            AuditSample(
                title: "דירה בדיזנגוף",
                text: "דירה להשכרה\n3 חדרים\n72 מ\"ר\nרחוב דיזנגוף 18 תל אביב\nשכירות 7200 ₪",
                kind: "home", daysAgo: 45,
                lines: ["דירה להשכרה", "3 חדרים · 72 מ\"ר", "דיזנגוף 18, תל אביב", "7,200 ₪"]
            ),
            AuditSample(
                title: "ישיבת צוות",
                text: "ישיבת צוות\nיום שלישי 10:00\nפרויקט השקה\nעבודה",
                kind: "work", daysAgo: 8,
                lines: ["ישיבת צוות", "יום שלישי 10:00", "פרויקט השקה"]
            ),
            AuditSample(
                title: "שיעור היסטוריה",
                text: "שיעור היסטוריה\nסיכום הקורס\nלימודים\nמדריך קצר לקראת הבחינה",
                kind: "lesson", daysAgo: 70,
                lines: ["שיעור", "היסטוריה", "סיכום הקורס", "לקראת הבחינה"]
            ),
            AuditSample(
                title: "קישור על זיכרון",
                text: "קישור למאמר על זיכרון\nhttps://www.example.com/memory",
                kind: "link", daysAgo: 15,
                lines: ["קישור", "מאמר על זיכרון", "example.com/memory"]
            ),
            AuditSample(
                title: "שולחן אלון",
                text: "מידות של הרהיט\nשולחן אלון 160 על 80\nהבית",
                kind: "home", daysAgo: 110,
                lines: ["הבית", "שולחן אלון", "160 × 80 ס\"מ"]
            )
        ]
        for (index, sample) in samples.enumerated() {
            let saved = try vault.save(data: auditImage(sample), name: "audit-\(index).png", photoIdentifier: nil, source: "uitest")
            try vault.update(saved.id) { capture in
                capture.title = sample.title
                capture.text = sample.text
                capture.collection = "כללי"
                capture.reviewedAt = Date(timeIntervalSince1970: 1_700_000_000)
                capture.textStatus = "complete"
                capture.photoIdentifier = "audit-\(index)"
                capture.createdAt = Date().addingTimeInterval(-86_400 * sample.daysAgo)
            }
        }
        let saved = try vault.all()
        var ledger = ScanLedger()
        ledger.status = .finished
        ledger.total = saved.count
        ledger.processed = Set(saved.compactMap(\.photoIdentifier))
        ScanLedgerStore.save(ledger, vault: vault)
    }

    private static func auditImage(_ sample: AuditSample) -> Data {
        let size = CGSize(width: 390, height: 760)
        let renderer = UIGraphicsImageRenderer(size: size)
        let band = auditBand(sample.kind)
        return renderer.pngData { context in
            UIColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            band.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 390, height: 168))
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right
            paragraph.baseWritingDirection = .rightToLeft
            paragraph.lineBreakMode = .byWordWrapping
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraph
            ]
            let heading = sample.lines.first ?? sample.title
            (heading as NSString).draw(
                in: CGRect(x: 24, y: 48, width: 342, height: 80),
                withAttributes: titleAttrs
            )
            let body = NSMutableParagraphStyle()
            body.alignment = .right
            body.baseWritingDirection = .rightToLeft
            body.lineSpacing = 10
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .regular),
                .foregroundColor: UIColor(red: 0.16, green: 0.18, blue: 0.17, alpha: 1),
                .paragraphStyle: body
            ]
            let lines = sample.lines.dropFirst().joined(separator: "\n")
            (lines as NSString).draw(in: CGRect(x: 24, y: 200, width: 342, height: 520), withAttributes: bodyAttrs)
        }
    }

    private static func auditBand(_ kind: String) -> UIColor {
        switch kind {
        case "recipe": return UIColor(red: 0.72, green: 0.42, blue: 0.28, alpha: 1)
        case "receipt": return UIColor(red: 0.18, green: 0.42, blue: 0.38, alpha: 1)
        case "chat": return UIColor(red: 0.20, green: 0.48, blue: 0.36, alpha: 1)
        case "article": return UIColor(red: 0.28, green: 0.34, blue: 0.46, alpha: 1)
        case "product": return UIColor(red: 0.45, green: 0.32, blue: 0.55, alpha: 1)
        case "work": return UIColor(red: 0.35, green: 0.38, blue: 0.42, alpha: 1)
        case "lesson": return UIColor(red: 0.42, green: 0.36, blue: 0.22, alpha: 1)
        case "link": return UIColor(red: 0.22, green: 0.40, blue: 0.55, alpha: 1)
        default: return UIColor(red: 0.40, green: 0.36, blue: 0.30, alpha: 1)
        }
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
