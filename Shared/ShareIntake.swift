import UIKit

/// Turns a shared web address into a vault image. The share extension and the app
/// both compile this file. Only http and https are accepted.
enum ShareIntake {
    static func accepted(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    static func webURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = detector.firstMatch(in: text, range: range), let url = match.url else { return nil }
        return accepted(url)
    }

    /// A still card large enough for the vault. The pixels depend only on the URL, so sharing it twice is one record.
    static func cardPNG(for url: URL) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 200), format: format)
        let image = renderer.image { context in
            UIColor(red: 0.016, green: 0.024, blue: 0.051, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 360, height: 200))
            let host = (url.host ?? "") as NSString
            host.draw(
                in: CGRect(x: 24, y: 64, width: 312, height: 36),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                    .foregroundColor: UIColor(red: 0.839, green: 1, blue: 0.239, alpha: 1)
                ]
            )
            (url.absoluteString as NSString).draw(
                in: CGRect(x: 24, y: 108, width: 312, height: 64),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 13),
                    .foregroundColor: UIColor.white
                ]
            )
        }
        return image.pngData()
    }

    static func title(for url: URL) -> String {
        url.host ?? "קישור"
    }
}
