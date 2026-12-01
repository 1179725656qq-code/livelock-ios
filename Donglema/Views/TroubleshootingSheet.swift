import SwiftUI

struct TroubleshootingSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var activeLegalTab: LegalDocumentKind?
    @State private var showMailCopiedToast = false

    var body: some View {
        ZStack {
            AppTheme.pageBackground

            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("锁屏不动？")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(AppTheme.inkPrimary)
                        Text("按下面一项项检查，大多数情况都能解决")
                            .font(.system(size: 13.5))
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
                .padding(.top, 16)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(spacing: 14) {
                        setupStepsCard
                        checklistCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                }

                VStack(spacing: 12) {
                    Button {
                        PhotoLibrarySaver.openPhotosApp()
                    } label: {
                        Text("打开照片")
                    }
                    .buttonStyle(PrimaryCapsuleButtonStyle())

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
                    .foregroundStyle(AppTheme.inkSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .background(AppTheme.backgroundBottom.opacity(0.95))
            }
        }
        .sheet(item: $activeLegalTab) { kind in
            LegalSupportSheet(kind: kind)
        }
        .alert("已复制联系邮箱", isPresented: $showMailCopiedToast) {
            Button("好", role: .cancel) {}
        } message: {
            Text("当前设备未配置邮件客户端，已复制邮箱 \(AppConfig.supportEmail) 到剪贴板。")
        }
    }

    private var setupStepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("怎么设成锁屏")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppTheme.inkPrimary)

            stepRow(1, "打开「照片」，找到刚才存的那张")
            stepRow(2, "点左下角的分享按钮，选「用作墙纸」")
            stepRow(3, "确认左下角的「实况」按钮是打开的，再点「添加」")
            stepRow(4, "选「设为墙纸组合」或只设为锁屏都可以")
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface)
    }

    private var checklistCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("还是不动？逐项检查")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppTheme.inkPrimary)

            checkItem(
                icon: "livephoto",
                title: "「实况」打开了吗",
                detail: "设墙纸时，左下角的「实况」按钮得是打开的，关掉就只是一张静态图。"
            )
            checkItem(
                icon: "iphone",
                title: "是设在锁屏上吗",
                detail: "动态效果只在锁屏上播放，主屏幕不会动。"
            )
            checkItem(
                icon: "bolt",
                title: "唤醒的方式对吗",
                detail: "锁屏后，按一下电源键或抬起手机唤醒，亮屏那一下就会动。"
            )
            checkItem(
                icon: "battery.25",
                title: "关掉低电量模式",
                detail: "低电量模式下，系统可能不播放锁屏动态效果。"
            )
            checkItem(
                icon: "film",
                title: "动作选得合适吗",
                detail: "选 3 秒以内、动作明显的片段效果最好；动作太小或片段太长，都会看起来不明显。"
            )
            checkItem(
                icon: "sparkles",
                title: "背景一直在闪的视频，做出来不会动",
                detail: "演唱会、灯光秀、大屏幕这类视频，背景的灯光和画面一直在剧烈变化，iPhone 系统可能会判定「动态效果不适用」只显示静态图。App 会自动调整结尾几帧来避开这个问题；如果还是不动，请换一段背景和灯光基本不变的片段再试。"
            )
            checkItem(
                icon: "exclamationmark.triangle",
                title: "大动作有点「撕裂」？",
                detail: "锁屏动画由 iOS 自动补帧和变速。动作幅度很大、或画面明暗变化强烈（比如黑白快速切换）时，过渡可能出现轻微撕裂或拖影。这是系统补帧造成的，可以把粉框缩短一点，或换一段动作更平稳的片段。"
            )
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface)
    }

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(AppTheme.cardBorder, lineWidth: 1)
            )
    }

    private func stepRow(_ num: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            StepNumberBadge(number: num)
            Text(text)
                .font(.system(size: 13.5))
                .foregroundStyle(AppTheme.inkPrimary)
        }
    }

    private func checkItem(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 22, height: 22)
                .background(Circle().fill(AppTheme.chipBackground))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.inkPrimary)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(AppTheme.inkSecondary)
                    .lineSpacing(3)
            }
        }
    }
}
