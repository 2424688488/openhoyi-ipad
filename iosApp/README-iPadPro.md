# OpenHOYI for 12.9-inch iPad Pro (KMP + CoreBluetooth + SwiftUI)

本目录包含基于 OpenHOYI 原仓库 **Kotlin Multiplatform (`protocol-core` + `device-session` + `shared-ios`)** 复用协议核心与安全状态机、面向 **12.9 英寸 iPad Pro** 深度适配的原生 SwiftUI + CoreBluetooth 客户端，以及云端 macOS 自动打包无签名 `.ipa`（供 **全能签 / Esign** 自签安装）的 GitHub Actions 工作流。

## 架构概览

- **协议与安全状态机（KMP 复用）**：`protocol-core` + `device-session` + `shared-ios` 编译为静态 `OpenHoyiCore.xcframework`（`arm64`），100% 复用原项目 HOYI 协议编解码、安全门禁、设备会话队列及所有已支持电子秤协议（Bookoo / Bookoo Ultra / Felicita / Acaia / DiFluid / Timemore）。
- **蓝牙层（iOS CoreBluetooth）**：`iosApp/OpenHOYI/Core/CoreBluetoothManager.swift` 实现 KMP `IosGattTransport`，将 16 位 SIG UUID 规范化为 128 位 UUID 并严格在主线程驱动 `DeviceSession`。
- **12.9 英寸 iPad Pro 全量功能**：
  - `NavigationSplitView` 多栏工作台，支持横竖屏、分屏（Split View）与台前调度（Stage Manager）。
  - 实时多曲线监视器（Swift Charts：压力 / 流速 / 液重 / 水温）+ 首页 5 快捷槽位 + 演示模式。
  - 内置全部 **100 条工厂曲线**（`factory_curves_v3.tsv`）与自建 2–4 段变压/变流配方编辑器及 JSON 分享。
  - 完整机器控制（冲煮/蒸汽温度与加热、温度补偿、照明、家用/工作室模式、水箱/上下水、拨杆模式、待机延迟与保温、7 天睡眠计划、立即休眠、累计杯数清零）。
  - 本机萃取历史与笔记、JSON 导出，以及旧版 UniApp 历史（`version: 1`）与旧版曲线（`openhoyi-legacy-curves-v1`）只读导入。
  - **HOYI.AI（DeepSeek）**：隐私授权门禁、按需附带机器/曲线/历史上下文、萃取后自动 AI 评价、AI 配方提案原生确认保存。
  - **外观与自定义背景**：浅色/深色/跟随系统、4 套主题色板（经典绿/海盐蓝/咖啡棕/石墨灰）、内置背景 + 相册导入本地图片 + 遮罩不透明度调节 + 诊断日志导出。

## 生成无签名 `.ipa` 并用全能签自签

由于 Windows 无法直接运行 Xcode 编译 ARM64 iOS 二进制，请通过已配置好的 GitHub Actions 自动打包：

1. 在 GitHub 上新建一个仓库（或 Fork `boolean93/openhoyi`），将本地目录 `C:\Users\jiang'he\.gemini\antigravity\scratch\openhoyi` 推送上去：
   ```powershell
   cd "C:\Users\jiang'he\.gemini\antigravity\scratch\openhoyi"
   git checkout -b ipad-pro-kmp
   git add -A
   git commit -m "feat(ios): add KMP OpenHoyiCore and 12.9-inch iPad Pro SwiftUI app"
   git remote set-url origin https://github.com/<你的用户名>/<你的仓库名>.git
   git push -u origin ipad-pro-kmp
   ```
2. 打开 GitHub 仓库的 **Actions** → 选择 **Build iPad Pro Unsigned IPA (OpenHOYI)** → 点击 **Run workflow**（或推送后自动触发）。
3. 构建完成后，在页面底部的 **Artifacts** 中下载 `OpenHOYI-iPadPro-12.9-unsigned-ipa`，解压得到 `OpenHOYI-iPadPro-12.9-unsigned.ipa`。
4. 将 `.ipa` 传到 iPad Pro，导入 **全能签（Esign）**，使用你的证书签名并安装。
