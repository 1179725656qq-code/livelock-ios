import PhotosUI
import SwiftUI
import UIKit

struct LockScreenEditorView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var media: LoadedMediaItem
    @State private var trim: ClipTrimSelection
    @State private var rhythm: RhythmMode = .gentle
    @State private var isPlaying = false

    @State private var overviewThumbnails: [UIImage] = []
    @State private var detailThumbnails: [UIImage] = []

    @State private var showSwitchPicker = false
    @State private var isGenerating = false
    @State private var generatedOutput: GeneratedLivePhotoOutput?
    @State private var errorMessage: String?

    @State private var dragStartPan: CGSize?

    init(initialMedia: LoadedMediaItem) {
        _media = State(initialValue: initialMedia)
        let defaultEnd = min(initialMedia.duration, AppConfig.recommendedLockScreenMaxDuration)
        _trim = State(initialValue: ClipTrimSelection(startTime: 0, endTime: max(AppConfig.minimumClipDuration, defaultEnd)))
    }

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            VStack(spacing: 14) {
                topBar

                lockScreenPreview
                    .padding(.top, 2)

                stepOneSection

                stepTwoSection

                Button {
                    generateLockScreen()
                } label: {
                    Text("生成锁屏壁纸")
                }
                .buttonStyle(PrimaryCapsuleButtonStyle(isDisabled: isGenerating))
                .disabled(isGenerating)
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .task(id: media.id) {
            await loadThumbnails()
        }
        .sheet(isPresented: $showSwitchPicker) {
            SystemMediaPicker { result in
                handleReplacement(result)
            } onCancel: {}
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $generatedOutput) { output in
            LockScreenResultView(
                media: media,
                output: output,
                onReAdjust: { generatedOutput = nil },
                onMakeAnother: {
                    generatedOutput = nil
                    dismiss()
                }
            )
        }
        .alert("提示", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.inkPrimary)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.9)))
            }

            Spacer()

            Text("做锁屏壁纸")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppTheme.inkPrimary)

            Spacer()

            Button {
                isPlaying = false
                showSwitchPicker = true
            } label: {
                Text("换一个")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.9)))
            }
        }
        .padding(.top, 4)
    }

    private var lockScreenPreview: some View {
        GeometryReader { geo in
            let height = max(240, geo.size.height)
            let width = height * (9.0 / 19.5)

            ZStack {
                ClipLoopPlayerView(
                    videoURL: media.videoURL,
                    startTime: trim.startTime,
                    endTime: trim.endTime,
                    isPlaying: isPlaying,
                    isMuted: true
                )
                .frame(width: width, height: height)
                .offset(x: trim.normalizedPan.width * 24, y: trim.normalizedPan.height * 24)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if dragStartPan == nil { dragStartPan = trim.normalizedPan }
                            guard let base = dragStartPan else { return }
                            let nx = min(max(-1, base.width + value.translation.width / 80), 1)
                            let ny = min(max(-1, base.height + value.translation.height / 80), 1)
                            trim.normalizedPan = CGSize(width: nx, height: ny)
                        }
                        .onEnded { _ in dragStartPan = nil }
                )

                // Mock iPhone Lock Screen Overlay
                VStack(spacing: 4) {
                    Capsule()
                        .fill(Color.black)
                        .frame(width: 78, height: 22)
                        .padding(.top, 10)

                    Text(Date.now, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .padding(.top, 8)

                    Text(Date.now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 5, y: 2)

                    Spacer()

                    Button {
                        isPlaying.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 11))
                            Text(isPlaying ? "暂停" : "播放选区")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.42)))
                    }
                    .padding(.bottom, 16)
                }
                .frame(width: width, height: height)

                if isGenerating {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .frame(width: width * 0.84, height: 92)
                        .overlay(
                            VStack(spacing: 6) {
                                ProgressView()
                                    .tint(AppTheme.accent)
                                Text("正在做会动的锁屏")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(AppTheme.inkPrimary)
                                Text("大约需要几秒钟")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(AppTheme.inkSecondary)
                            }
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 34, style: .continuous)
                    .stroke(Color.white, lineWidth: 3.5)
                    .frame(width: width, height: height)
                    .shadow(color: Color.black.opacity(0.10), radius: 14, y: 6)
                    .allowsHitTesting(false)
            )
        }
        .frame(maxHeight: .infinity)
    }

    private var stepOneSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                StepNumberBadge(number: 1)
                Text("选动作：滑动下面的胶片条，把动作放进粉框")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.inkPrimary)
            }

            HStack(spacing: 5) {
                Text(String(format: "已选 %.1f 秒", trim.duration))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(trim.isOverRecommendedDuration ? AppTheme.warningAmber : AppTheme.inkSecondary)

                Text("·")
                    .foregroundStyle(AppTheme.inkSecondary)

                if trim.isOverRecommendedDuration {
                    Text("⚠️ 超过 3 秒，动作会变得更急（最长 5 秒）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.warningAmber)
                } else {
                    Text("拖动粉框两头调长短，3 秒以内最明显")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.inkSecondary)
                }
            }

            FilmstripTimelineView(
                duration: media.duration,
                overviewThumbnails: overviewThumbnails,
                detailThumbnails: detailThumbnails,
                startTime: $trim.startTime,
                endTime: $trim.endTime
            )
            .padding(.top, 2)
        }
    }

    private var stepTwoSection: some View {
        HStack(spacing: 10) {
            StepNumberBadge(number: 2)
            Text("选节奏")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(AppTheme.inkPrimary)

            HStack(spacing: 6) {
                ForEach(RhythmMode.allCases) { mode in
                    Button {
                        rhythm = mode
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(rhythm == mode ? Color.white : AppTheme.inkPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(rhythm == mode ? AppTheme.accent : Color.white)
                                    .overlay(
                                        Capsule()
                                            .stroke(rhythm == mode ? AppTheme.accent : AppTheme.cardBorder, lineWidth: 1)
                                    )
                            )
                    }
                }
            }

            Text(rhythm.subtitle)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.inkSecondary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
    }

    private func loadThumbnails() async {
        async let overview = MediaLoader.generateThumbnails(for: media.videoURL, count: 14, maxHeight: 72)
        async let detail = MediaLoader.generateThumbnails(for: media.videoURL, count: 12, maxHeight: 120)
        overviewThumbnails = await overview
        detailThumbnails = await detail
    }

    private func generateLockScreen() {
        isPlaying = false
        isGenerating = true
        Task {
            do {
                let output = try await LivePhotoGenerator.generateLockScreen(
                    from: media,
                    trim: trim,
                    rhythm: rhythm
                )
                await MainActor.run {
                    self.isGenerating = false
                    self.generatedOutput = output
                }
            } catch {
                await MainActor.run {
                    self.isGenerating = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleReplacement(_ result: Result<PHPickerResult, Error>) {
        switch result {
        case .failure(let err):
            errorMessage = err.localizedDescription
        case .success(let pickerResult):
            Task {
                do {
                    MediaLoader.cleanupTemporaryFiles()
                    let newMedia = try await MediaLoader.loadFromPickerResult(pickerResult)
                    await MainActor.run {
                        self.media = newMedia
                        let defaultEnd = min(newMedia.duration, AppConfig.recommendedLockScreenMaxDuration)
                        self.trim = ClipTrimSelection(
                            startTime: 0,
                            endTime: max(AppConfig.minimumClipDuration, defaultEnd)
                        )
                    }
                } catch {
                    await MainActor.run {
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}
