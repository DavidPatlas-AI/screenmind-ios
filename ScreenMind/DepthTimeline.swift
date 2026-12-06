import SwiftUI

struct TimelineMonth: Identifiable, Equatable, Sendable {
    var key: String
    var label: String
    var short: String
    var firstIndex: Int
    var count: Int
    var id: String { key }
}

enum DepthTimelineModel {
    /// Newest first. The front card is the latest memory; swiping up walks back in time.
    static func ordered(_ captures: [Capture]) -> [Capture] {
        captures.filter { !$0.isArchived }.sorted { lhs, rhs in
            if lhs.sourceDate != rhs.sourceDate { return lhs.sourceDate > rhs.sourceDate }
            return lhs.id < rhs.id
        }
    }

    static func months(_ ordered: [Capture], calendar: Calendar = .current) -> [TimelineMonth] {
        let long = DateFormatter()
        long.locale = Locale(identifier: "he_IL")
        long.dateFormat = "LLLL yyyy"
        let short = DateFormatter()
        short.locale = Locale(identifier: "he_IL")
        short.dateFormat = "LLLL"
        var result: [TimelineMonth] = []
        for (index, capture) in ordered.enumerated() {
            let parts = calendar.dateComponents([.year, .month], from: capture.sourceDate)
            let key = String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
            if let last = result.last, last.key == key {
                result[result.count - 1].count += 1
            } else {
                result.append(TimelineMonth(
                    key: key,
                    label: long.string(from: capture.sourceDate),
                    short: short.string(from: capture.sourceDate),
                    firstIndex: index,
                    count: 1
                ))
            }
        }
        return result
    }

    /// The month that holds the card at `position`.
    static func monthIndex(for position: Int, in months: [TimelineMonth]) -> Int {
        var answer = 0
        for (index, month) in months.enumerated() where month.firstIndex <= position { answer = index }
        return answer
    }

    struct Depth: Equatable {
        var scale: CGFloat
        var offset: CGFloat
        var opacity: Double
        var tilt: Double
    }

    /// How a card looks `distance` slots behind the front one. Negative distances are
    /// cards that already flew past the viewer.
    static func depth(_ distance: CGFloat) -> Depth {
        if distance < 0 {
            let passed = min(1, -distance)
            return Depth(scale: 1 + passed * 0.32, offset: passed * 260, opacity: Double(1 - passed), tilt: Double(-passed * 10))
        }
        let back = min(distance, 8)
        return Depth(
            scale: CGFloat(pow(0.88, Double(back))),
            offset: -back * 42,
            opacity: max(0, 1 - Double(back) * 0.15),
            tilt: Double(min(back, 1)) * 7
        )
    }
}

/// Memories in depth: the newest card in front, older ones receding along the z-axis.
/// Reduce Motion and VoiceOver get a plain month-by-month list with the same scrubber.
struct DepthTimelineView: View {
    @EnvironmentObject private var library: NativeLibrary
    var onAsk: ((String) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var position: CGFloat = 0
    @State private var dragStart: CGFloat?
    @State private var openedID: String?

    var body: some View {
        let items = DepthTimelineModel.ordered(library.captures)
        let months = DepthTimelineModel.months(items)
        Group {
            if items.isEmpty {
                ContentUnavailableView("עוד אין זיכרונות לפי חודשים.", systemImage: "calendar",
                                       description: Text("אחרי שמירת כמה צילומים הם יסתדרו כאן לפי תאריך."))
            } else if reduce || voiceOver {
                FlatTimeline(items: items, months: months) { openedID = $0 }
            } else {
                depthStack(items: items, months: months)
            }
        }
        .background(NativeTheme.canvas)
        .navigationTitle("ציר הזמן")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openedID) { id in
            CaptureDetail(id: id, onAsk: onAsk)
        }
    }

    private func frontIndex(_ count: Int) -> Int {
        min(max(Int(position.rounded()), 0), max(count - 1, 0))
    }

    private func depthStack(items: [Capture], months: [TimelineMonth]) -> some View {
        let front = frontIndex(items.count)
        let floorIndex = Int(position.rounded(.down))
        let low = min(max(0, floorIndex - 1), items.count - 1)
        let high = max(low, min(items.count - 1, floorIndex + 7))
        let month = DepthTimelineModel.monthIndex(for: front, in: months)
        return VStack(spacing: 12) {
            header(items[front], index: front, total: items.count)
            GeometryReader { geo in
                let width = min(geo.size.width - 48, 360)
                let height = min(geo.size.height * 0.64, 430)
                ZStack {
                    ForEach(Array(low...high), id: \.self) { index in
                        let distance = CGFloat(index) - position
                        let depth = DepthTimelineModel.depth(distance)
                        TimelineCard(capture: items[index])
                            .frame(width: width, height: height)
                            .scaleEffect(depth.scale)
                            .rotation3DEffect(.degrees(depth.tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                            .offset(y: depth.offset)
                            .opacity(depth.opacity)
                            .zIndex(-Double(distance))
                            .allowsHitTesting(distance > -0.5)
                            .onTapGesture {
                                if index == front {
                                    openedID = items[index].id
                                } else {
                                    move(to: index, count: items.count)
                                }
                            }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .offset(y: geo.size.height * 0.1)
            }
            .contentShape(Rectangle())
            .gesture(drag(count: items.count))
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("timeline.stack")
            .accessibilityLabel(MemoryReading.present(items[front]).title)
            .accessibilityValue("\(items[front].sourceDate.formatted(date: .long, time: .omitted)), \(front + 1) מתוך \(items.count)")
            .accessibilityHint("החלק למעלה כדי לחזור אחורה בזמן. הקשה פותחת את הצילום.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(to: front + 1, count: items.count)
                case .decrement: move(to: front - 1, count: items.count)
                @unknown default: break
                }
            }
            .accessibilityAction { openedID = items[front].id }

            MonthScrubber(months: months, current: month) { picked in
                guard picked >= 0, picked < months.count else { return }
                move(to: months[picked].firstIndex, count: items.count)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .sensoryFeedback(.selection, trigger: front)
        .sensoryFeedback(.impact(weight: .light), trigger: month)
    }

    private func header(_ capture: Capture, index: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(capture.sourceDate.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
                .font(.title3.bold())
                .foregroundStyle(NativeTheme.ink)
                .contentTransition(.numericText())
            Text("\(index + 1) מתוך \(total) · החלק למעלה כדי לחזור אחורה בזמן")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .accessibilityHidden(true)
    }

    private func move(to index: Int, count: Int) {
        let target = CGFloat(min(max(index, 0), max(count - 1, 0)))
        withAnimation(reduce ? nil : .interpolatingSpring(stiffness: 120, damping: 17)) { position = target }
    }

    private func drag(count: Int) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let start = dragStart ?? position
                if dragStart == nil { dragStart = position }
                let last = CGFloat(max(count - 1, 0))
                var next = start - value.translation.height / 150
                // Rubber band past either end.
                if next < 0 { next /= 3 } else if next > last { next = last + (next - last) / 3 }
                position = next
            }
            .onEnded { value in
                let start = dragStart ?? position
                dragStart = nil
                // The predicted end carries the finger's velocity, so a flick coasts further.
                let projected = start - value.predictedEndTranslation.height / 150
                let last = CGFloat(max(count - 1, 0))
                let target = min(max(projected.rounded(), 0), last)
                withAnimation(.interpolatingSpring(stiffness: 120, damping: 17)) { position = target }
            }
    }
}

private struct TimelineCard: View {
    let capture: Capture

    var body: some View {
        let card = MemoryReading.present(capture)
        VStack(alignment: .leading, spacing: 10) {
            MemoryPhoto(capture: capture, height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text(card.title)
                .font(.title3.bold())
                .foregroundStyle(NativeTheme.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !card.summary.isEmpty {
                Text(card.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if let category = card.category {
                    BloomCategoryMark(label: category, side: 16)
                    Text(category).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(capture.sourceDate.formatted(date: .abbreviated, time: .omitted))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Solid underneath: the theme surface is 6% white, so the card behind showed through.
        .background(Color(red: 0.08, green: 0.09, blue: 0.15), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .depthCard(radius: 26)
    }
}

/// One bar per month, newest on the right as Hebrew reads. Drag along it to travel.
private struct MonthScrubber: View {
    let months: [TimelineMonth]
    let current: Int
    let pick: (Int) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(current < months.count ? months[current].label : "")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NativeTheme.accent)
                .contentTransition(.opacity)
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(months.enumerated().reversed()), id: \.element.id) { index, month in
                        Capsule()
                            .fill(index == current ? NativeTheme.lime : Color.white.opacity(0.3))
                            .frame(width: index == current ? 6 : 3, height: index == current ? 26 : 8 + min(14, CGFloat(month.count) * 1.5))
                            .shadow(color: index == current ? NativeTheme.lime.opacity(0.6) : .clear, radius: 6)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !months.isEmpty else { return }
                            let fraction = min(max(value.location.x / max(geo.size.width, 1), 0), 0.999)
                            let fromLeft = Int(fraction * CGFloat(months.count))
                            pick(months.count - 1 - fromLeft)
                        }
                )
            }
            .frame(height: 28)
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .liquidGlassCapsule(interactive: true)
            HStack {
                Text(months.first?.short ?? "")
                Spacer()
                Text(months.last?.short ?? "")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("timeline.scrubber")
        .accessibilityLabel("סרגל חודשים")
        .accessibilityValue(current < months.count ? months[current].label : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: pick(min(current + 1, months.count - 1))
            case .decrement: pick(max(current - 1, 0))
            @unknown default: break
            }
        }
    }
}

/// The same memories without depth or motion, grouped by month.
private struct FlatTimeline: View {
    let items: [Capture]
    let months: [TimelineMonth]
    let open: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                    ForEach(months) { month in
                        Section {
                            ForEach(items[month.firstIndex..<(month.firstIndex + month.count)]) { capture in
                                MemoryTile(capture: capture) { open(capture.id) }
                            }
                        } header: {
                            Text(month.label)
                                .font(.headline)
                                .foregroundStyle(NativeTheme.ink)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(NativeTheme.canvas)
                                .accessibilityAddTraits(.isHeader)
                                .id(month.id)
                        }
                    }
                }
                .padding(16)
            }
            .accessibilityIdentifier("timeline.list")
            .safeAreaInset(edge: .bottom) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(months) { month in
                            Button(month.label) { proxy.scrollTo(month.id, anchor: .top) }
                                .buttonStyle(.bordered)
                                .tint(NativeTheme.accent)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(NativeTheme.canvas)
            }
        }
    }
}
