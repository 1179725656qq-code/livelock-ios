import PhotosUI
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var purchaseManager: PurchaseManager

    @State private var activeWorkflow: WorkflowMode?
    @State private var showPicker = false
    @State private var isLoadingMedia = false
    @State private var loadedMedia: LoadedMediaItem?
    @State private var presentingWorkflow: WorkflowMode?

    @State private var showTroubleshooting = false
    @State private var showPaywall = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            VStack(alignment: .leading, spacing: 0) {
                topBar

                Spacer(minLength: 24)

                headerSection

                Spacer(minLength: 28)

                VStack(spacing: 16) {
                    modeCard(
                        icon: "iphone.radiowaves.left.and.right",
                        title: "做锁屏壁纸",
                        description: "设成 iPhone 锁屏，每次亮屏动作自动播一下",
                        chips: ["设成锁屏", "亮屏自动动", "无声音"],
                        highlighted: true
                    ) {
                        startWorkflow(.lockScreen)
                    }

                    modeCard(
                        icon: "paperplane",
                        title: "做分享版",
                        description: "存成原速实况照片，长按就能动，适合发给朋友",
                        chips: ["发给朋友", "有声音", "可选比例"],
                        highlighted: false
                    ) {
                        startWorkflow(.share)
                    }
                }

                Spacer(minLength: 24)

                footerStatus
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 22)

            if isLoadingMedia {
                Color.black.opacity(0.22).ignoresSafeArea()
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(AppTheme.accent)
                        .scaleEffect(1.15)
                    Text("正在读取视频...")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AppTheme.inkPrimary)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .sheet(isPresented: $showPicker) {
            SystemMediaPicker { result in
                handlePickerResult(result)
            } onCancel: {
                activeWorkflow = nil
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showTroubleshooting) {
            TroubleshootingSheet()
        }
        .sheet(isPresented: $showPaywall) {
            PaywallSheet()
        }
        .fullScreenCover(item: $presentingWorkflow) { mode in
            if let media = loadedMedia {
                switch mode {
                case .lockScreen:
                    LockScreenEditorView(initialMedia: media)
                case .share:
                    ShareEditorView(initialMedia: media)
                }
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
            Spacer()
            Button {
                showTroubleshooting = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 13, weight: .semibold))
                    Text("锁屏不动？")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(AppTheme.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.85))
                        .overlay(Capsule().stroke(AppTheme.cardBorder, lineWidth: 1))
                )
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            ConcentricMotionBadge(size: 54)

            Text("你的锁屏，\n动了吗？")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(AppTheme.inkPrimary)
                .lineSpacing(4)

            Text("选一段视频或实况照片，框出最想留住的动作，做成亮屏就会动的锁屏壁纸。")
                .font(.system(size: 15.5))
                .foregroundStyle(AppTheme.inkSecondary)
                .lineSpacing(4)
        }
    }

    private func modeCard(
        icon: String,
        title: String,
        description: String,
        chips: [String],
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(highlighted ? AppTheme.accent : AppTheme.chipBackground)
                        .frame(width: 48, height: 48)
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(highlighted ? Color.white : AppTheme.inkSecondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(AppTheme.inkPrimary)

                    Text(description)
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.inkSecondary)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        ForEach(chips, id: \.self) { chip in
                            Text(chip)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(highlighted ? AppTheme.accent : AppTheme.inkSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(highlighted ? AppTheme.chipBackground : Color.black.opacity(0.05))
                                )
                        }
                    }
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(highlighted ? AppTheme.accent : AppTheme.inkSecondary.opacity(0.6))
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(AppTheme.cardBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(highlighted ? AppTheme.accent.opacity(0.55) : AppTheme.cardBorder, lineWidth: highlighted ? 1.5 : 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 12, y: 4)
            )
        }
        .buttonStyle(.plain)
    }

    private var footerStatus: some View {
        VStack(spacing: 10) {
            Button {
                showPaywall = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: purchaseManager.isUnlockedForever ? "sparkles" : (purchaseManager.remainingFreeSaves > 0 ? "gift" : "lock.fill"))
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.accent)
                    if purchaseManager.isUnlockedForever {
                        Text("已解锁无限制作锁屏壁纸 · 分享版一直免费")
                    } else if purchaseManager.remainingFreeSaves > 0 {
                        Text("锁屏壁纸还能免费存 \(purchaseManager.remainingFreeSaves) 张 · 分享版一直免费")
                    } else {
                        Text("免费次数已用完 · 解锁无限制作")
                            .underline()
                    }
                }
                .font(.system(size: 12.5))
                .foregroundStyle(AppTheme.inkSecondary)
            }

            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 11))
                Text("全程在手机上处理，视频不会上传")
                    .font(.system(size: 12.5))
            }
            .foregroundStyle(AppTheme.inkSecondary.opacity(0.85))
        }
        .frame(maxWidth: .infinity)
    }

    private func startWorkflow(_ mode: WorkflowMode) {
        activeWorkflow = mode
        showPicker = true
    }

    private func handlePickerResult(_ result: Result<PHPickerResult, Error>) {
        guard let targetWorkflow = activeWorkflow else { return }
        switch result {
        case .failure(let err):
            errorMessage = err.localizedDescription
            activeWorkflow = nil
        case .success(let pickerResult):
            isLoadingMedia = true
            Task {
                do {
                    MediaLoader.cleanupTemporaryFiles()
                    let media = try await MediaLoader.loadFromPickerResult(pickerResult)
                    await MainActor.run {
                        self.isLoadingMedia = false
                        self.loadedMedia = media
                        self.presentingWorkflow = targetWorkflow
                        self.activeWorkflow = nil
                    }
                } catch {
                    await MainActor.run {
                        self.isLoadingMedia = false
                        self.activeWorkflow = nil
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}
