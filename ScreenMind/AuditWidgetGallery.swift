import SwiftUI
import UIKit

/// Screenshot harness for the home-screen widget. Shown only with `-UITestWidgetGallery`.
/// The layout matches `TodayWidgetView` in the widget extension, at iPhone 12 widget sizes.
#if DEBUG
struct AuditWidgetGallery: View {
    @Environment(\.colorScheme) private var scheme

    private var filled: TodaySnapshot {
        TodaySnapshot(items: [
            TodayItem(id: "sample-1", captureID: "", actionID: nil, kind: .cook, title: "עוגת שמרים של אמא", detail: "מתכון לבשל היום", dueAt: nil),
            TodayItem(id: "sample-2", captureID: "", actionID: nil, kind: .price, title: "אוזניות אלחוטיות", detail: "לבדוק מחיר · 349 ₪", dueAt: nil),
            TodayItem(id: "sample-3", captureID: "", actionID: nil, kind: .idea, title: "רעיון לאפליקציה", detail: "להמשיך את הרעיון", dueAt: nil)
        ], total: 128, updatedAt: Date())
    }
    private var empty: TodaySnapshot { .empty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                card("וידג'ט קטן", size: CGSize(width: 158, height: 158), id: "audit.widget.small") {
                    AuditWidgetFace(snapshot: filled, family: .small)
                }
                card("וידג'ט בינוני", size: CGSize(width: 338, height: 158), id: "audit.widget.medium") {
                    AuditWidgetFace(snapshot: filled, family: .medium)
                }
                card("וידג'ט גדול", size: CGSize(width: 338, height: 354), id: "audit.widget.large") {
                    AuditWidgetFace(snapshot: filled, family: .large)
                }
                card("וידג'ט ריק", size: CGSize(width: 338, height: 158), id: "audit.widget.empty") {
                    AuditWidgetFace(snapshot: empty, family: .medium)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 28)
        }
        .background(scheme == .dark ? Color(white: 0.08) : Color(white: 0.93))
        .accessibilityIdentifier("audit.widgets")
    }

    private func card<Content: View>(_ caption: String, size: CGSize, id: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
            content()
                .frame(width: size.width, height: size.height)
                .background(AuditWidgetBackdrop())
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .accessibilityIdentifier(id)
    }
}

private enum AuditWidgetFamily { case small, medium, large }

/// A faithful copy of the widget face so the audit can photograph it without the Home Screen.
private struct AuditWidgetFace: View {
    var snapshot: TodaySnapshot
    var family: AuditWidgetFamily

    private var items: [TodayItem] { snapshot.items }
    private var limit: Int { family == .large ? 5 : 3 }

    var body: some View {
        Group {
            if family == .small { small } else { list }
        }
        .padding(14)
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "leaf.fill").foregroundStyle(AuditWidgetInk.accent)
                Text("היום").font(.caption.weight(.bold)).foregroundStyle(AuditWidgetInk.accent)
            }
            if let first = items.first {
                Image(systemName: first.kind.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(AuditWidgetInk.accent)
                Text(first.title).font(.headline).lineLimit(2)
                Text(first.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 6) { buttons(first) }
            } else {
                Spacer(minLength: 0)
                Text("הכול רגוע. כשיהיה מתכון, מחיר או רעיון, הם יופיעו כאן.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "leaf.fill").foregroundStyle(AuditWidgetInk.accent)
                Text("מה עושים היום").font(.subheadline.weight(.bold))
                Spacer(minLength: 0)
                Text("\(snapshot.total) זיכרונות").font(.caption2).foregroundStyle(.secondary)
            }
            if items.isEmpty {
                Spacer(minLength: 0)
                Text("הכול רגוע. כשיהיה מתכון, מחיר או רעיון, הם יופיעו כאן.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(Array(items.prefix(limit))) { item in
                    HStack(spacing: 8) {
                        Image(systemName: item.kind.symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AuditWidgetInk.accent)
                            .frame(width: 28, height: 28)
                            .background(AuditWidgetInk.accent.opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(item.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        buttons(item)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func buttons(_ item: TodayItem) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.caption.weight(.semibold))
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.08), in: Circle())
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(AuditWidgetInk.accent, in: Circle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
    }
}

private enum AuditWidgetInk {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 1)
            : UIColor(red: 0.11, green: 0.40, blue: 0.36, alpha: 1)
    })
}

private struct AuditWidgetBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LinearGradient(
            colors: scheme == .dark
                ? [Color(red: 0.08, green: 0.12, blue: 0.11), Color(red: 0.12, green: 0.21, blue: 0.19)]
                : [Color(red: 0.96, green: 0.94, blue: 0.89), Color(red: 0.84, green: 0.93, blue: 0.89)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
#endif
