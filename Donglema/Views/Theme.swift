import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

enum AppTheme {
    static let backgroundTop = Color(red: 0.985, green: 0.945, blue: 0.955)
    static let backgroundBottom = Color(red: 0.968, green: 0.915, blue: 0.935)
    static let accent = Color(red: 0.898, green: 0.415, blue: 0.525)
    static let accentPressed = Color(red: 0.820, green: 0.340, blue: 0.450)
    static let chipBackground = Color(red: 0.988, green: 0.922, blue: 0.940)
    static let cardBackground = Color.white
    static let cardBorder = Color(red: 0.935, green: 0.870, blue: 0.892)
    static let inkPrimary = Color(red: 0.115, green: 0.110, blue: 0.125)
    static let inkSecondary = Color(red: 0.450, green: 0.425, blue: 0.445)
    static let warningAmber = Color(red: 0.840, green: 0.490, blue: 0.080)

    static var pageBackground: some View {
        LinearGradient(
            colors: [backgroundTop, backgroundBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

struct PrimaryCapsuleButtonStyle: ButtonStyle {
    var isDisabled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                Capsule()
                    .fill(isDisabled ? AppTheme.accent.opacity(0.45) : (configuration.isPressed ? AppTheme.accentPressed : AppTheme.accent))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct ConcentricMotionBadge: View {
    var size: CGFloat = 54

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                .frame(width: size, height: size)
            Circle()
                .stroke(AppTheme.accent.opacity(0.65), lineWidth: 2.2)
                .frame(width: size * 0.72, height: size * 0.72)
            Circle()
                .stroke(AppTheme.accent, lineWidth: 2.5)
                .frame(width: size * 0.44, height: size * 0.44)
            Circle()
                .fill(AppTheme.accent)
                .frame(width: size * 0.16, height: size * 0.16)
        }
    }
}

struct StepNumberBadge: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(AppTheme.accent))
    }
}

struct LivePhotoPreviewRepresentable: UIViewRepresentable {
    let livePhoto: PHLivePhoto?
    @Binding var replayToken: Int

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.livePhoto = livePhoto
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        if uiView.livePhoto !== livePhoto {
            uiView.livePhoto = livePhoto
            if livePhoto != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    uiView.startPlayback(with: .full)
                }
            }
        }
        if context.coordinator.lastReplayToken != replayToken {
            context.coordinator.lastReplayToken = replayToken
            if livePhoto != nil {
                uiView.stopPlayback()
                uiView.startPlayback(with: .full)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator {
        var lastReplayToken: Int = 0
    }
}

struct ClipLoopPlayerView: UIViewRepresentable {
    let videoURL: URL
    let startTime: Double
    let endTime: Double
    let isPlaying: Bool
    let isMuted: Bool

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(url: videoURL, start: startTime, end: endTime, muted: isMuted)
        if isPlaying {
            view.play()
        }
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.updateRange(url: videoURL, start: startTime, end: endTime, isPlaying: isPlaying, muted: isMuted)
    }

    final class PlayerContainerView: UIView {
        private var player: AVPlayer?
        private let playerLayer = AVPlayerLayer()
        private var timeObserver: Any?
        private var currentURL: URL?
        private var rangeStart: Double = 0
        private var rangeEnd: Double = 3

        override init(frame: CGRect) {
            super.init(frame: frame)
            playerLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            playerLayer.frame = bounds
        }

        func configure(url: URL, start: Double, end: Double, muted: Bool) {
            currentURL = url
            rangeStart = start
            rangeEnd = end

            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = muted
            playerLayer.player = p
            player = p

            seekToStart()
            attachLoopObserver()
        }

        func updateRange(url: URL, start: Double, end: Double, isPlaying: Bool, muted: Bool) {
            if currentURL != url {
                detachObserver()
                configure(url: url, start: start, end: end, muted: muted)
            } else {
                let startChanged = abs(rangeStart - start) > 0.04
                rangeStart = start
                rangeEnd = end
                player?.isMuted = muted
                if startChanged && !isPlaying {
                    seekToStart()
                }
            }

            if isPlaying {
                play()
            } else {
                player?.pause()
            }
        }

        func play() {
            guard let player else { return }
            let cur = CMTimeGetSeconds(player.currentTime())
            if !cur.isFinite || cur < rangeStart || cur >= rangeEnd - 0.05 {
                seekToStart()
            }
            player.play()
        }

        private func seekToStart() {
            let t = CMTime(seconds: max(0, rangeStart), preferredTimescale: 600)
            player?.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        private func attachLoopObserver() {
            guard let player else { return }
            let interval = CMTime(seconds: 0.03, preferredTimescale: 600)
            timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
                guard let self else { return }
                let sec = CMTimeGetSeconds(time)
                if sec >= self.rangeEnd {
                    self.seekToStart()
                }
            }
        }

        private func detachObserver() {
            if let obs = timeObserver, let p = player {
                p.removeTimeObserver(obs)
                timeObserver = nil
            }
        }

        deinit {
            detachObserver()
        }
    }
}
