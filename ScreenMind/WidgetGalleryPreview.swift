import SwiftUI

/// A still gallery of the home widget, the lock widget, and the Live Activity.
/// WidgetKit itself is not on screen during XCUITest, so the simulator snap uses this.
struct WidgetGalleryPreview: View {
    var body: some View {
        ZStack {
            NativeTheme.canvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                card(id: "widget.home") {
                    Text("היום").font(.caption.weight(.bold)).foregroundStyle(NativeTheme.lime)
                    Text("עוגת שמרים של אמא").font(.title3.weight(.semibold)).foregroundStyle(.white)
                    Text("3 לטיפול")
                        .font(.caption)
                        .foregroundStyle(NativeTheme.secondary)
                        .accessibilityIdentifier("widget.home")
                }
                card(id: "widget.lock") {
                    Text("היום שלי").font(.caption2.weight(.semibold)).foregroundStyle(NativeTheme.lime)
                    Text("עוגת שמרים של אמא").font(.headline).foregroundStyle(.white)
                    Text("לבשל · ועוד 2")
                        .font(.caption)
                        .foregroundStyle(NativeTheme.secondary)
                        .accessibilityIdentifier("widget.lock")
                }
                card(id: "widget.live") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("עוגת שמרים של אמא").font(.headline).foregroundStyle(.white)
                            Text("לבשל").font(.caption).foregroundStyle(NativeTheme.secondary)
                        }
                        Spacer()
                        Text("24:59")
                            .font(.title3.monospacedDigit().bold())
                            .foregroundStyle(NativeTheme.lime)
                            .accessibilityIdentifier("widget.live")
                    }
                    Text("סיימתי").font(.caption.weight(.semibold)).foregroundStyle(NativeTheme.lime)
                }
            }
            .padding(24)
        }
        .accessibilityIdentifier("widget.gallery")
    }

    private func card<Content: View>(id: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityIdentifier(id)
    }
}
