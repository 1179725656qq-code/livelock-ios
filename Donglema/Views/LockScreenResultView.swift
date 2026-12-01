import PhotosUI
import SwiftUI

struct LockScreenResultView: View {
    @EnvironmentObject private var purchaseManager: PurchaseManager

    let media: LoadedMediaItem
    let output: GeneratedLivePhotoOutput
    let onReAdjust: () -> Void
    let onMakeAnother: () -> Void

    @State private var replayToken = 0
    @State private var isSaving = false
    @State private var didSave = false
    @State private var tutorialPage = 0
    @State private var showPaywall = false
    @State private var showShareSheet = false
    @State private var showTroubleshooting = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            if didSave {
                postSaveView
            } else {
                preSaveView
            }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallSheet()
        }
        .sheet(isPresented: $showShareSheet) {
            ShareAspectSheet(media: media, trim: output.trimSelection)
        }
        .sheet(isPresented: $showTroubleshooting) {
            TroubleshootingSheet()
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

    private var preSaveView: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    onReAdjust()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                        Text("重新调整")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(AppTheme.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.9)))
                }
                Spacer()
            }
            .padding(.top, 4)

            Text("预览：锁屏亮起时会这样动")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.inkPrimary)

            GeometryReader { geo in
                let height = max(260, geo.size.height)
                let width = height * (9.0 / 19.5)

                ZStack {
                    if output.livePhoto != nil {
                        LivePhotoPreviewRepresentable(livePhoto: output.livePhoto, replayToken: $replayToken)
                            .frame(width: width, height: height)
                    } else if let previewImg = output.previewImage {
                        Image(uiImage: previewImg)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height)
                            .clipped()
                    }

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
                    }
                    .frame(width: width, height: height)
                    .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .stroke(Color.white, lineWidth: 3.5)
                        .shadow(color: Color.black.opacity(0.10), radius: 14, y: 6)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    replayToken += 1
                }
            }
            .frame(maxHeight: .infinity)

            Text("大致预览，以锁屏实际效果为准。背景灯光一直在闪的视频（如演唱会），锁屏上可能不会动 · 点画面再看一次")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)

            Button {
                if !purchaseManager.isUnlockedForever {
                    showPaywall = true
                }
            } label: {
                if purchaseManager.isUnlockedForever {
                    Text("已永久解锁 · 无限次保存")
                        .foregroundStyle(AppTheme.inkSecondary)
                } else if purchaseManager.remainingFreeSaves > 0 {
                    Text("还可免费保存 \(purchaseManager.remainingFreeSaves) 张 · 解锁无限")
                        .foregroundStyle(AppTheme.inkSecondary)
                } else {
                    Text("免费次数已用完 · 解锁无限制作")
                        .foregroundStyle(AppTheme.accent)
                        .underline()
                }
            }
            .font(.system(size: 13, weight: .medium))

            Button {
                saveToPhotos()
            } label: {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                        Text("正在保存...")
                    } else {
                        Text("存入相册")
                    }
                }
            }
            .buttonStyle(PrimaryCapsuleButtonStyle(isDisabled: isSaving))
            .disabled(isSaving)

            Button {
                showShareSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane")
                        .font(.system(size: 12))
                    Text("再存一份分享版")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AppTheme.inkPrimary)
                    Text("原速带声音")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.inkSecondary)
                }
            }
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private var postSaveView: some View {
        VStack(spacing: 14) {
            HStack {
                Button {
                    onReAdjust()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                        Text("重新调整")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(AppTheme.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.9)))
                }
                Spacer()
            }
            .padding(.top, 4)

            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(AppTheme.accent)
                Text("已存入相册，照这 3 步设成锁屏")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppTheme.inkPrimary)
            }

            TabView(selection: $tutorialPage) {
                tutorialSlide(
                    stepNumber: 1,
                    text: "在「照片」里打开刚存的这张，点左下角的分享按钮",
                    illustration: { tutorialStep1Graphic }
                )
                .tag(0)

                tutorialSlide(
                    stepNumber: 2,
                    text: "在分享菜单里往下滑，选「用作墙纸」",
                    illustration: { tutorialStep2Graphic }
                )
                .tag(1)

                tutorialSlide(
                    stepNumber: 3,
                    text: "确认左下角的「实况」按钮是打开的（没有斜线），再点右上角「添加」",
                    illustration: { tutorialStep3Graphic }
                )
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxHeight: .infinity)

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(tutorialPage == idx ? AppTheme.accent : AppTheme.accent.opacity(0.25))
                        .frame(width: tutorialPage == idx ? 18 : 7, height: 7)
                        .animation(.easeInOut(duration: 0.2), value: tutorialPage)
                }
            }

            Button {
                PhotoLibrarySaver.openPhotosApp()
            } label: {
                VStack(spacing: 2) {
                    Text("打开照片")
                        .font(.system(size: 17, weight: .semibold))
                    Text("就是相册最新那一张")
                        .font(.system(size: 11))
                        .opacity(0.88)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Capsule().fill(AppTheme.accent))
            }

            HStack {
                Button {
                    showTroubleshooting = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "questionmark.circle")
                        Text("锁屏不动？")
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.inkSecondary)
                }

                Spacer()

                Button {
                    onMakeAnother()
                } label: {
                    Text("再做一张")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.inkPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(Color.white)
                                .overlay(Capsule().stroke(AppTheme.cardBorder, lineWidth: 1))
                        )
                }
            }

            Button {
                showShareSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane")
                        .font(.system(size: 12))
                    Text("再存一份分享版")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AppTheme.inkPrimary)
                    Text("原速带声音")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.inkSecondary)
                }
            }
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }

    private func tutorialSlide<Content: View>(
        stepNumber: Int,
        text: String,
        @ViewBuilder illustration: () -> Content
    ) -> some View {
        VStack(spacing: 14) {
            illustration()
                .frame(maxWidth: 250, maxHeight: .infinity)

            HStack(alignment: .top, spacing: 8) {
                StepNumberBadge(number: stepNumber)
                Text(text)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.inkPrimary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
        }
    }

    private var tutorialStep1Graphic: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(red: 0.10, green: 0.10, blue: 0.12))
            VStack {
                HStack {
                    Text("今天")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("LIVE")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.white.opacity(0.18)))
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                Spacer()

                if let img = output.previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 196, height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(0.15))
                        .frame(width: 196, height: 220)
                }

                Spacer()

                HStack(spacing: 26) {
                    ZStack {
                        Circle()
                            .stroke(AppTheme.accent, lineWidth: 2.5)
                            .frame(width: 34, height: 34)
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AppTheme.accent)
                    }
                    Image(systemName: "heart")
                        .foregroundStyle(.white.opacity(0.75))
                    Image(systemName: "info.circle")
                        .foregroundStyle(.white.opacity(0.75))
                    Image(systemName: "trash")
                        .foregroundStyle(.white.opacity(0.75))
                }
                .padding(.bottom, 16)
            }
        }
    }

    private var tutorialStep2Graphic: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(red: 0.14, green: 0.14, blue: 0.16))
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    if let img = output.previewImage {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 38, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已选择 1 张实况照片")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("轻点下方选项")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)

                VStack(spacing: 8) {
                    mockShareRow(icon: "square.on.square", title: "拷贝", highlighted: false)
                    mockShareRow(icon: "folder", title: "存储到“文件”", highlighted: false)
                    mockShareRow(icon: "photo.on.rectangle", title: "用作墙纸", highlighted: true)
                    mockShareRow(icon: "eye.slash", title: "隐藏", highlighted: false)
                }
                .padding(.horizontal, 14)

                Spacer()
            }
        }
    }

    private var tutorialStep3Graphic: some View {
        ZStack {
            if let img = output.previewImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(red: 0.16, green: 0.16, blue: 0.19))
            }

            VStack {
                HStack {
                    Text("取消")
                        .font(.system(size: 11))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.black.opacity(0.4)))
                    Spacer()
                    Text("添加")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AppTheme.accent))
                        .overlay(Capsule().stroke(.white, lineWidth: 1.5))
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)

                Text("07:41")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
                    .padding(.top, 8)

                Spacer()

                HStack {
                    ZStack {
                        Circle()
                            .stroke(AppTheme.accent, lineWidth: 2.5)
                            .frame(width: 34, height: 34)
                        Image(systemName: "livephoto")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text("自然")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
        }
    }

    private func mockShareRow(icon: String, title: String, highlighted: Bool) -> some View {
        HStack {
            Image(systemName: icon)
                .font(.system(size: 13))
            Text(title)
                .font(.system(size: 13, weight: highlighted ? .bold : .regular))
            Spacer()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(highlighted ? AppTheme.accent.opacity(0.32) : Color.white.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(highlighted ? AppTheme.accent : Color.clear, lineWidth: 2)
                )
        )
    }

    private func saveToPhotos() {
        guard purchaseManager.canSaveLockScreen else {
            showPaywall = true
            return
        }
        isSaving = true
        Task {
            do {
                try await PhotoLibrarySaver.saveLivePhoto(
                    imageURL: output.imageURL,
                    movURL: output.movURL
                )
                await MainActor.run {
                    purchaseManager.recordSuccessfulLockScreenSave()
                    self.isSaving = false
                    withAnimation(.easeInOut(duration: 0.25)) {
                        self.didSave = true
                    }
                }
            } catch {
                await MainActor.run {
                    self.isSaving = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
}
