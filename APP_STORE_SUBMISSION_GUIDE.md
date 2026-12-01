# 《动了吗》App Store Connect 上架指南

本工程严格按苹果 App Store 审核规范构建，内置 **StoreKit 2 买断制内购**、**纯本地零数据隐私声明（`PrivacyInfo.xcprivacy`）**、**1024×1024 无透明通道图标**、**双语离线隐私/帮助页面**及可直接用于 GitHub Pages 托管的静态网页（`docs/`）。

---

## 一、上架前必改的 3 处个性化配置

> 在正式提审前，请先确认或替换为你的个人专属信息（避免触发苹果 4.1 仿冒/雷同审核条款）：

1. **Bundle Identifier（全局唯一包名）**
   - 默认值：`com.donglema.app`（位于 `Donglema.xcodeproj/project.pbxproj`、`project.yml` 和 `Donglema/App/AppConfig.swift`）。
   - 请改成你自己的反向域名格式，例如：`com.<你的名字或英文前缀>.livewallpaper`。
2. **StoreKit 2 内购商品 ID（Product ID）**
   - 默认值：`com.donglema.app.unlock_forever`（位于 `AppConfig.swift` 与 `Donglema/Resources/Configuration.storekit`）。
   - 登录 [App Store Connect](https://appstoreconnect.apple.com/) → **我的 App → 功能 → App 内购买项目**：
     - 新建一个 **非消耗型（Non-Consumable）** 商品；
     - 将你在后台创建的 `Product ID` 同步填回 `AppConfig.swift` 的 `unlockForeverProductID`；
     - 定价与本地化描述按你的需要设置（无需在代码里写死价格，App 会自动读取苹果商店当前货币与价格）。
3. **App 名称与图标微调（强烈建议）**
   - `Donglema/Resources/zh-Hans.lproj/InfoPlist.strings` 与 `Info.plist` 中默认显示名为 `动了吗`，上架前建议换一个有辨识度的自有名称与微调图标配色，降低 4.1 雷同风险。

---

## 二、免费托管“隐私政策网址”与“技术支持网址”

苹果提审时后台强制要求填写两个公开可访问的 HTTPS 网址。本工程 `docs/` 目录下已经为你准备好了纯静态双语页面（联系邮箱已全部替换为 `1179725656qq@gmail.com`，且移除了原版第三方备案信息）：

1. 将本工程上传至你的 GitHub 仓库（公开或支持 Pages 的仓库）。
2. 打开仓库的 **Settings → Pages → Build and deployment**：
   - Source 选择 `Deploy from a branch`；
   - Branch 选择 `main`，目录选择 **`/docs`**，保存。
3. 约 1 分钟后即可获得两个可填进 App Store Connect 后台的官方网址：
   - **隐私政策网址（Privacy Policy URL）**：`https://<你的用户名>.github.io/<仓库名>/privacy.html`
   - **技术支持网址（Support URL）**：`https://<你的用户名>.github.io/<仓库名>/support.html`

---

## 三、没有 Mac 电脑如何编译、签名与上传？

- **提前验证能否零报错编译**：
  - 把代码推送到 GitHub 后，`.github/workflows/ios-build.yml` 会自动在云端 `macos-15` 环境使用 Xcode 编译项目，并产出 `Donglema-unsigned.ipa`（可用于确认代码编译无任何报错，或配合爱思助手/Sideloadly 签名后装进你的 iPhone 实测）。
- **正式提交 App Store Connect（需要签名打包上传）**：
  - 你需要一个 **Apple Developer 开发者账号**（$99/年）。
  - **方式 A（借用/租用云 Mac 或朋友 Mac）**：用 Xcode 打开 `Donglema.xcodeproj` → `Signing & Capabilities` 选择你的 Team → `Product → Archive → Distribute App → App Store Connect`。
  - **方式 B（全自动云端打包上传）**：可在 `.github/workflows/ios-build.yml` 中配置你的 Apple Distribution 证书（`.p12`）、Provisioning Profile 和 App Store Connect API Key（Secrets），由 GitHub Actions 或 Codemagic 自动完成签名并直接上传至 TestFlight。

---

## 四、App Store 审核（App Review）填写清单

| 审核栏目 | 建议填写内容 |
| :--- | :--- |
| **加密合规（Export Compliance）** | `Info.plist` 已设置 `ITSAppUsesNonExemptEncryption = false`，提审时选“未使用加密”即可免审。 |
| **App 隐私（App Privacy）** | 选择 **“不从此 App 中收集数据”**（与 `PrivacyInfo.xcprivacy` 完全一致）。 |
| **相册权限说明** | 已配置中英文双语 `NSPhotoLibraryAddUsageDescription`，且仅申请 `.addOnly` 添加权限，不读取用户相册。 |
| **审核备注（Review Notes）** | 可填写：<br>`1. 本应用全程在设备本地处理视频与实况照片，不上传任何媒体数据。`<br>`2. 锁屏效果前 3 张可免费保存，第 4 次点击「存入相册」或点击「解锁无限」会弹出 StoreKit 2 买断制内购页（Non-Consumable），支持同一 Apple ID 恢复购买；分享版始终免费。`<br>`3. 审核测试时，选择相册任意 1~5 秒视频点击生成并存入相册即可。` |
