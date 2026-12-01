import SwiftUI

struct PaywallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var purchaseManager: PurchaseManager

    @State private var alertMessage: String?
    @State private var activeLegalTab: LegalDocumentKind?
    @State private var showMailCopiedToast = false

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(AppTheme.inkPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.white.opacity(0.9)))
                    }
                }
                .padding(.top, 14)

                Spacer(minLength: 18)

                Image(systemName: "sparkles")
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.bottom, 14)

                Text("解锁「\(AppConfig.appDisplayName)」")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(AppTheme.inkPrimary)

                Text(subtitleText)
                    .font(.system(size: 14.5))
                    .foregroundStyle(AppTheme.inkSecondary)
                    .padding(.top, 6)
                    .padding(.bottom, 24)

                VStack(alignment: .leading, spacing: 18) {
                    benefitRow(icon: "infinity", text: "无限制作会动的锁屏壁纸")
                    benefitRow(icon: "checkmark.circle", text: "一次购买，永久使用，没有订阅")
                    benefitRow(icon: "iphone", text: "同一个 Apple 账户的设备都能恢复")
                    benefitRow(icon: "paperplane", text: "做分享版一直免费")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(AppTheme.cardBorder, lineWidth: 1)
                        )
                )

                Spacer()

                if purchaseManager.isUnlockedForever {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(AppTheme.accent)
                        Text("你已永久解锁全部锁屏壁纸制作功能")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppTheme.inkPrimary)
                    }
                    .padding(.bottom, 16)
                } else {
                    Button {
                        startPurchase()
                    } label: {
                        HStack(spacing: 8) {
                            if purchaseManager.isPurchasing {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text("\(purchaseManager.formattedUnlockPrice) 永久解锁")
                        }
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle(isDisabled: purchaseManager.isPurchasing || purchaseManager.isRestoring))
                    .disabled(purchaseManager.isPurchasing || purchaseManager.isRestoring)
                    .padding(.bottom, 14)
                }

                Button {
                    startRestore()
                } label: {
                    HStack(spacing: 6) {
                        if purchaseManager.isRestoring {
                            ProgressView()
                                .scaleEffect(0.8)
                        }
                        Text("恢复购买")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(AppTheme.inkSecondary)
                    }
                }
                .disabled(purchaseManager.isPurchasing || purchaseManager.isRestoring)
                .padding(.bottom, 12)

                HStack(spacing: 10) {
                    Button("隐私政策") { activeLegalTab = .privacy }
                    Text("·")
                    Button("使用帮助") { activeLegalTab = .help }
                    Text("·")
                    Button("联系我们") {
                        PhotoLibrarySaver.openSupportMail {
                            showMailCopiedToast = true
                        }
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.inkSecondary.opacity(0.85))
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 24)
        }
        .sheet(item: $activeLegalTab) { kind in
            LegalSupportSheet(kind: kind)
        }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .alert("已复制联系邮箱", isPresented: $showMailCopiedToast) {
            Button("好", role: .cancel) {}
        } message: {
            Text("当前设备未配置邮件客户端，已复制邮箱 \(AppConfig.supportEmail) 到剪贴板。")
        }
    }

    private var subtitleText: String {
        if purchaseManager.isUnlockedForever {
            return "感谢支持，所有制作功能已开启"
        }
        if purchaseManager.remainingFreeSaves == 0 {
            return "\(AppConfig.freeLockScreenSaveLimit) 张免费锁屏已经用完啦"
        }
        return "还剩 \(purchaseManager.remainingFreeSaves) 张免费锁屏，一次解锁无限制作"
    }

    private func benefitRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppTheme.inkPrimary)
        }
    }

    private func startPurchase() {
        Task {
            do {
                try await purchaseManager.purchaseUnlockForever()
                await MainActor.run {
                    dismiss()
                }
            } catch PurchaseError.cancelled {
                // User cancelled StoreKit payment sheet quietly
            } catch {
                await MainActor.run {
                    alertMessage = "购买失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func startRestore() {
        Task {
            do {
                try await purchaseManager.restorePurchases()
                await MainActor.run {
                    alertMessage = "已成功恢复「永久解锁」购买。"
                }
            } catch {
                await MainActor.run {
                    alertMessage = "恢复失败：\(error.localizedDescription)"
                }
            }
        }
    }
}
