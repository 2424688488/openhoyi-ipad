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

## 5. ���˲�©������У�� / ��Կ / ���� / ���أ�

- **���ݻָ�����**��`importLegacyOrBackupData` �����ڴ�������У�� `OPENHOYI_IPAD_BACKUP`����ʽ/�汾/SHA-256 �淶������/�Զ������߷�Χ�� ID ��ͻ/5 ��λ����/��ʷ�ظ� ID ��Ƿ�����/�����˱��ط����ϣ����ȫ��ͨ�����д���Ⲣһ�����滻״̬���κ�ʧ��ֻ��ʾ������ԭ������δȷ��д���¼���ָ�ǰ�Զ�������գ��ɳ��ء�ͬʱ���ݵ��� Codex `HOYI_BACKUP` v1��У�����Ϊֻ���ɰ���ʷ/���߲�Ǩ����ǳɫ�����ԡ���ʾ��ƫ�ã������Ǳ����䷽�붹�⣩��
- **��Կ**��DeepSeek API Key �뿧�Ȼ� 6 λ����Ĵ� iOS Keychain��ThisDeviceOnly����JSON ״̬�ļ��뱸�ݲ��ٺ����ģ��ɰ������Զ�Ǩ�ơ�
- **AI ����**������ `AiAttachment.kt`������� 3 ����ͼƬ�ػ�ȥԪ���ݡ��߳���3200��JPEG��1 MiB���ı���128 KiB �Ҿܾ� bidi ���Ʒ���PDF��10 MiB�����ȱ������ֲ㣬�����ֲ���� DeepSeek OCR �˵㡣**ʣ����**��DOCX/PPTX ������Koog ����ʽ���ִ���������������ģ��/����ǿ��ѡ�������˱����Ի�ѹ��δʵ�֣����� Android ���У�������������ʵ API �������û����� Key ������֤��
- **����**��ȫ��Ŀ�ɵ���ؼ���С�߶�ͳһ ��48pt������ `frame(width:minHeight:)` �Ƿ����ء�
- **δ��֤**��խ������������Ӣ��/���ֺŽ�ͼ�� CI �� narrow/en/large ģʽ�ɼ��������˹�Ŀ�졣

## 6. HOYI.AI ԭ���Ա꣨���� `docs/plans/ai-*.md` �� `mobile/.../Ai*.kt`��upstream `7aa03acd`��

���� Android ʹ�� Koog ������ܣ�iPad ����ԭ�� Swift ����ͬһ��Լ��ͬһ��Ӧ�̡�ͬһϵͳ��ʾ��ͬһ���߼���Ԥ�㣩�����Ǽ����졣

| �������� | iPad ʵ�֣��ļ��� | �Զ���֤ |
| :--- | :--- | :--- |
| ��Ӧ��/ģ�ͣ�`deepseek-flash`��֧��ͼƬ����`deepseek-v4-pro`�������֣�������ǿ�� low/high/max��`thinking` ������`safety_check` high����� 8192 token | `AiPolicy.swift` `AiModelPolicy`/`AiReasoningEffort`��`AiEngine.swift` ������ | `AiEngineTests.testToolLoop��`��`testImagesAreRejectedForTextOnlyModel��` |
| ��ʽ�ظ� + ��ȷЭ�鱣����reasoning_content��tool_calls��tool ������ֱ��������У�飩 | `AiEngine.stream`��`AiProtocolHistory.validate` | `testToolLoopStreams��`��`testProtocolHistoryValidation` |
| 8 ��ֻ�����ߣ�`web_search`��`current_status`��`curves`��`extraction_history`��`extraction_samples`��`custom_curve_document`��`propose_custom_curve`��`present_curve_cards`��ÿ�λظ� ��12 �ι��ߡ���4 �μ�������50 ��ģ������120 �� | `AiEngine.runTool`��`AiProposals.swift`����ȡ�಻��¶�κο������� | `testSearchBudgetStopsAtFour��`��`testCurveCardsMustComeFromCandidates��` |
| ����������`POST /v1/tools/search`��count=3����ץȡ��ҳ���� http/https �������ܾ� IP/����/���˿�/���˺ţ� | `AiWebSearch` | `testWebSearchUrlSafety��` |
| �䷽�᰸�����Զ����棺У���ֻ���ڱ༭���д򿪡������û��ֶ����棻`create/replace/copy_from_factory` �ϸ������`transcribe_screenshot` ֻת¼������ֵ���� App ӳ�� schema3��ͼƬ ID ������ App �ṩ�ģ��κ���Ҫȡ������ֵ�ܾ�����ͣ���ԣ�`CustomCurveStartPolicy`��˫ģʽ����ͨ�� | `AiScreenshotProposal`��`AiCurveProposals`��`CurveLibraryView` Ԥ��༭�� | `testScreenshotTranscription��`��`testOrdinaryProposalSchemaIsStrict` |
| ������ѹ������200K token ʱ�����޹���ժҪ�������������һ�֣�ժҪ�����̳ɹ��ŷ������⣻ʧ�ܲ����ԡ������͡������ݸ� | `AiEngine.compactIfNeeded` | `testCompactionSummarizesOldTurnsOnce��`��`testCompactionFailure��`��`testCheckpointFailure��` |
| �ضϻظ����ñ�ǡ�δ��ɡ�����ִ�б��ضϵĹ��ߡ����Զ����� | `AiContextPolicy.incomplete` | `testTruncatedAnswerIsMarkedIncomplete��` |
| ������ͼƬ���ػ�ȥԪ���ݡ����ߡ�3200��JPEG��1 MiB����TXT/MD/CSV/JSON��UTF-8����128 KiB���ܾ�������Ʒ�����PDF/DOCX/PPTX������У�飬��10 MiB���� DOC/PPT �ܾ�������� 3 �����ϼ� ��20 MiB | `AiAttachments.swift` | `AiAttachmentTests` ȫ�� |
| �ĵ����׶� OCR���ȵ���ȷ�ϲ����� `POST /v1/tools/ocr`��purpose=text_recognition�������֣������ԣ������У��󱣴棬�ٴ�ȷ�ϲŷ����� | `AiDocumentOcr`��`AiAssistantView`������ȷ�Ͽ� | `testOcrResultParsing`��`testOcrMultipartBody��` |
| �Ự���棺AES-GCM ���ܣ���Կ�� Keychain��ThisDeviceOnly�����������ݡ���ʱ�������븱������ʼ�»Ự���������տ�ͬ�����ܣ������ݸ屣�� | `AiAttachmentVault`��`AppStore.writeAiSession/readAiSession` | `testVaultRoundTripAndTamperDetection` |
| ����/��˽��ͬ��汾 2���ɲ���ͬ�ⲻ���ܣ�������ͳ�ƣ���ģ��/����/������δȡ�������ر��������Ϊδ֪�� | `AiConsentPolicy`��`AiUsageLedger`��������� | `testModelAndConsentPolicy`��`testUsageLedgerCountsOnlyReportedUsage` |

### �������Դ��ڵĲ��죨��������
- ���ΰѹ�Ӧ�� SDK ��˲ʱ���������**�Զ����Բ���ʾ����**��`ai-connection-retry.md`����iPad ��**���Զ�����**��ʧ�ܼ�ͣ�������ݸ壩�������ظ��Ʒѡ�
- **ƾ�ݴ��ʣ�credential epoch��**�����θ��� API Key �����ɻỰ��iPad ����� Key ��Ự���ֲ��䣨Key ������ֻ�� Keychain����
- ʧ����ϵ�����`ai-reply-export-diagnostics.md`����ͼƬ��������Ԥ����`ai-image-previews.md`�����������Ʋ˵���ʽδ�����ظ�����֧��ϵͳѡ���ơ�
- DOCX/PPTX ������У����� ZIP ����Ŀ¼�����Ĵ�С��������������ѹУ�顣
- �ɰ� `HOYI_BACKUP` �� FNV У�����Ҫ���� JS `JSON.stringify` �ֽ���δ���֣������������ṹУ������ֻ�����롣
- ��ʵ DeepSeek ������OCR �Ʒѡ������������ֻ�����û������Լ��� API Key ��ʵ�⣻���ֿ����ȫ���ñ���ģ����Ӧ��
