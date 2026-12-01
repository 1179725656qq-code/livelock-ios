import SwiftUI

enum LegalDocumentKind: String, Identifiable {
    case privacy
    case help

    var id: String { rawValue }
}

struct LegalSupportSheet: View {
    @Environment(\.dismiss) private var dismiss

    let kind: LegalDocumentKind
    @State private var showEnglish = false
    @State private var showMailCopiedToast = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerBanner

                    if kind == .privacy {
                        if showEnglish {
                            privacyEnglishView
                        } else {
                            privacyChineseView
                        }
                    } else {
                        if showEnglish {
                            helpEnglishView
                        } else {
                            helpChineseView
                        }
                    }
                }
                .padding(20)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(showEnglish ? "中文" : "English") {
                        showEnglish.toggle()
                    }
                    .foregroundStyle(AppTheme.accent)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .alert("已复制联系邮箱", isPresented: $showMailCopiedToast) {
            Button("好", role: .cancel) {}
        } message: {
            Text("当前设备未配置邮件客户端，已复制邮箱 \(AppConfig.supportEmail) 到剪贴板。")
        }
    }

    private var headerBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("动")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AppTheme.accent))

                Text(headerTitle)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(AppTheme.inkPrimary)
            }

            if kind == .privacy {
                Text(showEnglish
                     ? "For the iOS app \"\(AppConfig.appEnglishName)\" (\(AppConfig.appDisplayName)) · Effective: \(AppConfig.policyEffectiveDateEN)"
                     : "适用于 iOS App「\(AppConfig.appDisplayName)」· 生效日期：\(AppConfig.policyEffectiveDate)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                Text(showEnglish
                     ? "Turn a video or Live Photo into an iPhone lock screen wallpaper that moves when you wake your phone."
                     : "把一段视频或实况照片，变成亮屏就会动的 iPhone 锁屏壁纸。全部在手机上处理，视频不会上传。")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var headerTitle: String {
        switch (kind, showEnglish) {
        case (.privacy, false): return "隐私政策"
        case (.privacy, true): return "Privacy Policy"
        case (.help, false): return "\(AppConfig.appDisplayName) · 让锁屏真的动起来"
        case (.help, true): return "\(AppConfig.appEnglishName) · Live Lock Screen"
        }
    }

    // MARK: - Privacy Policy (中文)

    private var privacyChineseView: some View {
        VStack(alignment: .leading, spacing: 18) {
            highlightBox("一句话：\(AppConfig.appDisplayName)不收集、不上传、不分享你的任何个人信息。你选择的视频和照片只在你的 iPhone 上处理，处理结果直接存回你的相册。")

            section("1. 我们处理哪些内容") {
                bullet("你主动选择的视频或实况照片：通过系统照片选择器选取，仅在本机用于生成锁屏 Live 图或分享版 Live 图，App 无法看到你没有选择的其他照片。")
                bullet("保存到相册：生成后，App 仅申请「添加照片」权限，把结果写入你的相册，不读取相册内容。")
                bullet("临时文件：处理过程中会在 App 的临时目录产生中间文件，App 启动或更换视频时会自动删除。")
            }

            section("2. 我们不做的事") {
                bullet("不上传任何视频、照片或其他内容到服务器（App 没有服务器）。")
                bullet("不要求注册或登录，不收集姓名、手机号、邮箱、位置、设备标识等信息。")
                bullet("不使用任何第三方统计、广告或追踪 SDK，不进行跨 App 追踪。")
            }

            section("3. 购买") {
                Text("「永久解锁」通过 Apple 的 App 内购买完成，付款与交易由 Apple 处理。App 只从 Apple 获取「是否已购买」的结果，用于解锁功能，无法获取你的付款信息。前 3 张免费次数只记录在你的设备本地。")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("4. 儿童") {
                Text("App 不面向特定年龄段收集信息，也不收集任何儿童个人信息。")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("5. 政策更新") {
                Text("如本政策有变更，我们会更新本页面并修改生效日期。")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("6. 联系我们") {
                contactButtonRow(prefix: "如有任何问题，请发送邮件至 ")
            }
        }
    }

    // MARK: - Privacy Policy (English)

    private var privacyEnglishView: some View {
        VStack(alignment: .leading, spacing: 18) {
            highlightBox("In short: the app does not collect, upload or share any personal data. The videos and photos you choose are processed only on your iPhone, and the results are saved straight back to your photo library.")

            section("What we process") {
                bullet("Videos or Live Photos you pick through the system photo picker, used on-device only to create Live wallpapers or shareable Live Photos. The app cannot see photos you did not pick.")
                bullet("Saving: the app only asks for \"Add Photos\" permission to save results. It does not read your library.")
                bullet("Temporary files created during processing are deleted automatically when the app starts or a new video is chosen.")
            }

            section("What we don't do") {
                bullet("No uploads of any content — the app has no server.")
                bullet("No accounts or sign-in; no names, phone numbers, emails, location or device identifiers are collected.")
                bullet("No third-party analytics, advertising or tracking SDKs; no cross-app tracking.")
            }

            section("Purchases") {
                Text("The \"Unlock Forever\" purchase is handled entirely by Apple. The app only receives whether the purchase is active and never sees your payment details. The 3 free saves are counted locally on your device.")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("Children") {
                Text("The app does not collect personal information from anyone, including children.")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("Changes") {
                Text("If this policy changes, we will update this page and its effective date.")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("Contact") {
                contactButtonRow(prefix: "Email: ")
            }
        }
    }

    // MARK: - Help Guide (中文)

    private var helpChineseView: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("锁屏不动？") {
                bullet("1. 在「照片」里打开刚存好的那张，点左下角的分享按钮，选「用作墙纸」。")
                bullet("2. 确认左下角的「实况」按钮是打开的，再点「添加」。")
                bullet("3. 动态效果只在锁屏上播放，主屏幕不会动；按电源键或抬起手机唤醒时就会动。")
                bullet("4. 低电量模式下系统可能不播放动态效果，请先关闭。")
                bullet("5. 需要 iOS 17 或更高版本。")
            }

            section("购买与恢复") {
                Text("前 3 张锁屏免费；「永久解锁」一次购买永久使用，没有订阅。换手机或重装后，在解锁页点「恢复购买」即可。分享版 Live 图一直免费，无水印。")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("联系我们") {
                contactButtonRow(prefix: "问题或建议请发邮件至 ")
            }
        }
    }

    // MARK: - Help Guide (English)

    private var helpEnglishView: some View {
        VStack(alignment: .leading, spacing: 18) {
            section("Wallpaper not moving?") {
                bullet("1. Open the saved photo in Photos, tap Share → \"Use as Wallpaper\".")
                bullet("2. Make sure the Live button (bottom left) is on, then tap \"Add\".")
                bullet("3. Motion plays on the Lock Screen only, when you wake the phone.")
                bullet("4. Turn off Low Power Mode. Requires iOS 17 or later.")
            }

            section("Purchases") {
                Text("3 free lock screen saves; \"Unlock Forever\" is a one-time purchase, no subscription. Use \"Restore Purchases\" on a new device. Shareable Live Photos are always free, no watermark.")
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
            }

            section("Contact") {
                contactButtonRow(prefix: "Email: ")
            }
        }
    }

    // MARK: - Building Blocks

    private func highlightBox(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14.5, weight: .medium))
            .lineSpacing(4)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(AppTheme.chipBackground)
            )
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.inkPrimary)
            content()
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppTheme.accent)
            Text(text)
                .font(.system(size: 14.5))
                .foregroundStyle(AppTheme.inkPrimary)
                .lineSpacing(4)
        }
    }

    private func contactButtonRow(prefix: String) -> some View {
        HStack(spacing: 4) {
            Text(prefix)
                .font(.system(size: 14.5))
            Button(AppConfig.supportEmail) {
                PhotoLibrarySaver.openSupportMail {
                    showMailCopiedToast = true
                }
            }
            .font(.system(size: 14.5, weight: .medium))
            .foregroundStyle(AppTheme.accent)
        }
    }
}
