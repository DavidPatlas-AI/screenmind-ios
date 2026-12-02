import CoreMotion
import SceneKit
import SwiftUI
import UIKit

/// Shared motion gate. Reduced Motion and Low Power Mode skip the live scene,
/// the gyroscope, and repeating animations. Layout and labels stay the same.
enum MotionGate {
    static var reduce: Bool { UIAccessibility.isReduceMotionEnabled }
    static var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    /// UI tests launch under XCTest. A repeating animation keeps the app from
    /// going idle, so `launch()` times out and the next test cannot terminate it.
    static var uiTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-UITest") }
    }
    static var quiet: Bool { reduce || lowPower || uiTest }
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
    @ScaledMetric(relativeTo: .largeTitle) private var size = 34

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy))
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.769, green: 0.710, blue: 0.992),
                        Color(red: 0.941, green: 0.671, blue: 0.988),
                        Color(red: 0.404, green: 0.910, blue: 0.976)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Three slow lights at the top of a screen. Still when motion should be quiet.
struct AuroraField: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var drift = false

    var body: some View {
        ZStack {
            NativeTheme.canvas
            blob(Color(red: 0.486, green: 0.227, blue: 0.929), opacity: 0.90, size: 320, x: drift ? 36 : -28, y: drift ? -30 : 10)
            blob(Color(red: 0.055, green: 0.647, blue: 0.643), opacity: 0.75, size: 260, x: drift ? -48 : 40, y: drift ? 36 : -8)
            blob(Color(red: 0.925, green: 0.227, blue: 0.549), opacity: 0.55, size: 240, x: drift ? 18 : -24, y: drift ? 70 : 24)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduce, !MotionGate.lowPower else { return }
            withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) { drift = true }
        }
    }

    private func blob(_ color: Color, opacity: Double, size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(color.opacity(opacity))
            .frame(width: size, height: size)
            .blur(radius: 72)
            .offset(x: x, y: y)
    }
}

struct AuroraProminentButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .background(NativeTheme.brand, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: NativeTheme.violet.opacity(configuration.isPressed || reduce ? 0.2 : 0.5), radius: 16, y: 6)
            .scaleEffect(configuration.isPressed && !reduce ? 0.98 : 1)
            .animation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.78), value: configuration.isPressed)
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
            .scaleEffect(configuration.isPressed && !reduce ? 0.98 : 1)
            .animation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.78), value: configuration.isPressed)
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

    private var quiet: Bool { reduce || MotionGate.lowPower }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(quiet ? 0 : Double(tilt.roll) * 7), axis: (x: 0, y: 1, z: 0), perspective: 0.7)
            .rotation3DEffect(.degrees(quiet ? 0 : Double(-tilt.pitch) * 5), axis: (x: 1, y: 0, z: 0), perspective: 0.7)
            .onAppear { if !quiet { tilt.retain() } }
            .onDisappear { if !quiet { tilt.release() } }
    }
}

struct BloomEmpty: View {
    var symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var lifted = false

    var body: some View {
        Image("BloomMark")
            .resizable()
            .renderingMode(.original)
            .scaledToFit()
            .frame(width: 96, height: 96)
            .shadow(color: NativeTheme.violet.opacity(reduce ? 0.35 : 0.7), radius: reduce ? 8 : 18)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// One glass orb for המוח. It scales while typing and pulses when an answer arrives.
/// A still bloom stands in when motion should be quiet. The view does not render continuously.
struct MemoryOrb: View {
    var energy: CGFloat
    var pulse: Int
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Group {
            if reduce || MotionGate.lowPower {
                Image("BloomMark").resizable().renderingMode(.original).scaledToFit()
            } else {
                OrbScene(energy: energy, pulse: pulse)
            }
        }
        .frame(width: 72, height: 72)
        .accessibilityHidden(true)
    }
}

private struct OrbScene: UIViewRepresentable {
    var energy: CGFloat
    var pulse: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 30
        view.rendersContinuously = false
        view.isPlaying = false
        view.autoenablesDefaultLighting = false
        let scene = SCNScene()
        let sphere = SCNSphere(radius: 0.46)
        sphere.segmentCount = 36
        let glass = SCNMaterial()
        glass.lightingModel = .physicallyBased
        glass.diffuse.contents = UIColor(red: 0.18, green: 0.06, blue: 0.28, alpha: 1)
        glass.emission.contents = UIColor(red: 0.72, green: 0.32, blue: 0.98, alpha: 1)
        glass.emission.intensity = 0.55
        glass.metalness.contents = 0.15
        glass.roughness.contents = 0.06
        glass.transparency = 0.78
        glass.fresnelExponent = 1.4
        sphere.materials = [glass]
        let node = SCNNode(geometry: sphere)
        node.name = "orb"
        scene.rootNode.addChildNode(node)
        func lamp(_ color: UIColor, _ position: SCNVector3, energy: CGFloat) {
            let light = SCNLight()
            light.type = .omni
            light.color = color
            light.intensity = energy
            let lampNode = SCNNode()
            lampNode.light = light
            lampNode.position = position
            scene.rootNode.addChildNode(lampNode)
        }
        lamp(UIColor(red: 0.25, green: 0.95, blue: 0.88, alpha: 1), SCNVector3(1.4, 0.6, 1.8), energy: 900)
        lamp(UIColor(red: 0.98, green: 0.28, blue: 0.58, alpha: 1), SCNVector3(-1.5, -0.3, 1.2), energy: 700)
        lamp(UIColor(red: 0.55, green: 0.30, blue: 1, alpha: 1), SCNVector3(0.2, 1.4, 0.4), energy: 500)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = SCNVector3(0, 0, 2.15)
        scene.rootNode.addChildNode(camera)
        view.scene = scene
        view.pointOfView = camera
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        guard let node = view.scene?.rootNode.childNode(withName: "orb", recursively: false) else { return }
        let scale = 0.84 + min(1, max(0, energy)) * 0.32
        node.scale = SCNVector3(scale, scale * (0.92 + energy * 0.16), scale)
        node.geometry?.firstMaterial?.emission.intensity = 0.4 + energy * 0.85
        guard pulse != context.coordinator.lastPulse else { return }
        context.coordinator.lastPulse = pulse
        view.isPlaying = true
        let up = SCNAction.scale(to: scale * 1.14, duration: 0.16)
        let down = SCNAction.scale(to: scale, duration: 0.28)
        node.runAction(SCNAction.sequence([up, down])) { view.isPlaying = false }
    }

    final class Coordinator { var lastPulse = 0 }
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
