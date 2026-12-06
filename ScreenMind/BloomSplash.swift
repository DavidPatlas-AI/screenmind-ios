import AVFoundation
import SwiftUI

/// One play per cold start. UI tests skip it unless they pass `-UITestSplash`.
enum BloomSplashGate {
    static var finished = false
    enum Mode: Equatable { case hidden, still, video }

    static func mode(reduceMotion: Bool, lowPower: Bool, arguments: [String]) -> Mode {
        let splash = arguments.contains("-UITestSplash")
        let automated = arguments.contains("-UITestSeed") || arguments.contains("-UITestReset")
            || arguments.contains("-UITestTour") || arguments.contains("-UITestSkipSplash")
            || arguments.contains("-UITestWidgets")
        if splash {
            // The design reel looks for the skip button after launch returns.
            // A playing video keeps the app busy until the splash is already gone.
            return .still
        }
        if automated || finished { return .hidden }
        if reduceMotion || lowPower { return .still }
        return .video
    }
}

struct BloomSplash: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme
    @State private var visible = true
    @State private var formed = false

    private var mode: BloomSplashGate.Mode {
        BloomSplashGate.mode(
            reduceMotion: reduce,
            lowPower: MotionGate.lowPower,
            arguments: ProcessInfo.processInfo.arguments
        )
    }

    var body: some View {
        if visible, mode != .hidden {
            ZStack {
                Color(red: 0.016, green: 0.024, blue: 0.051).ignoresSafeArea()
                RadialGradient(colors: [Color(red: 0.35, green: 0.75, blue: 1).opacity(formed ? 0.45 : 0.9), .clear], center: .center, startRadius: 10, endRadius: 280)
                    .ignoresSafeArea()
                splashRays
                Image(formed ? "V3Gem" : "V3GemForming")
                    .resizable()
                    .scaledToFit()
                    .frame(width: formed ? 280 : 210)
                    .scaleEffect(formed ? 1 : 0.35)
                    .blur(radius: formed ? 0 : 6)
                    .shadow(color: Color(red: 0.35, green: 0.7, blue: 1).opacity(0.55), radius: 40)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    Spacer()
                    Text("REMBLOOM")
                        .font(.system(size: 34, weight: .heavy))
                        .tracking(6)
                        .foregroundStyle(LinearGradient(colors: [.white, Color(red: 0.66, green: 0.85, blue: 1)], startPoint: .top, endPoint: .bottom))
                        .opacity(formed ? 1 : 0.2)
                    Text("כל מה ששמרת, מסודר ומובן.")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .opacity(formed ? 1 : 0)
                    Button("דלג על הפתיח", action: dismiss)
                        .buttonStyle(.bordered)
                        .tint(NativeTheme.lime)
                        .padding(.bottom, 36)
                }
            }
            .onAppear {
                if mode == .still || MotionGate.quiet {
                    formed = true
                    guard !ProcessInfo.processInfo.arguments.contains("-UITestSplash") else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { dismiss() }
                } else {
                    withAnimation(.easeOut(duration: 1.5)) { formed = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { dismiss() }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("bloom.splash")
            .onAppear {
                if mode == .video, videoURL == nil { dismiss() }
            }
        }
    }

    private var splashRays: some View {
        ZStack {
            ForEach(0..<16, id: \.self) { index in
                Rectangle()
                    .fill(LinearGradient(colors: [Color.white.opacity(formed ? 0.45 : 0), .clear], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 180, height: 1.2)
                    .offset(x: 120)
                    .rotationEffect(.degrees(Double(index) * 22.5 + (formed ? 8 : 0)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var videoURL: URL? {
        let name = scheme == .dark ? "bloom-splash-dark" : "bloom-splash-light"
        return Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "Bloom")
    }

    private func dismiss() {
        BloomSplashGate.finished = true
        visible = false
    }
}

private struct BloomPlayer: UIViewRepresentable {
    var url: URL
    var onEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEnd: onEnd) }

    func makeUIView(context: Context) -> BloomPlayerView {
        let view = BloomPlayerView()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        view.player = player
        let center = NotificationCenter.default
        center.addObserver(context.coordinator, selector: #selector(Coordinator.ended), name: .AVPlayerItemDidPlayToEndTime, object: item)
        center.addObserver(context.coordinator, selector: #selector(Coordinator.ended), name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        center.addObserver(context.coordinator, selector: #selector(Coordinator.resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        context.coordinator.player = player
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak coordinator = context.coordinator] in
            coordinator?.finish()
        }
        return view
    }

    func updateUIView(_ uiView: BloomPlayerView, context: Context) {
        context.coordinator.onEnd = onEnd
    }

    static func dismantleUIView(_ uiView: BloomPlayerView, coordinator: Coordinator) {
        uiView.player?.pause()
        NotificationCenter.default.removeObserver(coordinator)
    }

    final class Coordinator: NSObject {
        var onEnd: () -> Void
        weak var player: AVPlayer?
        private var didFinish = false
        init(onEnd: @escaping () -> Void) { self.onEnd = onEnd }
        @objc func ended() { finish() }
        @objc func resume() {
            guard !didFinish else { return }
            player?.play()
        }
        func finish() {
            guard !didFinish else { return }
            didFinish = true
            let end = onEnd
            if Thread.isMainThread {
                end()
            } else {
                DispatchQueue.main.async(execute: end)
            }
        }
    }
}

private final class BloomPlayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var player: AVPlayer? {
        get { playerLayer.player }
        set {
            playerLayer.player = newValue
            playerLayer.videoGravity = .resizeAspect
            playerLayer.backgroundColor = UIColor.clear.cgColor
        }
    }
}
