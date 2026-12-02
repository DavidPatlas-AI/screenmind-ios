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

/// SF Symbols for tabs, categories, and actions. Selection is color, not a second render.
enum CalmSymbol {
    static func tab(_ index: Int) -> String {
        ["rectangle.stack", "square.grid.2x2", "text.magnifyingglass", "sun.max"][index]
    }

    static func category(_ label: String) -> String {
        switch label {
        case "מתכונים": return "fork.knife"
        case "קבלות": return "receipt"
        case "קניות": return "bag"
        case "לימודים": return "book"
        case "ציטוטים": return "quote.opening"
        case "קישורים": return "link"
        case "מסמכים": return "doc"
        case "נסיעות": return "airplane"
        case "עבודה": return "briefcase"
        case "דירות": return "house"
        case "קוד": return "chevron.left.forwardslash.chevron.right"
        case "שיחות": return "bubble.left"
        case "כתבות": return "newspaper"
        default: return "tag"
        }
    }

    static func action(_ name: String) -> String {
        switch name {
        case "IconSearch": return "magnifyingglass"
        case "IconAdd": return "plus"
        case "IconSettings": return "line.3.horizontal"
        case "IconScan": return "viewfinder"
        case "IconSend": return "arrow.up"
        case "IconFavorite": return "heart"
        case "IconShare": return "square.and.arrow.up"
        case "IconBell": return "bell"
        default: return "circle"
        }
    }
}

struct BloomGlyph: View {
    var name: String
    var side: CGFloat = 22

    var body: some View {
        Image(name)
            .resizable()
            .renderingMode(.original)
            .scaledToFit()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

struct BloomCategoryMark: View {
    var label: String
    var side: CGFloat = 16

    var body: some View {
        if let asset = BloomIcon.asset(forCategory: label) {
            Image(asset)
                .resizable()
                .renderingMode(.original)
                .scaledToFit()
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        } else {
            Image(systemName: CalmSymbol.category(label))
                .font(.system(size: side * 0.8, weight: .semibold))
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        }
    }
}

struct BloomTabIcon: View {
    var tab: Int
    var selected: Bool

    private var asset: String {
        let names = ["TabMemory", "TabCollections", "TabBrain", "TabToday"]
        let index = min(max(tab, 0), names.count - 1)
        return selected ? names[index] + "On" : names[index]
    }

    var body: some View {
        Image(asset)
            .resizable()
            .renderingMode(.original)
            .scaledToFit()
            .frame(width: 26, height: 26)
            .shadow(color: NativeTheme.violet.opacity(selected ? 0.85 : 0), radius: selected ? 6 : 0)
            .accessibilityHidden(true)
    }
}
