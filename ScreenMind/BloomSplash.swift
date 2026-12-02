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
            || arguments.contains("-UITestAudit")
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
                plate.ignoresSafeArea()
                if mode == .still {
                    Image("BloomSplashStill")
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(1.35)
                        .frame(maxWidth: 460)
                        .accessibilityHidden(true)
                        .onAppear {
                            guard !ProcessInfo.processInfo.arguments.contains("-UITestSplash") else { return }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { dismiss() }
                        }
                } else if let url = videoURL {
                    BloomPlayer(url: url, onEnd: dismiss)
                        .aspectRatio(1, contentMode: .fit)
                        .scaleEffect(1.35)
                        .frame(maxWidth: 460)
                        .accessibilityHidden(true)
                }
                VStack {
                    Spacer()
                    Button("דלג על הפתיח", action: dismiss)
                        .buttonStyle(.bordered)
                        .tint(NativeTheme.accent)
                        .padding(.bottom, 28)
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

    /// Matches the rendered plate. The bloom video is not the app canvas color.
    private var plate: Color {
        scheme == .dark
            ? Color(red: 89.0 / 255, green: 93.0 / 255, blue: 89.0 / 255)
            : Color(red: 1, green: 0.998, blue: 0.980)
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
