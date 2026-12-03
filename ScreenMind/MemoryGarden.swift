import Combine
import SceneKit
import SwiftUI
import UIKit

/// One flower per topic. Size follows how many screenshots the topic holds,
/// glow follows how recently one was added.
struct GardenFlower: Identifiable, Equatable, Sendable {
    var name: String
    var count: Int
    var lastAdded: Date
    var id: String { name }
}

enum MemoryGarden {
    static let limit = 10

    static func flowers(from captures: [Capture]) -> [GardenFlower] {
        var counts: [String: Int] = [:]
        var latest: [String: Date] = [:]
        for capture in captures where !capture.isArchived {
            for key in MemoryReading.collectionKeys(capture) {
                counts[key, default: 0] += 1
                if capture.createdAt > (latest[key] ?? .distantPast) { latest[key] = capture.createdAt }
            }
        }
        let all = counts.map { GardenFlower(name: $0.key, count: $0.value, lastAdded: latest[$0.key] ?? .distantPast) }
        let ordered = all.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(ordered.prefix(limit))
    }

    /// 1 item ≈ 0.81, 3 ≈ 1.07, 15 ≈ 1.55. Logarithmic, so one huge topic does not hide the rest.
    static func bloomSize(count: Int) -> Double {
        0.55 + min(1.0, log2(Double(max(count, 1)) + 1) * 0.26)
    }

    /// 1 when something was added today, fading over about a week, never fully dark.
    static func glow(lastAdded: Date, now: Date = Date()) -> Double {
        let days = max(0, now.timeIntervalSince(lastAdded) / 86_400)
        return max(0.12, min(1, exp(-days / 7)))
    }

    static func petals(count: Int) -> Int { min(12, 5 + max(count, 0) / 2) }

    static func recency(_ lastAdded: Date, now: Date = Date()) -> String {
        let days = Int(max(0, now.timeIntervalSince(lastAdded)) / 86_400)
        switch days {
        case 0: return "נוסף היום"
        case 1: return "נוסף אתמול"
        case 2...13: return "נוסף לפני \(days) ימים"
        default: return "נוסף לפני זמן מה"
        }
    }
}

/// Remembers how big each flower was last time, so new screenshots visibly grow it.
enum GardenGrowthStore {
    private static let key = "rembloom.garden.counts.v1"

    static func load() -> [String: Int] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    static func save(_ flowers: [GardenFlower]) {
        var counts: [String: Int] = [:]
        for flower in flowers { counts[flower.name] = flower.count }
        UserDefaults.standard.set(counts, forKey: key)
    }
}

enum GardenPalette {
    private static let light: [UIColor] = [
        UIColor(red: 0.13, green: 0.52, blue: 0.47, alpha: 1),
        UIColor(red: 0.91, green: 0.47, blue: 0.40, alpha: 1),
        UIColor(red: 0.58, green: 0.47, blue: 0.84, alpha: 1),
        UIColor(red: 0.91, green: 0.68, blue: 0.27, alpha: 1),
        UIColor(red: 0.88, green: 0.42, blue: 0.60, alpha: 1),
        UIColor(red: 0.32, green: 0.58, blue: 0.86, alpha: 1),
        UIColor(red: 0.42, green: 0.63, blue: 0.38, alpha: 1),
        UIColor(red: 0.95, green: 0.58, blue: 0.34, alpha: 1)
    ]
    private static let dark: [UIColor] = [
        UIColor(red: 0.42, green: 0.84, blue: 0.76, alpha: 1),
        UIColor(red: 1.00, green: 0.60, blue: 0.52, alpha: 1),
        UIColor(red: 0.74, green: 0.64, blue: 1.00, alpha: 1),
        UIColor(red: 1.00, green: 0.80, blue: 0.42, alpha: 1),
        UIColor(red: 1.00, green: 0.58, blue: 0.74, alpha: 1),
        UIColor(red: 0.50, green: 0.74, blue: 1.00, alpha: 1),
        UIColor(red: 0.60, green: 0.84, blue: 0.54, alpha: 1),
        UIColor(red: 1.00, green: 0.72, blue: 0.48, alpha: 1)
    ]

    static func uiColor(_ index: Int, dark isDark: Bool) -> UIColor {
        let palette = isDark ? dark : light
        return palette[abs(index) % palette.count]
    }

    static func color(_ index: Int, dark isDark: Bool) -> Color { Color(uiColor: uiColor(index, dark: isDark)) }
}

/// The garden inside "המוח". SceneKit when motion is welcome, a still 2D bed when
/// Reduce Motion or Low Power Mode is on. Every topic is also a plain button below.
struct MemoryGardenView: View {
    var flowers: [GardenFlower]
    var total: Int
    var onSelect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme
    @State private var playing = false
    @State private var flight: String?
    @State private var previous: [String: Int] = GardenGrowthStore.load()
    @State private var lowPower = MotionGate.lowPower
    @State private var taps = 0

    private var quiet: Bool { reduce || lowPower }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .topLeading) {
                Group {
                    if quiet || flowers.isEmpty {
                        GardenBeds(flowers: flowers, dark: scheme == .dark) { open($0) }
                            .background(GardenSky(dark: scheme == .dark))
                    } else {
                        GardenScene(
                            flowers: flowers,
                            total: total,
                            previous: previous,
                            dark: scheme == .dark,
                            playing: playing,
                            flight: flight
                        ) { name in open(name) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("גן הזיכרון")
                .accessibilityValue(summary)
                .accessibilityHint("כל נושא זמין גם בכפתורים שמתחת לגן.")
                .accessibilityIdentifier("brain.garden")

                // The title lives inside the scene, not above a box.
                VStack(alignment: .leading, spacing: 4) {
                    Text("המוח")
                        .font(BrandFont.display(46))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                    Text("\(flowers.count) נושאים פורחים · \(total) זיכרונות")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Text(quiet ? "הקש על פרח כדי לפתוח נושא" : "סובב · צבוט · הקש על פרח")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.18), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 16)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 440)
            .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .strokeBorder(Color.white.opacity(scheme == .dark ? 0.12 : 0.6), lineWidth: 1)
            )
            .shadow(color: Color(red: 0.10, green: 0.20, blue: 0.30).opacity(scheme == .dark ? 0.5 : 0.22), radius: 30, y: 16)
            .padding(.horizontal, -8)
            .onAppear {
                flight = nil
                playing = true
            }
            .onDisappear {
                playing = false
                GardenGrowthStore.save(flowers)
                previous = GardenGrowthStore.load()
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                lowPower = MotionGate.lowPower
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: taps)

            if !flowers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(flowers.enumerated()), id: \.element.id) { index, flower in
                            Button { open(flower.name) } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(GardenPalette.color(index, dark: scheme == .dark).gradient)
                                        .frame(width: 22, height: 22)
                                        .overlay(Circle().fill(Color(red: 1, green: 0.84, blue: 0.45)).frame(width: 7, height: 7))
                                        .shadow(color: GardenPalette.color(index, dark: scheme == .dark)
                                                    .opacity(0.8 * MemoryGarden.glow(lastAdded: flower.lastAdded)), radius: 6)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(flower.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(NativeTheme.ink)
                                            .lineLimit(1)
                                        Text("\(flower.count) · \(MemoryGarden.recency(flower.lastAdded))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.leading, 10)
                                .padding(.trailing, 14)
                                .frame(minHeight: 48)
                                .liquidGlassCapsule(tint: GardenPalette.color(index, dark: scheme == .dark), interactive: true)
                            }
                            .buttonStyle(DepthPressStyle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("היכנס לנושא \(flower.name)")
                            .accessibilityValue("\(flower.count) צילומים, \(MemoryGarden.recency(flower.lastAdded))")
                            .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var summary: String {
        flowers.map { "\($0.name), \($0.count) צילומים" }.joined(separator: ". ")
    }

    private func open(_ name: String) {
        taps += 1
        if !quiet { flight = name }
        let select = onSelect
        let delay = quiet ? 0.0 : 0.45
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { select(name) }
    }
}

/// A painted sky for the still garden, matching the 3D one.
private struct GardenSky: View {
    var dark: Bool
    var body: some View {
        LinearGradient(colors: GardenAtmosphere.sky(dark: dark).map { Color(uiColor: $0) }, startPoint: .top, endPoint: .bottom)
    }
}

/// Sky, fog and ground colors shared by the 3D garden and the still one.
enum GardenAtmosphere {
    static func sky(dark: Bool) -> [UIColor] {
        dark
            ? [UIColor(red: 0.04, green: 0.06, blue: 0.16, alpha: 1), UIColor(red: 0.10, green: 0.14, blue: 0.30, alpha: 1), UIColor(red: 0.08, green: 0.26, blue: 0.26, alpha: 1)]
            : [UIColor(red: 0.42, green: 0.55, blue: 0.86, alpha: 1), UIColor(red: 0.95, green: 0.66, blue: 0.62, alpha: 1), UIColor(red: 0.99, green: 0.86, blue: 0.70, alpha: 1)]
    }

    static func fog(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0.08, green: 0.22, blue: 0.24, alpha: 1) : UIColor(red: 0.99, green: 0.84, blue: 0.72, alpha: 1)
    }

    static func ground(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0.07, green: 0.24, blue: 0.20, alpha: 1) : UIColor(red: 0.47, green: 0.70, blue: 0.52, alpha: 1)
    }

    static func skyImage(dark: Bool) -> UIImage {
        let colors = sky(dark: dark)
        let size = CGSize(width: 8, height: 256)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = colors.map(\.cgColor) as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: [0, 0.62, 1]) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }
}

/// The still garden. No animation, no gyroscope, same information.
private struct GardenBeds: View {
    var flowers: [GardenFlower]
    var dark: Bool
    var onSelect: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(NativeTheme.accent.opacity(0.16))
                    .frame(height: 22)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
                if flowers.isEmpty {
                    Image("BloomMark")
                        .resizable()
                        .renderingMode(.original)
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .frame(maxHeight: .infinity)
                } else {
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(Array(flowers.enumerated()), id: \.element.id) { index, flower in
                            let size = CGFloat(MemoryGarden.bloomSize(count: flower.count))
                            VStack(spacing: 0) {
                                FlowerHead(
                                    petals: MemoryGarden.petals(count: flower.count),
                                    color: GardenPalette.color(index, dark: dark),
                                    glow: MemoryGarden.glow(lastAdded: flower.lastAdded)
                                )
                                .frame(width: 30 * size, height: 30 * size)
                                Rectangle()
                                    .fill(Color(red: 0.30, green: 0.55, blue: 0.40))
                                    .frame(width: 2.5, height: 26 + 40 * size)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { onSelect(flower.name) }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 22)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct FlowerHead: View {
    var petals: Int
    var color: Color
    var glow: Double

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .fill(color.opacity(0.42 * glow))
                    .frame(width: side * 1.35, height: side * 1.35)
                    .blur(radius: side * 0.16)
                ForEach(0..<max(petals, 1), id: \.self) { index in
                    Ellipse()
                        .fill(color.gradient)
                        .frame(width: side * 0.30, height: side * 0.50)
                        .offset(y: -side * 0.22)
                        .rotationEffect(.degrees(Double(index) / Double(max(petals, 1)) * 360))
                }
                Circle()
                    .fill(Color(red: 1, green: 0.84, blue: 0.45))
                    .frame(width: side * 0.26, height: side * 0.26)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

private struct GardenScene: UIViewRepresentable {
    var flowers: [GardenFlower]
    var total: Int
    var previous: [String: Int]
    var dark: Bool
    var playing: Bool
    var flight: String?
    var onArrive: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onArrive: onArrive) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        view.isPlaying = true
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        let coordinator = context.coordinator
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.panned(_:)))
        pan.delegate = coordinator
        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.pinched(_:)))
        pinch.delegate = coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:)))
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(tap)
        coordinator.rebuild(flowers, total: total, previous: previous, dark: dark, in: view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onArrive = onArrive
        if coordinator.signature != Coordinator.signature(flowers, total: total, dark: dark) {
            coordinator.rebuild(flowers, total: total, previous: previous, dark: dark, in: uiView)
        }
        if let flight, flight != coordinator.flying {
            coordinator.fly(to: flight)
        } else if flight == nil, coordinator.flying != nil {
            coordinator.resetCamera()
        }
        uiView.isPlaying = playing
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        uiView.isPlaying = false
        uiView.scene = nil
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onArrive: (String) -> Void
        var signature = ""
        var flying: String?
        private var built: [String: Int] = [:]
        private var spacing: Float = 1
        private var tick = 0
        private var zoom: Float = 1
        private var pinchStart: Float = 1
        private let selection = UISelectionFeedbackGenerator()
        private let impact = UIImpactFeedbackGenerator(style: .medium)
        private weak var garden: SCNNode?
        private weak var camera: SCNNode?
        private weak var focus: SCNNode?
        private static let cameraBase = SCNVector3(0, 1.05, 3.7)
        private static let focusBase = SCNVector3(0, 0.5, 0)
        private static var halos: [String: UIImage] = [:]

        init(onArrive: @escaping (String) -> Void) { self.onArrive = onArrive }

        static func signature(_ flowers: [GardenFlower], total: Int, dark: Bool) -> String {
            flowers.map { "\($0.name)#\($0.count)" }.joined(separator: "|") + "/\(total)" + (dark ? "d" : "l")
        }

        // MARK: Building

        func rebuild(_ flowers: [GardenFlower], total: Int, previous: [String: Int], dark: Bool, in view: SCNView) {
            signature = Self.signature(flowers, total: total, dark: dark)
            flying = nil
            let baseline = built.isEmpty ? previous : built
            let scene = SCNScene()
            scene.background.contents = GardenAtmosphere.skyImage(dark: dark)
            scene.fogColor = GardenAtmosphere.fog(dark: dark)
            scene.fogStartDistance = 3.6
            scene.fogEndDistance = 9
            scene.fogDensityExponent = 1.4
            let garden = SCNNode()
            garden.name = "garden"
            scene.rootNode.addChildNode(garden)
            garden.addChildNode(Self.ground(dark: dark))
            garden.addChildNode(Self.core(total: total))

            let count = max(flowers.count, 1)
            spacing = Float.pi * 2 / Float(count)
            let now = Date()
            for (index, flower) in flowers.enumerated() {
                let angle = Float(index) * spacing
                let radius: Float = count > 6 ? (index % 2 == 0 ? 1.05 : 1.6) : 1.3
                let node = Self.flower(flower, index: index, dark: dark, now: now)
                Self.addBuds(around: node, flower: flower, index: index, dark: dark)
                node.position = SCNVector3(sin(angle) * radius, 0, cos(angle) * radius)
                garden.addChildNode(node)
                let target = Float(MemoryGarden.bloomSize(count: flower.count))
                if let before = baseline[flower.name], before >= flower.count {
                    node.scale = SCNVector3(target, target, target)
                    Self.setPetals(in: node, open: true)
                } else {
                    // New or bigger since last visit: grow from the old size and open the petals.
                    let start: Float = baseline[flower.name].map { Float(MemoryGarden.bloomSize(count: $0)) } ?? 0.04
                    node.scale = SCNVector3(start, start, start)
                    let grow = SCNAction.scale(to: CGFloat(target), duration: 1.2)
                    grow.timingMode = .easeOut
                    let delay = 0.25 + 0.12 * Double(index)
                    node.runAction(.sequence([.wait(duration: delay), grow]))
                    Self.setPetals(in: node, open: false)
                    Self.openPetals(in: node, after: delay + 0.35)
                }
            }
            built = Dictionary(uniqueKeysWithValues: flowers.map { ($0.name, $0.count) })
            garden.runAction(Self.idleSpin(), forKey: "spin")
            garden.addChildNode(Self.fireflies(dark: dark))

            let focus = SCNNode()
            focus.position = Self.focusBase
            scene.rootNode.addChildNode(focus)
            let cameraNode = SCNNode()
            cameraNode.camera = SCNCamera()
            cameraNode.camera?.fieldOfView = 42
            cameraNode.camera?.zNear = 0.05
            cameraNode.camera?.zFar = 40
            cameraNode.position = Self.cameraBase
            let look = SCNLookAtConstraint(target: focus)
            look.isGimbalLockEnabled = true
            cameraNode.constraints = [look]
            scene.rootNode.addChildNode(cameraNode)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = dark ? 320 : 520
            scene.rootNode.addChildNode(ambient)
            let key = SCNNode()
            key.light = SCNLight()
            key.light?.type = .directional
            key.light?.intensity = dark ? 520 : 1000
            key.light?.color = dark ? UIColor(red: 0.7, green: 0.8, blue: 1, alpha: 1) : UIColor(red: 1, green: 0.88, blue: 0.76, alpha: 1)
            key.eulerAngles = SCNVector3(-0.85, 0.45, 0)
            scene.rootNode.addChildNode(key)

            view.scene = scene
            view.pointOfView = cameraNode
            self.garden = garden
            self.camera = cameraNode
            self.focus = focus
            applyZoom()
        }

        private static func idleSpin() -> SCNAction {
            .repeatForever(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 70))
        }

        /// A soft hill that fades into the fog, instead of a plate with a hard rim.
        private static func ground(dark: Bool) -> SCNNode {
            let holder = SCNNode()
            let hill = SCNSphere(radius: 4.2)
            hill.segmentCount = 64
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = GardenAtmosphere.ground(dark: dark)
            material.roughness.contents = 0.85
            material.metalness.contents = 0.0
            hill.materials = [material]
            let hillNode = SCNNode(geometry: hill)
            hillNode.scale = SCNVector3(1, 0.1, 1)
            hillNode.position = SCNVector3(0, -0.41, 0)
            holder.addChildNode(hillNode)
            return holder
        }

        /// Smaller flowers of the same color, one per extra screenshot (up to six),
        /// so a busy topic reads as a patch, not a single stem.
        private static func addBuds(around flower: SCNNode, flower model: GardenFlower, index: Int, dark: Bool) {
            let extra = min(max(model.count - 1, 0), 6)
            guard extra > 0 else { return }
            let color = GardenPalette.uiColor(index, dark: dark)
            let petal = SCNSphere(radius: 0.07)
            petal.segmentCount = 10
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = color
            material.emission.contents = color.withAlphaComponent(0.18)
            material.roughness.contents = 0.45
            petal.materials = [material]
            let stem = SCNCylinder(radius: 0.01, height: 0.3)
            stem.radialSegmentCount = 6
            stem.materials = [matte(dark ? UIColor(red: 0.45, green: 0.72, blue: 0.52, alpha: 1) : UIColor(red: 0.26, green: 0.50, blue: 0.36, alpha: 1))]
            for bud in 0..<extra {
                let angle = Float(bud) * 2.39996 + Float(index)
                let distance: Float = 0.22 + 0.06 * Float(bud % 3)
                let height = 0.18 + 0.05 * Float((bud + index) % 3)
                let node = SCNNode()
                node.position = SCNVector3(cos(angle) * distance, 0, sin(angle) * distance)
                let stemNode = SCNNode(geometry: stem)
                stemNode.scale = SCNVector3(1, height / 0.3, 1)
                stemNode.position = SCNVector3(0, height / 2, 0)
                node.addChildNode(stemNode)
                let head = SCNNode()
                head.position = SCNVector3(0, height, 0)
                for item in 0..<5 {
                    let pivot = SCNNode()
                    pivot.eulerAngles = SCNVector3(0, Float(item) / 5 * .pi * 2, 0)
                    let blade = SCNNode(geometry: petal)
                    blade.scale = SCNVector3(0.5, 0.16, 1.0)
                    blade.position = SCNVector3(0, 0, 0.06)
                    let hinge = SCNNode()
                    hinge.eulerAngles = SCNVector3(-0.45, 0, 0)
                    hinge.addChildNode(blade)
                    pivot.addChildNode(hinge)
                    head.addChildNode(pivot)
                }
                node.addChildNode(head)
                flower.addChildNode(node)
            }
        }

        /// Slow drifting lights: fireflies at night, pollen by day.
        private static func fireflies(dark: Bool) -> SCNNode {
            let system = SCNParticleSystem()
            system.birthRate = dark ? 7 : 4
            system.particleLifeSpan = 5
            system.particleLifeSpanVariation = 2
            system.particleSize = dark ? 0.028 : 0.022
            system.particleSizeVariation = 0.01
            system.particleColor = dark ? UIColor(red: 1, green: 0.88, blue: 0.5, alpha: 1) : UIColor(red: 1, green: 0.98, blue: 0.9, alpha: 1)
            system.particleImage = halo(.white, key: "firefly")
            system.blendMode = .additive
            system.emitterShape = SCNBox(width: 3.2, height: 0.9, length: 3.2, chamferRadius: 0)
            system.birthLocation = .volume
            system.particleVelocity = 0.06
            system.particleVelocityVariation = 0.05
            system.spreadingAngle = 180
            system.acceleration = SCNVector3(0, 0.012, 0)
            let fade = CAKeyframeAnimation()
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.2, 0.75, 1]
            system.propertyControllers = [.opacity: SCNParticlePropertyController(animation: fade)]
            let node = SCNNode()
            node.position = SCNVector3(0, 0.6, 0)
            node.addParticleSystem(system)
            return node
        }

        private static func core(total: Int) -> SCNNode {
            let holder = SCNNode()
            holder.name = "core"
            holder.position = SCNVector3(0, 0.38, 0)
            let growth = 0.8 + min(0.6, log10(Double(max(total, 0)) + 1) * 0.3)
            let url = Bundle.main.url(forResource: "Bloom", withExtension: "usdz", subdirectory: "Bloom")
            if let url, let source = try? SCNScene(url: url, options: nil) {
                let bloom = source.rootNode.clone()
                let extent = Self.extent(of: bloom)
                let fit = Float(extent > 0.001 ? 0.62 / extent : 0.28) * Float(growth)
                bloom.scale = SCNVector3(fit, fit, fit)
                holder.addChildNode(bloom)
                bloom.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 24)))
            } else {
                let sphere = SCNSphere(radius: 0.2 * CGFloat(growth))
                sphere.segmentCount = 24
                let material = SCNMaterial()
                material.lightingModel = .physicallyBased
                material.diffuse.contents = UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 1)
                material.emission.contents = UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 0.6)
                sphere.materials = [material]
                holder.addChildNode(SCNNode(geometry: sphere))
            }
            holder.runAction(.repeatForever(.sequence([
                .moveBy(x: 0, y: 0.05, z: 0, duration: 2.2),
                .moveBy(x: 0, y: -0.05, z: 0, duration: 2.2)
            ])))
            return holder
        }

        private static func flower(_ flower: GardenFlower, index: Int, dark: Bool, now: Date) -> SCNNode {
            let root = SCNNode()
            root.name = "flower:\(flower.name)"
            let glow = MemoryGarden.glow(lastAdded: flower.lastAdded, now: now)
            let color = GardenPalette.uiColor(index, dark: dark)
            let stemColor = dark
                ? UIColor(red: 0.45, green: 0.72, blue: 0.52, alpha: 1)
                : UIColor(red: 0.26, green: 0.50, blue: 0.36, alpha: 1)
            let stemHeight: CGFloat = 0.55
            let stem = SCNCylinder(radius: 0.016, height: stemHeight)
            stem.radialSegmentCount = 8
            stem.materials = [Self.matte(stemColor)]
            let stemNode = SCNNode(geometry: stem)
            stemNode.position = SCNVector3(0, Float(stemHeight / 2), 0)
            root.addChildNode(stemNode)

            let leaf = SCNSphere(radius: 0.07)
            leaf.segmentCount = 10
            leaf.materials = [Self.matte(stemColor)]
            let leafNode = SCNNode(geometry: leaf)
            leafNode.scale = SCNVector3(1.0, 0.2, 0.45)
            leafNode.position = SCNVector3(0.06, 0.2, 0)
            leafNode.eulerAngles = SCNVector3(0, 0, 0.5)
            root.addChildNode(leafNode)

            let head = SCNNode()
            head.name = "head"
            head.position = SCNVector3(0, Float(stemHeight), 0)
            root.addChildNode(head)

            let petalCount = MemoryGarden.petals(count: flower.count)
            let petal = SCNSphere(radius: 0.1)
            petal.segmentCount = 12
            let petalMaterial = SCNMaterial()
            petalMaterial.lightingModel = .physicallyBased
            petalMaterial.diffuse.contents = color
            petalMaterial.emission.contents = color.withAlphaComponent(CGFloat(0.12 + 0.5 * glow))
            petalMaterial.roughness.contents = 0.4
            petalMaterial.metalness.contents = 0.0
            petal.materials = [petalMaterial]
            for item in 0..<petalCount {
                let pivot = SCNNode()
                pivot.eulerAngles = SCNVector3(0, Float(item) / Float(petalCount) * .pi * 2, 0)
                let hinge = SCNNode()
                hinge.name = "hinge"
                let blade = SCNNode(geometry: petal)
                blade.scale = SCNVector3(0.5, 0.16, 1.0)
                blade.position = SCNVector3(0, 0, 0.085)
                hinge.addChildNode(blade)
                pivot.addChildNode(hinge)
                head.addChildNode(pivot)
            }

            let center = SCNSphere(radius: 0.05)
            center.segmentCount = 12
            let centerMaterial = SCNMaterial()
            centerMaterial.lightingModel = .physicallyBased
            let gold = UIColor(red: 1, green: 0.82, blue: 0.42, alpha: 1)
            centerMaterial.diffuse.contents = gold
            centerMaterial.emission.contents = gold.withAlphaComponent(CGFloat(0.25 + 0.75 * glow))
            center.materials = [centerMaterial]
            let centerNode = SCNNode(geometry: center)
            centerNode.position = SCNVector3(0, 0.02, 0)
            head.addChildNode(centerNode)

            let haloPlane = SCNPlane(width: 0.55, height: 0.55)
            let haloMaterial = SCNMaterial()
            haloMaterial.lightingModel = .constant
            haloMaterial.diffuse.contents = Self.halo(color, key: "\(index)\(dark ? "d" : "l")")
            haloMaterial.blendMode = .add
            haloMaterial.writesToDepthBuffer = false
            haloMaterial.isDoubleSided = true
            haloPlane.materials = [haloMaterial]
            let halo = SCNNode(geometry: haloPlane)
            halo.name = "halo"
            halo.opacity = CGFloat(0.06 + 0.45 * glow)
            halo.constraints = [SCNBillboardConstraint()]
            head.addChildNode(halo)
            if glow > 0.55 {
                let base = halo.opacity
                halo.runAction(.repeatForever(.sequence([
                    .fadeOpacity(to: min(1, base + 0.2), duration: 1.6),
                    .fadeOpacity(to: base, duration: 1.4)
                ])))
            }

            let sway = 0.035 + 0.01 * Double(index % 3)
            root.runAction(.repeatForever(.sequence([
                .rotateTo(x: 0, y: 0, z: CGFloat(sway), duration: 2.1 + 0.2 * Double(index % 4)),
                .rotateTo(x: 0, y: 0, z: CGFloat(-sway), duration: 2.1 + 0.2 * Double(index % 4))
            ])))
            return root
        }

        private static func setPetals(in flower: SCNNode, open: Bool) {
            flower.enumerateChildNodes { node, _ in
                if node.name == "hinge" { node.eulerAngles = SCNVector3(open ? -0.38 : -1.35, 0, 0) }
            }
        }

        private static func openPetals(in flower: SCNNode, after delay: Double) {
            flower.enumerateChildNodes { node, _ in
                guard node.name == "hinge" else { return }
                let unfold = SCNAction.rotateTo(x: -0.38, y: 0, z: 0, duration: 0.9)
                unfold.timingMode = .easeOut
                node.runAction(.sequence([.wait(duration: delay), unfold]))
            }
        }

        private static func matte(_ color: UIColor) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = color
            material.roughness.contents = 0.6
            material.metalness.contents = 0.0
            return material
        }

        private static func halo(_ color: UIColor, key: String) -> UIImage {
            if let cached = halos[key] { return cached }
            let size = CGSize(width: 96, height: 96)
            let image = UIGraphicsImageRenderer(size: size).image { context in
                let colors = [color.withAlphaComponent(0.8).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
                guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
                let middle = CGPoint(x: 48, y: 48)
                context.cgContext.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 48, options: [])
            }
            halos[key] = image
            return image
        }

        private static func extent(of root: SCNNode) -> Float {
            let (low, high) = root.boundingBox
            let size = max(high.x - low.x, max(high.y - low.y, high.z - low.z))
            return size.isFinite ? size : 1
        }

        // MARK: Camera

        private func applyZoom() {
            let base = Self.cameraBase
            camera?.position = SCNVector3(base.x * zoom, base.y * zoom, base.z * zoom)
        }

        func fly(to name: String) {
            guard flying != name, let camera, let garden else { return }
            flying = name
            guard let node = garden.childNode(withName: "flower:\(name)", recursively: false) else { return }
            let target = node.presentation.convertPosition(SCNVector3(0, 0.55, 0), to: nil)
            let start = camera.position
            let destination = SCNVector3(
                start.x + (target.x - start.x) * 0.5,
                start.y + (target.y + 0.35 - start.y) * 0.5,
                start.z + (target.z - start.z) * 0.5
            )
            let move = SCNAction.move(to: destination, duration: 0.5)
            move.timingMode = .easeInEaseOut
            camera.runAction(move)
            let aim = SCNAction.move(to: target, duration: 0.5)
            aim.timingMode = .easeInEaseOut
            focus?.runAction(aim)
        }

        func resetCamera() {
            flying = nil
            focus?.removeAllActions()
            focus?.position = Self.focusBase
            camera?.removeAllActions()
            applyZoom()
        }

        // MARK: Gestures

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            // Vertical drags belong to the scroll view around the garden.
            return abs(velocity.x) > abs(velocity.y) * 1.15
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer.view === other.view
        }

        @objc func panned(_ gesture: UIPanGestureRecognizer) {
            guard let garden else { return }
            switch gesture.state {
            case .began:
                garden.removeAction(forKey: "spin")
                selection.prepare()
            case .changed:
                let dx = Float(gesture.translation(in: gesture.view).x)
                gesture.setTranslation(.zero, in: gesture.view)
                garden.eulerAngles.y += dx * 0.009
                let index = Int(floor(garden.eulerAngles.y / max(spacing, 0.01)))
                if index != tick {
                    tick = index
                    selection.selectionChanged()
                }
            case .ended, .cancelled:
                let velocity = Float(gesture.velocity(in: gesture.view).x)
                let coast = SCNAction.rotateBy(x: 0, y: CGFloat(velocity * 0.0016), z: 0, duration: 0.9)
                coast.timingMode = .easeOut
                garden.runAction(.sequence([coast, Self.idleSpin()]), forKey: "spin")
            default:
                break
            }
        }

        @objc func pinched(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                pinchStart = zoom
            case .changed:
                zoom = max(0.6, min(1.6, pinchStart / Float(max(gesture.scale, 0.05))))
                applyZoom()
            default:
                break
            }
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            let hits = view.hitTest(gesture.location(in: view), options: nil)
            for hit in hits {
                var node: SCNNode? = hit.node
                while let current = node {
                    if let name = current.name, name.hasPrefix("flower:") {
                        impact.impactOccurred()
                        if let head = current.childNode(withName: "head", recursively: false) {
                            head.runAction(.sequence([
                                .scale(to: 1.25, duration: 0.12),
                                .scale(to: 1.0, duration: 0.25)
                            ]))
                        }
                        onArrive(String(name.dropFirst("flower:".count)))
                        return
                    }
                    if current.name == "core" {
                        impact.impactOccurred(intensity: 0.5)
                        current.runAction(.sequence([.scale(to: 1.12, duration: 0.15), .scale(to: 1, duration: 0.3)]))
                        return
                    }
                    node = current.parent
                }
            }
        }
    }
}
