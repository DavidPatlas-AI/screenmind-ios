import CoreMotion
import SceneKit
import SwiftUI

/// Shared motion gate. Reduced Motion and Low Power Mode skip the live scene,
/// the gyroscope, and repeating animations. Layout and labels stay the same.
enum MotionGate {
    static var reduce: Bool { UIAccessibility.isReduceMotionEnabled }
    static var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var quiet: Bool { reduce || lowPower }
}

struct TopicStar: Identifiable, Equatable, Sendable {
    var name: String
    var count: Int
    var id: String { name }
}

enum TopicStars {
    static let limit = 8

    /// Topics the reader already filed, largest first. Empty collections are omitted.
    static func make(from captures: [Capture]) -> [TopicStar] {
        var counts: [String: Int] = [:]
        for capture in captures where !capture.isArchived {
            for key in MemoryReading.collectionKeys(capture) {
                counts[key, default: 0] += 1
            }
        }
        let stars = counts.map { pair in TopicStar(name: pair.key, count: pair.value) }
        let ordered = stars.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.name < rhs.name
        }
        return Array(ordered.prefix(limit))
    }
}

enum HeroID {
    static func key(_ id: String) -> String { "memory-hero-\(id)" }
}

struct ScreenTitle: View {
    var text: String
    @ScaledMetric(relativeTo: .largeTitle) private var size = 40

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(NativeTheme.ink)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CountLine: View {
    var value: Int
    var suffix: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = 0

    var body: some View {
        Text("\(shown) \(suffix)")
            .contentTransition(.numericText())
            .onAppear { jump(to: value, animate: !reduce) }
            .onChange(of: value) { _, new in jump(to: new, animate: !reduce) }
    }

    private func jump(to new: Int, animate: Bool) {
        if animate {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { shown = new }
        } else {
            shown = new
        }
    }
}

struct InsightLine: View {
    var message: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var ready = false

    var body: some View {
        Text(ready || reduce ? message : zeroed)
            .contentTransition(.numericText())
            .onAppear {
                if reduce { ready = true } else {
                    withAnimation(.snappy.delay(0.15)) { ready = true }
                }
            }
    }

    private var zeroed: String {
        String(message.map { $0.isNumber ? Character("0") : $0 })
    }
}

struct DepthCard: ViewModifier {
    var radius: CGFloat = 22
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(scheme == .dark ? 0.12 : 0.55), lineWidth: 1)
            )
            .shadow(
                color: Color(red: 0.09, green: 0.24, blue: 0.21).opacity(scheme == .dark ? 0.38 : 0.14),
                radius: 14,
                y: 8
            )
    }
}

extension View {
    func depthCard(radius: CGFloat = 22) -> some View { modifier(DepthCard(radius: radius)) }

    func riseIn(index: Int) -> some View { modifier(RiseIn(index: index)) }
}

struct DepthPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .rotation3DEffect(
                .degrees(configuration.isPressed && !reduce ? 6 : 0),
                axis: (x: 0.2, y: 1, z: 0),
                perspective: 0.65
            )
            .animation(.spring(response: 0.32, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

struct RiseIn: ViewModifier {
    var index: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var settled = false

    func body(content: Content) -> some View {
        content
            .offset(y: settled || reduce ? 0 : 14)
            .onAppear {
                guard !reduce else { settled = true; return }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.8).delay(min(Double(index), 7) * 0.04)) {
                    settled = true
                }
            }
    }
}

struct TabSettle: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .scaleEffect(reduce ? 1 : scale)
            .onChange(of: active) { _, isActive in
                guard isActive, !reduce else { scale = 1; return }
                scale = 0.985
                withAnimation(.spring(response: 0.4, dampingFraction: 0.74)) { scale = 1 }
            }
    }
}

struct ScanShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var phase: CGFloat = -0.8

    func body(content: Content) -> some View {
        content.overlay {
            if !reduce {
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.55), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.38)
                    .offset(x: phase * geo.size.width)
                    .onAppear {
                        withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                            phase = 1.35
                        }
                    }
                }
                .allowsHitTesting(false)
                .clipped()
            }
        }
    }
}

struct HeroMatch: ViewModifier {
    var namespace: Namespace.ID?
    var id: String

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: HeroID.key(id), in: namespace)
        } else {
            content
        }
    }
}

/// One motion manager for the poster and the detail photo. It stays off when
/// the device cannot tilt, or when motion would be wasted.
final class DeviceTilt: ObservableObject {
    static let shared = DeviceTilt()
    @Published var roll: CGFloat = 0
    @Published var pitch: CGFloat = 0
    private let motion = CMMotionManager()
    private var users = 0

    func retain() {
        users += 1
        guard users == 1 else { return }
        guard !MotionGate.quiet, motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let roll = CGFloat(max(-0.3, min(0.3, data.attitude.roll)))
            let pitch = CGFloat(max(-0.3, min(0.3, data.attitude.pitch)))
            let nextRoll = self.roll * 0.86 + roll * 0.14
            let nextPitch = self.pitch * 0.86 + pitch * 0.14
            // Every glass sheen observes this object. Skip sub-pixel changes so a
            // phone resting on a table does not redraw the screen 30 times a second.
            guard abs(nextRoll - self.roll) > 0.0015 || abs(nextPitch - self.pitch) > 0.0015 else { return }
            self.roll = nextRoll
            self.pitch = nextPitch
        }
    }

    func release() {
        users = max(0, users - 1)
        guard users == 0 else { return }
        motion.stopDeviceMotionUpdates()
        roll = 0
        pitch = 0
    }
}

struct ParallaxTilt: ViewModifier {
    @ObservedObject private var tilt = DeviceTilt.shared
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(reduce ? 0 : Double(tilt.roll) * 14), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .rotation3DEffect(.degrees(reduce ? 0 : Double(tilt.pitch) * -10), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
            .onAppear { DeviceTilt.shared.retain() }
            .onDisappear { DeviceTilt.shared.release() }
    }
}

struct BloomEmpty: View {
    var symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var lifted = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(NativeTheme.surface)
                .frame(width: 96, height: 72)
                .rotationEffect(.degrees(-8))
                .offset(x: -26, y: lifted ? -6 : 4)
                .shadow(color: Color(red: 0.09, green: 0.24, blue: 0.21).opacity(0.12), radius: 10, y: 6)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(NativeTheme.mint)
                .frame(width: 96, height: 72)
                .rotationEffect(.degrees(8))
                .offset(x: 24, y: lifted ? 4 : 8)
            Image("BloomMark")
                .resizable()
                .renderingMode(.original)
                .scaledToFit()
                .frame(width: 64, height: 64)
                .scaleEffect(lifted || reduce ? 1 : 0.92)
                .rotationEffect(.degrees(lifted && !reduce ? 8 : 0))
                .offset(y: lifted && !reduce ? -6 : 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 108)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduce else { return }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { lifted = true }
        }
    }
}

struct TopicConstellation: View {
    var topics: [TopicStar]
    var onSelect: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme
    @State private var flight: String?
    @State private var playing = false

    private var quiet: Bool { reduce || MotionGate.lowPower || topics.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if quiet {
                    TopicRing(topics: topics) { open($0) }
                } else {
                    TopicScene(topics: topics, dark: scheme == .dark, playing: playing, flight: flight) { name in
                        open(name)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 168)
            .onAppear { playing = true }
            .onDisappear { playing = false }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("מפת הנושאים")
            .accessibilityValue(topics.map { "\($0.name), \($0.count)" }.joined(separator: "، "))

            Text(topics.map { "\($0.name) · \($0.count)" }.joined(separator: "   "))
                .font(.caption.weight(.semibold))
                .foregroundStyle(NativeTheme.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let first = topics.first {
                Button { open(first.name) } label: {
                    Text("היכנס ל\(first.name)")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(NativeTheme.accent)
                .accessibilityLabel("היכנס לנושא \(first.name)")
            }
        }
    }

    private func open(_ name: String) {
        if !quiet { flight = name }
        let select = onSelect
        let delay = quiet ? 0.0 : 0.35
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            select(name)
        }
    }
}

private struct TopicRing: View {
    var topics: [TopicStar]
    var onSelect: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = min(geo.size.width, geo.size.height) * 0.34
            ZStack {
                Circle()
                    .stroke(NativeTheme.accent.opacity(0.35), lineWidth: 1)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)
                Image("BloomMark")
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .position(center)
                ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                    let angle = -Double.pi / 2 + (Double(index) / Double(topics.count)) * 2 * Double.pi
                    let point = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * radius,
                        y: center.y + CGFloat(sin(angle)) * radius
                    )
                    Button { onSelect(topic.name) } label: {
                        VStack(spacing: 2) {
                            Circle()
                                .fill(NativeTheme.accent.opacity(0.9))
                                .frame(width: 16 + CGFloat(min(topic.count, 6)) * 2, height: 16 + CGFloat(min(topic.count, 6)) * 2)
                            Text("\(topic.count)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(NativeTheme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("היכנס לנושא \(topic.name)")
                    .position(point)
                }
            }
        }
    }
}

private struct TopicScene: UIViewRepresentable {
    var topics: [TopicStar]
    var dark: Bool
    var playing: Bool
    var flight: String?
    var onArrive: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onArrive: onArrive) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .none
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        view.isPlaying = true
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        view.addGestureRecognizer(tap)
        context.coordinator.rebuild(topics, dark: dark, in: view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.onArrive = onArrive
        let signature = topics.map { "\($0.name)#\($0.count)" }.joined(separator: "|") + (dark ? "d" : "l")
        if context.coordinator.signature != signature {
            context.coordinator.rebuild(topics, dark: dark, in: uiView)
        }
        if let flight, flight != context.coordinator.flying {
            context.coordinator.fly(to: flight, in: uiView)
        }
        uiView.rendersContinuously = playing
        uiView.isPlaying = playing
    }

    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        uiView.isPlaying = false
        uiView.scene = nil
    }

    final class Coordinator: NSObject {
        var onArrive: (String) -> Void
        var signature = ""
        var flying: String?
        init(onArrive: @escaping (String) -> Void) { self.onArrive = onArrive }

        func rebuild(_ topics: [TopicStar], dark: Bool, in view: SCNView) {
            signature = topics.map { "\($0.name)#\($0.count)" }.joined(separator: "|") + (dark ? "d" : "l")
            flying = nil
            let scene = SCNScene()
            let orbit = SCNNode()
            orbit.name = "orbit"
            scene.rootNode.addChildNode(orbit)

            orbit.addChildNode(Self.bloomCore())

            let count = max(topics.count, 1)
            for (index, topic) in topics.enumerated() {
                let angle = Double(index) / Double(count) * 2 * Double.pi
                let position = SCNVector3(
                    Float(cos(angle) * 1.15),
                    Float(sin(Double(index) * 1.7) * 0.42),
                    Float(sin(angle) * 1.15)
                )
                let radius = CGFloat(0.16) + CGFloat(0.02) * CGFloat(min(topic.count, 6))
                let sphere = SCNSphere(radius: radius)
                sphere.segmentCount = 24
                sphere.materials = [Self.glow(dark: dark, strong: false)]
                let node = SCNNode(geometry: sphere)
                node.position = position
                node.name = "topic:\(topic.name)"
                orbit.addChildNode(node)
                orbit.addChildNode(Self.link(to: position, dark: dark))
            }

            orbit.runAction(.repeatForever(.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 22)))

            let cameraNode = SCNNode()
            cameraNode.name = "camera"
            cameraNode.camera = SCNCamera()
            cameraNode.camera?.fieldOfView = 46
            cameraNode.camera?.zNear = 0.05
            cameraNode.camera?.zFar = 30
            cameraNode.position = SCNVector3(0, 0.55, 3.05)
            scene.rootNode.addChildNode(cameraNode)

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 220
            scene.rootNode.addChildNode(ambient)
            let key = SCNNode()
            key.light = SCNLight()
            key.light?.type = .omni
            key.light?.intensity = 420
            key.position = SCNVector3(1.2, 2.2, 3)
            scene.rootNode.addChildNode(key)

            view.scene = scene
            view.pointOfView = cameraNode
        }

        func fly(to name: String, in view: SCNView) {
            guard flying != name, let camera = view.pointOfView else { return }
            flying = name
            let node = view.scene?.rootNode.childNode(withName: "topic:\(name)", recursively: true)
            let target = node?.presentation.worldPosition ?? SCNVector3(0, 0, 0)
            let dest = SCNVector3(target.x * 0.45, target.y * 0.45 + 0.15, target.z * 0.45 + 1.15)
            camera.runAction(.move(to: dest, duration: 0.55))
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            let hits = view.hitTest(gesture.location(in: view), options: nil)
            guard let node = hits.first?.node else { return }
            let named = [node.name, node.parent?.name].compactMap { $0 }.first { $0.hasPrefix("topic:") }
            guard let named else { return }
            onArrive(String(named.dropFirst("topic:".count)))
        }

        private static func bloomCore() -> SCNNode {
            let holder = SCNNode()
            let url = Bundle.main.url(forResource: "Bloom", withExtension: "usdz", subdirectory: "Bloom")
            let scene = url.flatMap { try? SCNScene(url: $0, options: nil) }
            guard let scene else {
                let core = SCNSphere(radius: 0.18)
                core.segmentCount = 16
                core.materials = [glow(dark: false, strong: true)]
                holder.addChildNode(SCNNode(geometry: core))
                return holder
            }
            let bloom = scene.rootNode.clone()
            bloom.name = "bloom"
            let extent = Self.extent(of: bloom)
            let fit: Float = extent > 0.001 ? 0.58 / extent : 0.28
            bloom.scale = SCNVector3(fit, fit, fit)
            holder.addChildNode(bloom)
            bloom.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 18)))
            let up = CGFloat(fit) * 1.08
            bloom.runAction(.repeatForever(.sequence([
                .scale(to: up, duration: 1.7),
                .scale(to: CGFloat(fit), duration: 1.7)
            ])))
            return holder
        }

        private static func extent(of root: SCNNode) -> Float {
            var minV = SCNVector3(Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude, Float.greatestFiniteMagnitude)
            var maxV = SCNVector3(-Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude, -Float.greatestFiniteMagnitude)
            var found = false
            let visit: (SCNNode) -> Void = { node in
                guard node.geometry != nil else { return }
                found = true
                let box = node.boundingBox
                let xs: [Float] = [box.min.x, box.max.x]
                let ys: [Float] = [box.min.y, box.max.y]
                let zs: [Float] = [box.min.z, box.max.z]
                for x in xs {
                    for y in ys {
                        for z in zs {
                            let point = node.convertPosition(SCNVector3(x, y, z), to: root)
                            minV.x = min(minV.x, point.x)
                            minV.y = min(minV.y, point.y)
                            minV.z = min(minV.z, point.z)
                            maxV.x = max(maxV.x, point.x)
                            maxV.y = max(maxV.y, point.y)
                            maxV.z = max(maxV.z, point.z)
                        }
                    }
                }
            }
            visit(root)
            root.enumerateChildNodes { node, _ in visit(node) }
            guard found else { return 1 }
            return max(maxV.x - minV.x, max(maxV.y - minV.y, maxV.z - minV.z))
        }

        private static func glow(dark: Bool, strong: Bool) -> SCNMaterial {
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            let color = dark
                ? UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 1)
                : UIColor(red: 0.11, green: 0.40, blue: 0.36, alpha: 1)
            material.diffuse.contents = color
            material.emission.contents = color.withAlphaComponent(strong ? 0.85 : 0.45)
            material.metalness.contents = 0.15
            material.roughness.contents = 0.35
            return material
        }

        private static func link(to position: SCNVector3, dark: Bool) -> SCNNode {
            let length = CGFloat(hypot(hypot(position.x, position.y), position.z))
            let cylinder = SCNCylinder(radius: 0.012, height: max(length, CGFloat(0.05)))
            cylinder.radialSegmentCount = 6
            let material = SCNMaterial()
            material.lightingModel = .constant
            let color = dark
                ? UIColor(red: 0.49, green: 0.78, blue: 0.72, alpha: 0.55)
                : UIColor(red: 0.11, green: 0.40, blue: 0.36, alpha: 0.4)
            material.diffuse.contents = color
            material.emission.contents = color
            cylinder.materials = [material]
            let node = SCNNode(geometry: cylinder)
            node.position = SCNVector3(position.x / 2, position.y / 2, position.z / 2)
            node.look(at: position, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
            return node
        }
    }
}
