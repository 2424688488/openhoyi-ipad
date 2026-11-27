# OpenHOYI 12.9-inch iPad Pro 原生图形版技术对标与验证档案

> 本文档供开发与 Codex 复核使用，记录上游源码基线、固件协议兼容依据、旧版 IPA 差异证据、端到端控制调用链、门禁回归验证与真机待验收边界。

## 1. 上游协议与固件兼容基线

- **上游仓库与提交基线**：`boolean93/openhoyi` 分支 `develop` @ `7aa03acd686e4a9e0870b6b5db82d3b40a4d9e7c`（含 PR `#190` 历史液重基线修正及最新 `:protocol-core` / `:device-session` 实现）。
- **为何不复用 Codex 旧版 `08`/`09` JS 驱动**：
  - 旧版 `08`/`09` 基于 DCloud HBuilder WebView 重打包，蓝牙层在 `work/port/` 中将固件硬锁为 `1.1.3`。用户已明确反馈官方咖啡机固件升级后旧版无法正常控制。
  - 本原生 iPad 版**仅参考旧版 `10-横屏首页`、`拨杆设置`、`08-豆子库存` 与 `docs/ui/native-redesign.md` 的图形视觉布局与操作习惯**，所有蓝牙连接、时间挑战认证 (`0x01`)、帧校验 (`HoyiCodec.decodeLive`)、固件档案判定 (`CoffeeFirmwareProfiles`)、设置回读、萃取控制器 (`ExtractionController`) 与安全门禁 100% 链接上游 Kotlin Multiplatform `:protocol-core` 与 `:device-session`。
- **固件支持范围与真实边界**：
  - `1.1.3`：上游实机硬件验证通过（`CoffeeFirmwareSupport.VERIFIED_HARDWARE`）。
  - `1.1.4` / `1.1.5` / `1.1.6`：上游依据静态协议证据开放完整控制（`CoffeeFirmwareSupport.STATIC_EVIDENCE_ENABLED`）。
  - 其他未知更高版本固件：`DeviceSession` 自动转入 `DeviceState.UNSUPPORTED`，界面明确提示暂不支持控制，仅保留状态查看与紧急停水，绝不盲发未验证控制帧。
  - **重要声明**：用户尚未提供其咖啡机当前具体固件版本号，因此在用户在场连机核验前，**不宣称已验证兼容用户的特定机器固件**。

## 2. 新旧 IPA 体积差异与 iPadOS 27.3 Beta 2 闪退根因复盘

### 2.1 体积差异实测证据
- Codex 旧版 `08` IPA 约 `110.09 MiB`（解压 `254.62 MiB`），其中包含 DCloud 通用基座主二进制 `HBuilder` (`79.26 MiB`)、`Pandora` Web 资源 (`61.62 MiB`) 以及原壳残留的广告/直播/地图/语音 SDK（`KSAdSDK` `35.97 MiB`、`UPLiveSDKDll` `19.60 MiB`、`GDTMobSDK` `11.00 MiB`、`MAMapKit`、`iflyMSC` 等）。
- 本原生 iPad 版采用纯原生 `SwiftUI + Swift Charts + CoreBluetooth + OpenHoyiCore.xcframework` 静态链接，不含第三方广告/直播/WebView 容器，打包入了完整的 `hoyi_machine.png` 3D 机器图、100 条工厂曲线 TSV、校验帧库与 14 条萃取完成提示音。

### 2.2 签名后点击即闪退与首版无法启动萃取的根因及修复
1. **闪退修复（已在用户 iPadOS 27.3 Beta 2 + 全能签 Esign 真机确认不再闪退）**：
   - 原因 A：裸 `CODE_SIGNING_ALLOWED=NO` 产物缺少 `LC_CODE_SIGNATURE` load command，第三方重签工具注入签名块时破坏 arm64 Mach-O 页对齐。修复：打包前执行 `codesign --force --deep --sign - --timestamp=none` 生成标准页对齐签名槽。
   - 原因 B：`GattQueue.kt` 在 Kotlin/Native 下对 `NSThread.currentThread` 使用引用同一性 `===` 可能因桥接包装对象不同触发 `check(owner === currentPlatformThread())`。修复：改为 `pthread_self().rawValue.toLong()` 值相等 `==`。
   - 原因 C：启动首帧立即初始化 `CBCentralManager` 在部分重签配置下易触发权限中止。修复：改为用户打开蓝牙面板或发起扫描/重连时按需激活。
2. **前序候选无法开始萃取的根因与修复**：
   - `AppModels.swift` 旧转换逻辑误把工厂曲线 `firstSegmentFlowMode` 设为 `variableFlowLogic && pressureLogic`（上游 `FactoryCurveAdapter` 恒为 `false`），且漏掉了连接电子秤时的水量上限换算 `max(flowMl, (weightTenthsGram * 2 + 4) / 5)`，导致生成的 `0x02` 启动帧不在 `legacyVerifiedStartFrames` 白名单内而被 `DeviceSession.permittedStart` 拦截。
   - 现已与上游 `FactoryCurveAdapter` / `CustomCurveAdapter` 逐字节对齐，并在 `IosBridgeSmokeTest` 中通过 `factory-v3-001` 真帧（`02175C0046005A3C000001F41900C8000000004D`）与停止帧（`0200070000`）回归断言。

## 3. Codex 只读复核问题修复记录

1. **禁止静默丢弃目标液重**：
   - `OpenHoyiIosBridge.startManagedExtraction` 已移除当 `targetHundredthsGram > 0 && !scaleSupportsTargetWeight` 时静默降级为 `0` 的逻辑；现在若用户选择了目标液重而支持联动的电子秤未就绪，桥接层与 `AppStore.startBlockReason` 均明确拦截并提示用户先连接电子秤，或在界面分段开关中显式切换为「仅按水量结束」。
   - 已在 `IosBridgeSmokeTest` 补充 `Regression 1` 自动断言。
2. **禁止因电子秤断连清除未确认去皮持久记录**：
   - 已移除 `clearResolvedTareUnknownIfIdle`；当去皮中途断连进入 `StandaloneTare.State.UNKNOWN` 时，持久状态保留并阻止后续启动，直至重新连接电子秤完成一次确认归零的去皮。
   - 已在 `IosBridgeSmokeTest` 补充 `Regression 2` 自动断言（含完整 20 字节 Bookoo 通知帧握手）。

## 4. 全量功能落地与验证分级矩阵

| 功能模块 | 界面入口 | 核心调用链与回读 | 验证状态 |
| :--- | :--- | :--- | :--- |
| 图形驾驶舱首页 | 左侧栏「首页」 | 3D 机器图 + 双圆盘锅炉仪表（无多余确认文字行）+ 拨杆设置浮层 + 快捷槽位 1–5 四段柱状缩略图 + 上次萃取再次使用 | KMP 测试 + iPad Pro 模拟器横屏截图已验；真机待验 |
| 开始/实时曲线/停止萃取 | 首页槽位弹窗 & 左侧栏「萃取」 | `startManagedExtraction` -> `ExtractionController`（预去皮归零/超时回退/液重提前量停水/断秤保护） -> 0.5s 多轴曲线 -> 底部常驻红色「立即停止」(`stopManagedExtraction`) + 被动拨杆检测 (`PassiveShotDetector`) + 工作室预热 (`BrewPreparation`) | KMP + iOS Simulator arm64 端到端测试已过；真机与实机固件待验 |
| 100 条工厂曲线 & Schema-3 自建曲线 | 左侧栏「曲线」 | `factory_curves_v3.tsv` + 1–4 段变压/变流编辑器 + 首段流速开关 + 剪贴板 `openhoyi.local-curve` 导入导出 + 写入机身拨杆槽位 (`writeStoredLeverRecipe`) | 模拟器验证通过 |
| 豆子批次库存与两步扣豆 | 左侧栏「豆子」 | 整数毫克事件溯源 + SHA-256 校验 + 批次详情/同豆新批次/本次用豆草稿与确认扣减/秤读粉重/库存调整/流水导出 | 模拟器验证通过 |
| 萃取历史、双杯对比与 ZIP 导出 | 左侧栏「历史」 | PR `#190` 净液重基线计算 + 多指标显隐 + A/B 双杯叠加对比 + 评分笔记 + 纯原生 `SimpleZipWriter` `.zip` 导出 + 旧版只读导入 | 模拟器验证通过 |
| 蓝牙电子秤工作中心 | 左侧栏「电子秤」 | BOOKOO / Felicita / Acaia / DiFluid / Timemore 扫描连接、电量、实时克重与流速、60s 趋势图、独立去皮 (`StandaloneTare`) | KMP 协议与桥接测试已过；蓝牙真秤待验 |
| 机器全量设置与 7 天睡眠计划 | 左侧栏「设置」前 3 栏 | 冲泡/蒸汽温度与加热、温度补偿、照明、工作室/家用、上下水/水箱、待机、7 天睡眠双分片读写、立即休眠、输入当前杯数核对清零、未确认写入人工核对解锁 | KMP 协议测试已过；实机待验 |
| 完整备份恢复、外观字号中英与提示音 | 左侧栏「设置」第 4–5 栏 | `OPENHOYI_IPAD_BACKUP` SHA-256 备份恢复（含恢复前自动快照与冲突拦截）+ 4 套色板 + 深浅色 + 本地图片背景遮罩 + 小/标准/大字号 + 中英切换 + 14 条完成音效试听与自动播放 | 模拟器验证通过 |
| HOYI.AI 助手 | 左侧栏「HOYI.AI」 | 授权门禁 + DeepSeek API 配置 + 文本/JSON 附件提问 + 结束后自动复盘 + AI 配方提案手动确认入库 | 模拟器界面验证通过；联网 API 需用户自填 Key |


## 5. 复核补漏（备份校验 / 密钥 / 触控）

- **备份恢复事务化**：`importLegacyOrBackupData` 先在内存中完整校验 `OPENHOYI_IPAD_BACKUP`（格式/版本/SHA-256 规范化重算/自定义曲线范围与 ID 冲突/5 槽位引用/历史重复 ID 与非法采样/豆子账本回放与哈希），全部通过后才写豆库并一次性替换状态；任何失败只提示、不改原数据与未确认写入记录。恢复前自动留存快照，可撤回。同时兼容导入 Codex `HOYI_BACKUP` v1（结构校验后作为只读旧版历史/曲线，并迁移深浅色、语言、提示音偏好，不覆盖本机配方与豆库）。
- **验证**：`BackupRestoreTests` 覆盖有效往返、内容被改、缺校验码、错误格式/版本、槽位引用无效、曲线越界/ID 冲突、历史重复、豆子账本不一致、超 20 MB，以及 store 级“导入失败后配方/历史/外观/豆库/未确认写入记录均保持不变”。
- **密钥**：DeepSeek API Key 与咖啡机 6 位密码存 iOS Keychain（ThisDeviceOnly），JSON 状态文件与备份不含明文；旧版明文自动迁移。
- **触控**：可点击控件最小高度统一 ≥48pt，并修正 `frame(width:minHeight:)` 的非法重载。

## 6. HOYI.AI 原生对标（依据 `docs/plans/ai-*.md` 与 `mobile/.../Ai*.kt`，upstream `7aa03acd`）

上游 Android 使用 Koog 代理框架；iPad 版用原生 Swift 复现同一契约（同一供应商、系统提示、工具集与预算），不是简单聊天。

| 上游能力 | iPad 实现（文件） | 自动验证 |
| :--- | :--- | :--- |
| 模型 `deepseek-flash`（支持图片）/`deepseek-v4-pro`（仅文字）；推理强度 low/high/max；thinking 开启、safety_check high、输出 8192 token | `AiPolicy.swift`、`AiEngine.swift` | `AiEngineTests.testToolLoop…`、`testImagesAreRejectedForTextOnlyModel…` |
| 流式回复 + 精确协议保留（reasoning_content、tool_calls、tool 结果跨轮保留，配对校验） | `AiEngine.stream`、`AiProtocolHistory.validate` | `testToolLoopStreams…`、`testProtocolHistoryValidation` |
| 8 个只读工具：web_search、current_status、curves、extraction_history、extraction_samples、custom_curve_document、propose_custom_curve、present_curve_cards；每次回复 ≤12 次工具、≤4 次检索、≤50 次模型请求、120 秒 | `AiEngine.runTool`、`AiProposals.swift` | `testSearchBudgetStopsAtFour…`、`testCurveCardsMustComeFromCandidates…` |
| 联网检索 `POST /v1/tools/search`（count=3，不抓取网页，仅 http/https 域名，拒绝 IP/内网/带端口/带账号） | `AiWebSearch` | `testWebSearchUrlSafety…` |
| 配方提案永不自动保存：校验后只“在编辑器中打开”，由用户手动保存；`create/replace/copy_from_factory` 严格键集；`transcribe_screenshot` 只转录屏显数值，由 App 映射 schema3，图片 ID 必须由 App 提供；需要取整的数值拒绝；`CustomCurveStartPolicy` 双模式必须通过 | `AiScreenshotProposal`、`AiCurveProposals`、`CurveLibraryView` 预填编辑器 | `testScreenshotTranscription…`、`testOrdinaryProposalSchemaIsStrict` |
| 上下文压缩：约 200K token 时单次无工具摘要，保留最近完整一轮；摘要先落盘成功才发送问题；失败不重试、不发送、保留草稿 | `AiEngine.compactIfNeeded` | `testCompactionSummarizesOldTurnsOnce…`、`testCompactionFailure…`、`testCheckpointFailure…` |
| 截断回复永久标记“未完成”，不执行被截断的工具、不自动续发 | `AiContextPolicy.incomplete` | `testTruncatedAnswerIsMarkedIncomplete…` |
| 附件：图片（重绘去元数据、长边≤3200、JPEG≤1 MiB）、TXT/MD/CSV/JSON（UTF-8、≤128 KiB、拒绝方向控制符）、PDF/DOCX/PPTX（容器校验，≤10 MiB，旧 DOC/PPT 拒绝）；最多 3 个、合计 ≤20 MiB | `AiAttachments.swift` | `AiAttachmentTests` |
| 文档两阶段 OCR：先单独确认并调用 `POST /v1/tools/ocr`（purpose=text_recognition，仅文字，不重试），结果校验保存后再次确认才发聊天 | `AiDocumentOcr`、`AiAssistantView`（两个确认框） | `testOcrResultParsing`、`testOcrMultipartBody…` |
| 会话保存：AES-GCM 加密（密钥在 Keychain，ThisDeviceOnly）、不进备份、损坏时保留隔离副本并开始新会话；附件保险库同样加密；待发草稿保存 | `AiAttachmentVault`、`AppStore.writeAiSession/readAiSession` | `testVaultRoundTripAndTamperDetection` |
| 费用/隐私：同意版本 2（旧布尔同意不接受）；用量统计（按模型/缓存/检索，未取得用量回报的请求标为未知） | `AiConsentPolicy`、`AiUsageLedger`、用量面板 | `testModelAndConsentPolicy`、`testUsageLedgerCountsOnlyReportedUsage` |

### 追加对标（连接重试 / 诊断 / 凭据代际 / 预览 / 复制）
- 连接阶段有限重试（`ai-connection-retry.md`）：仅 DNS/无法连接/未联网这类请求尚未送达的错误可重试，最多 5 次、等待 1/2/4/8/16 秒，同一次回复内的摘要/聊天/检索共享额度，界面显示“第 n/5 次重试”并可随时停止；HTTP 错误、鉴权、限流、读取阶段一律不重试；用量只按一次逻辑请求计。验证：`testConnectPhaseRetry…`、`testRetryBudgetStopsAtFive…`、`testHttpAndAuthErrorsAreNeverRetried`。
- 脱敏诊断事件（`ai-reply-export-diagnostics.md`）：`ai.reply.started/succeeded/failed/cancelled`（随机 attempt id、上次未成功 id、模型/推理强度/附件数、耗时、问题枚举），进入“设置 → 设备信息与日志”现有可导出日志；不含密钥、正文、URL、文件名。
- 凭据代际隔离：保存另一个 API 密钥会开始新会话，旧会话密文原样保留（不删除）但界面不再可达。
- 图片缩略预览（`ai-image-previews.md`）：输入区 72pt 横排缩略图 + 独立 48pt 移除按钮；气泡内最大 240×180、保比例、多图横滑；从内存/加密保险库解码并下采样缓存。
- 回复正文长按菜单提供“复制”，也支持系统文字选择。

### 与上游仍存在的差异（不隐瞒）
- 上游由 Koog 管理的“代理迭代预算”按图节点计数；iPad 版按模型请求数（≤50）与工具调用数（≤12）计，上限一致、计数口径不同。
- DOCX/PPTX 的容器校验基于 ZIP 中央目录声明的大小，不对内容做解压校验。
- 旧版 `HOYI_BACKUP` 的 FNV 校验和需要复现 JS `JSON.stringify` 字节序，未复现；对其做完整结构校验后仅作只读导入（豆子记录只校验、不写入库存）。
- 诊断事件进入应用日志而非上游 TraceStore ZIP，没有 8 MiB/7 日独立保留策略（日志条数上限 500）。
- 真实 DeepSeek 联网、OCR 计费、检索结果质量只能在用户填入自己的 API Key 后实测；本仓库测试全部使用本地模拟响应。
- 窄窗（Slide Over / Split View）的真实多窗口形态无法在 CI 模拟器中重现；CI 用 520pt 宽度容器截图校核布局折叠（侧栏收为图标栏）。
