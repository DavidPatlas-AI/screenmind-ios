import SwiftUI

/// Names of the glassy marks rendered by `design/blender/rembloom_logo.py`.
/// A missing category keeps the text label and, where a control needs a glyph, an SF Symbol.
enum BloomIcon {
    static func asset(forCategory label: String) -> String? {
        switch label {
        case "מתכונים": return "IconRecipe"
        case "קבלות": return "IconReceipt"
        case "קניות": return "IconShopping"
        case "לימודים": return "IconLesson"
        case "ציטוטים": return "IconQuote"
        case "קישורים": return "IconLink"
        case "מסמכים": return "IconDocument"
        case "נסיעות": return "IconTravel"
        case "עבודה": return "IconWork"
        case "דירות": return "IconHome"
        case "קוד": return "IconCode"
        case "שיחות": return "IconChat"
        case "כתבות": return "IconArticle"
        default: return nil
        }
    }

    static let assetNames = [
        "TabMemory", "TabMemoryOn", "TabCollections", "TabCollectionsOn",
        "TabBrain", "TabBrainOn", "TabToday", "TabTodayOn",
        "IconRecipe", "IconReceipt", "IconShopping", "IconLesson", "IconQuote",
        "IconLink", "IconDocument", "IconTravel", "IconWork", "IconHome",
        "IconCode", "IconChat", "IconArticle",
        "IconSearch", "IconFavorite", "IconAdd", "IconSettings", "IconScan",
        "IconSend", "IconShare", "IconBell",
        "BloomMark", "BloomSplashStill"
    ]

    static func image(_ name: String) -> Image {
        Image(name).renderingMode(.original)
    }
}

struct BloomGlyph: View {
    var name: String
    var side: CGFloat = 22

    var body: some View {
        BloomIcon.image(name)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

struct BloomCategoryMark: View {
    var label: String
    var side: CGFloat = 16

    var body: some View {
        if let name = BloomIcon.asset(forCategory: label) {
            BloomGlyph(name: name, side: side)
        }
    }
}

struct BloomTabIcon: View {
    var tab: Int
    var selected: Bool

    var body: some View {
        let base = ["TabMemory", "TabCollections", "TabBrain", "TabToday"][tab]
        BloomIcon.image(selected ? base + "On" : base)
            .resizable()
            .scaledToFit()
            .frame(width: 26, height: 26)
    }
}
