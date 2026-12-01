import PhotosUI
import SwiftUI
import UIKit

struct ShareEditorView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var media: LoadedMediaItem
    @State private var trim: ClipTrimSelection
    @State private var isPlaying = false

    @State private var overviewThumbnails: [UIImage] = []
    @State private var detailThumbnails: [UIImage] = []

    @State private var showSwitchPicker = false
    @State private var showAspectSheet = false
    @State private var errorMessage: String?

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

                previewCard

                stepSection

                Button {
                    isPlaying = false
                    showAspectSheet = true
                } label: {
                    Text("下一步：选比例")
                }
                .buttonStyle(PrimaryCapsuleButtonStyle())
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
        .sheet(isPresented: $showAspectSheet) {
            ShareAspectSheet(media: media, trim: trim) {
                dismiss()
            }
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

            Text("做分享版")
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

    private var previewCard: some View {
        GeometryReader { geo in
            let ratio = max(0.45, media.naturalSize.width / max(1, media.naturalSize.height))
            let maxW = geo.size.width
            let maxH = max(220, geo.size.height)
            let width = min(maxW, maxH * ratio)
            let height = width / ratio

            ZStack(alignment: .bottom) {
                ClipLoopPlayerView(
                    videoURL: media.videoURL,
                    startTime: trim.startTime,
                    endTime: trim.endTime,
                    isPlaying: isPlaying,
                    isMuted: false
                )
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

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
                    .background(Capsule().fill(Color.black.opacity(0.44)))
                }
                .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
    }

    private var stepSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                StepNumberBadge(number: 1)
                Text("选片段：滑动下面的胶片条，把要分享的部分放进粉框")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.inkPrimary)
            }

            Text(String(format: "已选 %.1f 秒 · 原速播放，带声音（最长 5 秒）", trim.duration))
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.inkSecondary)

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

    private func loadThumbnails() async {
        async let overview = MediaLoader.generateThumbnails(for: media.videoURL, count: 14, maxHeight: 72)
        async let detail = MediaLoader.generateThumbnails(for: media.videoURL, count: 12, maxHeight: 120)
        overviewThumbnails = await overview
        detailThumbnails = await detail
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

struct ShareAspectSheet: View {
    @Environment(\.dismiss) private var dismiss

    let media: LoadedMediaItem
    let initialTrim: ClipTrimSelection
    var onFinished: (() -> Void)? = nil

    @State private var selectedRatio: ShareAspectRatio = .original
    @State private var normalizedPan: CGSize = .zero
    @State private var dragStartPan: CGSize?
    @State private var isGenerating = false
    @State private var savedOutput: GeneratedLivePhotoOutput?
    @State private var replayToken = 0
    @State private var errorMessage: String?

    init(media: LoadedMediaItem, trim: ClipTrimSelection, onFinished: (() -> Void)? = nil) {
        self.media = media
        self.initialTrim = trim
        self.onFinished = onFinished
    }

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            if let savedOutput {
                savedResultView(savedOutput)
            } else {
                aspectSelectionView
            }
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

    private var aspectSelectionView: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("分享版")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(AppTheme.inkPrimary)
                    Text("原速、带声音的实况照片，适合发给朋友")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.inkSecondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.inkPrimary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.9)))
                }
            }
            .padding(.top, 10)

            GeometryReader { geo in
                let ratio = selectedRatio.aspectRatio(naturalSize: media.naturalSize)
                let maxW = geo.size.width
                let maxH = max(240, geo.size.height)
                let frameW = min(maxW, maxH * ratio)
                let frameH = frameW / ratio

                ZStack(alignment: .bottom) {
                    ClipLoopPlayerView(
                        videoURL: media.videoURL,
                        startTime: initialTrim.startTime,
                        endTime: initialTrim.endTime,
                        isPlaying: true,
                        isMuted: false
                    )
                    .frame(width: frameW, height: frameH)
                    .offset(x: normalizedPan.width * 24, y: normalizedPan.height * 24)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard selectedRatio != .original else { return }
                                if dragStartPan == nil { dragStartPan = normalizedPan }
                                guard let base = dragStartPan else { return }
                                let nx = min(max(-1, base.width + value.translation.width / 80), 1)
                                let ny = min(max(-1, base.height + value.translation.height / 80), 1)
                                normalizedPan = CGSize(width: nx, height: ny)
                            }
                            .onEnded { _ in dragStartPan = nil }
                    )

                    if selectedRatio != .original {
                        HStack(spacing: 4) {
                            Image(systemName: "hand.draw")
                                .font(.system(size: 11))
                            Text("拖动画面调整位置")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        .padding(.bottom, 12)
                    }
                }
                .frame(width: frameW, height: frameH)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white, lineWidth: 2)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 8) {
                ForEach(ShareAspectRatio.allCases) { ratio in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedRatio = ratio
                            normalizedPan = .zero
                        }
                    } label: {
                        Text(ratio.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(selectedRatio == ratio ? .white : AppTheme.inkPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selectedRatio == ratio ? AppTheme.accent : Color.white)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(selectedRatio == ratio ? AppTheme.accent : AppTheme.cardBorder, lineWidth: 1)
                                    )
                            )
                    }
                }
            }

            Button {
                generateAndSaveShare()
            } label: {
                HStack(spacing: 8) {
                    if isGenerating {
                        ProgressView()
                            .tint(.white)
                        Text("正在生成分享版...")
                    } else {
                        Text("存入相册")
                    }
                }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle(isDisabled: isGenerating))
            .disabled(isGenerating)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private func savedResultView(_ output: GeneratedLivePhotoOutput) -> some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                    onFinished?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.inkPrimary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.9)))
                }
            }
            .padding(.top, 10)

            GeometryReader { geo in
                let ratio = selectedRatio.aspectRatio(naturalSize: media.naturalSize)
                let maxW = geo.size.width
                let maxH = max(240, geo.size.height)
                let frameW = min(maxW, maxH * ratio)
                let frameH = frameW / ratio

                ZStack(alignment: .topLeading) {
                    if output.livePhoto != nil {
                        LivePhotoPreviewRepresentable(livePhoto: output.livePhoto, replayToken: $replayToken)
                            .frame(width: frameW, height: frameH)
                    } else if let img = output.previewImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: frameW, height: frameH)
                            .clipped()
                    }

                    HStack(spacing: 4) {
                        Image(systemName: "livephoto")
                            .font(.system(size: 11, weight: .bold))
                        Text("LIVE")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.45)))
                    .padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white, lineWidth: 2)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    replayToken += 1
                }
            }
            .frame(maxHeight: .infinity)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(AppTheme.accent)
                    Text("分享版已存入相册")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppTheme.inkPrimary)
                }

                Text("发布时从相册选这张，记得保持「实况」开启\n点上面的画面可以再看一遍")
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.inkSecondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                PhotoLibrarySaver.openPhotosApp()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                    Text("去相册发布")
                }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle())

            Button {
                dismiss()
                onFinished?()
            } label: {
                Text("完成")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.inkPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        Capsule()
                            .fill(Color.white)
                            .overlay(Capsule().stroke(AppTheme.cardBorder, lineWidth: 1))
                    )
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
    }

    private func generateAndSaveShare() {
        isGenerating = true
        var trimCopy = initialTrim
        trimCopy.normalizedPan = normalizedPan

        Task {
            do {
                let output = try await LivePhotoGenerator.generateShareLivePhoto(
                    from: media,
                    trim: trimCopy,
                    aspectRatio: selectedRatio
                )
                try await PhotoLibrarySaver.saveLivePhoto(
                    imageURL: output.imageURL,
                    movURL: output.movURL
                )
                await MainActor.run {
                    self.isGenerating = false
                    withAnimation(.easeInOut(duration: 0.25)) {
                        self.savedOutput = output
                    }
                }
            } catch {
                await MainActor.run {
                    self.isGenerating = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
