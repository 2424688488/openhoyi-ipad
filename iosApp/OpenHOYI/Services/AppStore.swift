import Foundation
import SwiftUI
import CoreBluetooth
import OpenHoyiCore

@MainActor
final class OpenHoyiStore: ObservableObject {
    // MARK: - BLE & Session State
    @Published var bluetoothStateText: String = "初始化中"
    @Published var isScanning: Bool = false
    @Published var discoveredDevices: [DiscoveredBleDevice] = []
    @Published var coffeeState: String = "DISCONNECTED"
    @Published var scaleState: String = "DISCONNECTED"
    @Published var connectedScaleProtocol: String? = nil
    @Published var coffeePassword: String = "000000"
    @Published var lastBannerMessage: String? = nil

    // MARK: - Live Telemetry
    @Published var brewTempC: Double = 0.0
    @Published var steamTempC: Double = 0.0
    @Published var brewPressureBar: Double = 0.0
    @Published var steamPressureBar: Double = 0.0
    @Published var machineFlowMlS: Double = 0.0
    @Published var totalWaterMl: Double = 0.0
    @Published var scaleWeightG: Double = 0.0
    @Published var scaleFlowGS: Double = 0.0
    @Published var scaleBattery: Int? = nil
    @Published var elapsedSec: Double = 0.0
    @Published var isExtracting: Bool = false
    @Published var valveOpen: Bool = false
    @Published var alarmBits: Int = 0
    @Published var liveSamples: [ExtractionSample] = []

    // MARK: - Machine Settings & Sleep Schedule
    @Published var machineSettings = MachineSettingsSnapshot()
    @Published var weeklySleepDays: [SleepDayEditorItem] = SleepDayEditorItem.defaultWeek()

    // MARK: - Curves, Quick Slots & History
    @Published var factoryCurves: [HoyiCurve] = []
    @Published var customCurves: [HoyiCurve] = []
    @Published var quickSlotIds: [String] = ["factory-v3-001", "factory-v3-002", "factory-v3-003", "factory-v3-004", "factory-v3-005"]
    @Published var activeCurveId: String = "factory-v3-001"
    @Published var history: [ExtractionRecord] = []
    @Published var legacyHistory: [LegacyShotRecord] = []
    @Published var legacyCurves: LegacyCurveBundle? = nil

    // MARK: - Bean Inventory
    @Published var beanBatches: [BeanBatchBalance] = []
    @Published var beanEvents: [BeanInventoryEvent] = []
    @Published var pendingBeanDose: PendingBeanDose? = nil
    @Published var beanCorruptionWarning: String? = nil

    // MARK: - Appearance, AI & Diagnostics
    @Published var appearance = AppAppearanceSettings()
    @Published var deepSeek = DeepSeekSettings()
    @Published var aiMessages: [AiChatMessage] = []
    @Published var isAiSending: Bool = false
    @Published var diagnostics: [String] = []
    @Published var demoModeEnabled: Bool = false

    // MARK: - Internals
    private let bleCentral = OpenHoyiBleCentral()
    private let beanEngine = BeanInventoryEngine()
    private var bridge: IosDeviceBridge!
    private var bridgeListener: BridgeListenerProxy!
    private var tickTimer: Timer?
    private var demoTimer: Timer?
    private var demoTickCount: Int = 0
    private var activeShotStart: Date?

    var allCurves: [HoyiCurve] { factoryCurves + customCurves }
    var activeCurve: HoyiCurve? { allCurves.first { $0.id == activeCurveId } ?? factoryCurves.first }
    var isCoffeeReady: Bool { coffeeState == "READY" || demoModeEnabled }
    var isScaleReady: Bool { scaleState == "READY" || demoModeEnabled }

    init() {
        factoryCurves = FactoryCurveLoader.loadBundledCurves()
        let verifiedFrames = FactoryCurveLoader.loadVerifiedStartFrames()
        loadPersistedState()
        reloadBeanInventory()

        let proxy = BridgeListenerProxy()
        proxy.store = self
        self.bridgeListener = proxy

        self.bridge = IosDeviceBridge(
            coffeeTransport: bleCentral.coffeeDriver,
            scaleTransport: bleCentral.scaleDriver,
            listener: proxy,
            legacyVerifiedStartFrames: verifiedFrames
        )

        wireBleCallbacks()
        startSessionTicker()
    }

    private func wireBleCallbacks() {
        bleCentral.onBluetoothStateChanged = { [weak self] state in
            Task { @MainActor in
                switch state {
                case .poweredOn: self?.bluetoothStateText = "蓝牙已开启"
                case .poweredOff: self?.bluetoothStateText = "蓝牙未开启"
                case .unauthorized: self?.bluetoothStateText = "未授权蓝牙"
                case .unsupported: self?.bluetoothStateText = "设备不支持 BLE"
                default: self?.bluetoothStateText = "蓝牙初始化中"
                }
            }
        }
        bleCentral.onScanStateChanged = { [weak self] scanning in
            Task { @MainActor in self?.isScanning = scanning }
        }
        bleCentral.onDeviceDiscovered = { [weak self] dev in
            Task { @MainActor in
                guard let self else { return }
                if let idx = self.discoveredDevices.firstIndex(where: { $0.id == dev.id }) {
                    self.discoveredDevices[idx] = dev
                } else {
                    self.discoveredDevices.append(dev)
                }
            }
        }

        bleCentral.coffeeDriver.onComplete = { [weak self] gen, token, ok, reason, chars in
            self?.bridge.onCoffeeComplete(generation: gen, token: token, success: ok, reason: reason, characteristics: chars)
        }
        bleCentral.coffeeDriver.onDisconnected = { [weak self] gen, reason in
            self?.bridge.onCoffeeDisconnected(generation: gen, reason: reason)
        }
        bleCentral.coffeeDriver.onNotification = { [weak self] gen, svc, chr, data in
            self?.bridge.onCoffeeNotification(generation: gen, serviceUuid: svc, characteristicUuid: chr, data: data)
        }

        bleCentral.scaleDriver.onComplete = { [weak self] gen, token, ok, reason, chars in
            self?.bridge.onScaleComplete(generation: gen, token: token, success: ok, reason: reason, characteristics: chars)
        }
        bleCentral.scaleDriver.onDisconnected = { [weak self] gen, reason in
            self?.bridge.onScaleDisconnected(generation: gen, reason: reason)
        }
        bleCentral.scaleDriver.onNotification = { [weak self] gen, svc, chr, data in
            self?.bridge.onScaleNotification(generation: gen, serviceUuid: svc, characteristicUuid: chr, data: data)
        }
    }

    private func startSessionTicker() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.bridge.tick()
            }
        }
    }

    // MARK: - BLE Actions

    func activateBluetoothIfNeeded() {
        bleCentral.activateIfNeeded()
    }

    func startScan() {
        bleCentral.activateIfNeeded()
        discoveredDevices.removeAll()
        bleCentral.startScan(duration: 8.0)
        appendDiagnostic("开始扫描 HOYI 咖啡机与蓝牙电子秤...")
    }

    func stopScan() {
        bleCentral.stopScan()
    }

    func connectCoffee(device: DiscoveredBleDevice) {
        let digits = coffeePassword.filter(\.isNumber)
        guard digits.count == 6 else {
            showBanner("请输入 6 位数字咖啡机密码")
            return
        }
        bleCentral.stopScan()
        appendDiagnostic("连接咖啡机: \(device.name) (\(device.id))")
        bridge.connectCoffee(address: device.id, password6Digits: digits)
    }

    func disconnectCoffee() {
        bridge.disconnectCoffee()
    }

    func connectScale(device: DiscoveredBleDevice) {
        let proto = device.scaleProtocolId ?? "bookoo"
        bleCentral.stopScan()
        appendDiagnostic("连接电子秤: \(device.name) [\(proto)]")
        bridge.connectScale(address: device.id, protocolId: proto)
    }

    func disconnectScale() {
        bridge.disconnectScale()
    }

    func tareScale() {
        if demoModeEnabled {
            scaleWeightG = 0.0
            showBanner("演示电子秤已去皮")
            return
        }
        bridge.tareScale { [weak self] res in
            Task { @MainActor in
                self?.showBanner(res.success ? "电子秤去皮指令已发送" : "去皮失败: \(res.message)")
            }
        }
    }

    // MARK: - Extraction Controls

    func startExtraction(slot: Int = 7) {
        guard let curve = activeCurve else { return }
        if demoModeEnabled {
            startDemoExtraction(curve: curve)
            return
        }
        liveSamples.removeAll()
        activeShotStart = Date()
        let params = curve.toStartParameters(slot: slot)
        bridge.startExtraction(parameters: params) { [weak self] res in
            Task { @MainActor in
                if res.success {
                    self?.isExtracting = true
                    self?.showBanner("已发送萃取启动指令：\(curve.name)")
                } else {
                    self?.showBanner("启动被拦截或失败：\(res.message)")
                }
            }
        }
    }

    func stopExtraction(slot: Int = 7) {
        if demoModeEnabled {
            finishDemoExtraction()
            return
        }
        bridge.stopExtraction(slot: Int32(slot)) { [weak self] res in
            Task { @MainActor in
                if res.success {
                    self?.finalizeShotIfNeeded()
                    self?.isExtracting = false
                    self?.showBanner("已发送停止萃取指令")
                } else {
                    self?.showBanner("停止失败：\(res.message)")
                }
            }
        }
    }

    // MARK: - Machine Settings Commands

    func setBrewTemperature(_ celsius: Int) {
        if demoModeEnabled { machineSettings.brewTemperatureC = celsius; return }
        bridge.writeBrewTemperature(celsius: Int32(celsius)) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "冲煮温度已设为 \(celsius)°C" : "设置失败: \(res.message)") }
        }
    }

    func setBrewCompensation(_ celsius: Int) {
        if demoModeEnabled { machineSettings.brewCompensationC = celsius; return }
        bridge.writeBrewCompensation(celsius: Int32(celsius)) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "温度补偿已设为 \(celsius)°C" : "设置失败: \(res.message)") }
        }
    }

    func setSteamTemperature(_ celsius: Int) {
        if demoModeEnabled { machineSettings.steamTemperatureC = celsius; return }
        bridge.writeSteamTemperature(celsius: Int32(celsius)) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "蒸汽温度已设为 \(celsius)°C" : "设置失败: \(res.message)") }
        }
    }

    func setBrewHeating(_ enabled: Bool) {
        if demoModeEnabled { machineSettings.brewHeating = enabled; return }
        bridge.writeBrewHeating(enabled: enabled) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "冲煮加热已\(enabled ? "开启" : "关闭")" : "设置失败: \(res.message)") }
        }
    }

    func setSteamHeating(_ enabled: Bool) {
        if demoModeEnabled { machineSettings.steamHeating = enabled; return }
        bridge.writeSteamHeating(enabled: enabled) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "蒸汽加热已\(enabled ? "开启" : "关闭")" : "设置失败: \(res.message)") }
        }
    }

    func setLight(_ enabled: Bool) {
        if demoModeEnabled { machineSettings.lightOn = enabled; return }
        bridge.writeLight(enabled: enabled) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "照明已\(enabled ? "开启" : "关闭")" : "设置失败: \(res.message)") }
        }
    }

    func setRunMode(studio: Bool) {
        if demoModeEnabled { machineSettings.studioMode = studio; return }
        bridge.writeRunMode(studio: studio) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "运行模式已切换为\(studio ? "工作室模式" : "家用模式")" : "设置失败: \(res.message)") }
        }
    }

    func setWaterSupply(piped: Bool) {
        if demoModeEnabled { machineSettings.pipedWater = piped; return }
        bridge.writeWaterSupply(piped: piped) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "进水方式已切换为\(piped ? "上下水" : "水箱")" : "设置失败: \(res.message)") }
        }
    }

    func setLeverMode(pressure: Bool, flow: Bool) {
        if demoModeEnabled {
            machineSettings.leverPressure = pressure
            machineSettings.leverFlow = flow
            return
        }
        bridge.writeLeverMode(pressure: pressure, flow: flow) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "拨杆模式已更新" : "设置失败: \(res.message)") }
        }
    }

    func setStandby(minutes: Int, temperatureC: Int) {
        if demoModeEnabled {
            machineSettings.standbyMinutes = minutes
            machineSettings.standbyTemperatureC = temperatureC
            return
        }
        bridge.writeStandby(minutes: Int32(minutes), temperatureC: Int32(temperatureC)) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "待机参数已更新" : "设置失败: \(res.message)") }
        }
    }

    func setSleepScheduleEnabled(_ enabled: Bool) {
        if demoModeEnabled { machineSettings.sleepScheduleEnabled = enabled; return }
        bridge.writeSleepScheduleEnabled(enabled: enabled) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "睡眠计划已\(enabled ? "启用" : "停用")" : "设置失败: \(res.message)") }
        }
    }

    func saveWeeklySleepSchedule() {
        if demoModeEnabled { showBanner("演示模式：7 天睡眠计划已保存"); return }
        let kmpDays = weeklySleepDays.map { d in
            WeeklySleepDay(
                enabled: d.enabled,
                time: SleepDay(
                    sleepHour: Int32(d.sleepHour),
                    sleepMinute: Int32(d.sleepMinute),
                    wakeHour: Int32(d.wakeHour),
                    wakeMinute: Int32(d.wakeMinute)
                )
            )
        }
        bridge.writeWeeklySleepSchedule(days: kmpDays) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "7 天睡眠计划已写入机器" : "写入失败: \(res.message)") }
        }
    }

    func enterSleepNow() {
        if demoModeEnabled { showBanner("演示模式：已发送立即休眠"); return }
        bridge.enterSleepNow { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "机器已进入休眠" : "休眠失败: \(res.message)") }
        }
    }

    func resetCupCount() {
        if demoModeEnabled { machineSettings.cupCount = 0; showBanner("演示模式：杯数已清零"); return }
        bridge.resetCupCount(expectedCount: Int32(machineSettings.cupCount)) { [weak self] res in
            Task { @MainActor in self?.showBanner(res.success ? "累计杯数已清零" : "清零失败: \(res.message)") }
        }
    }

    // MARK: - Curves & Quick Slots

    func setQuickSlot(index: Int, curveId: String) {
        guard index >= 0 && index < 5 else { return }
        if quickSlotIds.count < 5 {
            quickSlotIds = Array((quickSlotIds + ["factory-v3-001", "factory-v3-002", "factory-v3-003", "factory-v3-004", "factory-v3-005"]).prefix(5))
        }
        quickSlotIds[index] = curveId
        persistState()
    }

    func saveCustomCurve(_ curve: HoyiCurve) {
        if let idx = customCurves.firstIndex(where: { $0.id == curve.id }) {
            customCurves[idx] = curve
        } else {
            customCurves.insert(curve, at: 0)
        }
        activeCurveId = curve.id
        persistState()
    }

    func deleteCustomCurve(id: String) {
        customCurves.removeAll { $0.id == id }
        if activeCurveId == id {
            activeCurveId = factoryCurves.first?.id ?? "factory-v3-001"
        }
        persistState()
    }

    // MARK: - Legacy Import & History Export

    func importLegacyFile(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if let shots = try? LegacyImportCodec.parseLegacyHistory(data: data) {
                var merged = Dictionary(uniqueKeysWithValues: legacyHistory.map { ($0.id, $0) })
                var added = 0
                for s in shots where merged[s.id] == nil {
                    merged[s.id] = s
                    added += 1
                }
                legacyHistory = merged.values.sorted { $0.createdAtMs > $1.createdAtMs }
                persistState()
                showBanner("已导入 \(added) 条旧版历史（共 \(legacyHistory.count) 条）")
                return
            }
            if let bundle = try? LegacyImportCodec.parseLegacyCurves(data: data) {
                legacyCurves = bundle
                persistState()
                showBanner("已导入 \(bundle.curves.count) 条旧版曲线（只读查看）")
                return
            }
            showBanner("无法识别文件格式，请选择 OpenHOYI 旧版历史或曲线 JSON")
        } catch {
            showBanner("导入失败: \(error.localizedDescription)")
        }
    }

    func exportHistoryJsonURL() -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history) else { return nil }
        let fileUrl = FileManager.default.temporaryDirectory.appendingPathComponent("openhoyi-history-\(Int(Date().timeIntervalSince1970)).json")
        try? data.write(to: fileUrl)
        return fileUrl
    }

    func exportDiagnosticsURL() -> URL? {
        let text = diagnostics.joined(separator: "\n")
        let fileUrl = FileManager.default.temporaryDirectory.appendingPathComponent("openhoyi-diagnostics-\(Int(Date().timeIntervalSince1970)).log")
        try? text.write(to: fileUrl, atomically: true, encoding: .utf8)
        return fileUrl
    }

    // MARK: - Custom Background Image

    func saveCustomBackgroundImage(data: Data) {
        let dir = appSupportDirectory()
        let filename = "custom-bg.jpg"
        let dest = dir.appendingPathComponent(filename)
        do {
            try data.write(to: dest)
            appearance.customBackgroundFilename = filename
            appearance.background = .customPhoto
            persistState()
            showBanner("已保存本地自定义背景（仅保存在本机）")
        } catch {
            showBanner("背景保存失败: \(error.localizedDescription)")
        }
    }

    func loadCustomBackgroundImage() -> UIImage? {
        guard let name = appearance.customBackgroundFilename else { return nil }
        let url = appSupportDirectory().appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - DeepSeek AI Assistant

    func sendAiPrompt(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard deepSeek.userConsented else {
            showBanner("请先同意将对话与所选上下文发送至 DeepSeek API")
            return
        }
        guard !deepSeek.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showBanner("请先配置 DeepSeek API Key")
            return
        }

        aiMessages.append(AiChatMessage(role: .user, content: trimmed))
        isAiSending = true
        defer { isAiSending = false }

        let systemPrompt = buildAiSystemPrompt()
        var payloadMessages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for m in aiMessages.suffix(12) {
            payloadMessages.append(["role": m.role == .user ? "user" : "assistant", "content": m.content])
        }

        do {
            let reply = try await callDeepSeek(messages: payloadMessages)
            let proposed = extractProposedCurve(from: reply)
            aiMessages.append(AiChatMessage(role: .assistant, content: reply, proposedCurve: proposed))
            persistState()
        } catch {
            aiMessages.append(AiChatMessage(role: .assistant, content: "请求 DeepSeek 失败：\(error.localizedDescription)"))
        }
    }

    private func triggerAutoShotReviewIfEnabled(record: ExtractionRecord) {
        guard deepSeek.userConsented, deepSeek.autoReviewAfterShot,
              !deepSeek.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              record.samples.count >= 5 else { return }
        Task {
            let prompt = """
            请仅基于以下单杯实测萃取数据给出简明专业的中文萃取评价（不涉及聊天或其它杯历史）：
            - 曲线：\(record.curveName)
            - 时长：\(record.durationSec) 秒
            - 峰值压力：\(String(format: "%.1f", record.peakPressureBar)) bar
            - 平均冲煮温度：\(String(format: "%.1f", record.avgTempC)) °C
            - 总出水量：\(String(format: "%.1f", record.totalWaterMl)) ml
            - 最终液重：\(String(format: "%.1f", record.finalWeightG)) g
            - 采样点数：\(record.samples.count)
            """
            if let review = try? await callDeepSeek(messages: [
                ["role": "system", "content": "你是 HOYI.AI 咖啡萃取分析助手，请基于实测数据给出简洁、可执行的复盘建议。"],
                ["role": "user", "content": prompt]
            ]) {
                if let idx = self.history.firstIndex(where: { $0.id == record.id }) {
                    self.history[idx].aiReview = review
                    self.persistState()
                }
            }
        }
    }

    private func buildAiSystemPrompt() -> String {
        var lines = [
            "你是 HOYI.AI，运行在 12.9 英寸 iPad Pro 上的 OpenHOYI 咖啡萃取助手。请用中文简洁专业地回答，绝不自动控制机器。",
            "如需建议一条新的自定义配方，可在回复末尾附带一个 JSON 代码块（包含 name, temperatureC, flowMl, preinfusionSeconds, variableFlowLogic, targets(4个整数,bar*10或ml/s*10), segmentFlowMl(4个整数,ml)），用户可在原生界面确认后保存。"
        ]
        if deepSeek.includeMachineState {
            lines.append("当前机器状态：\(coffeeState)，固件 \(machineSettings.firmwareText)，冲煮温 \(String(format: "%.1f", brewTempC))°C，蒸汽温 \(String(format: "%.1f", steamTempC))°C，压力 \(String(format: "%.1f", brewPressureBar)) bar，电子秤 \(String(format: "%.1f", scaleWeightG)) g。")
        }
        if deepSeek.includeActiveCurve, let c = activeCurve {
            lines.append("当前选中曲线：\(c.name)（\(c.temperatureC)°C，总水量 \(c.flowMl)ml，预浸泡 \(c.preinfusionSeconds)s，模式：\(c.variableFlowLogic ? "变流" : "变压")）。")
        }
        if deepSeek.includeRecentHistory, let latest = history.first {
            lines.append("最近一杯记录：\(latest.curveName)，\(latest.durationSec)s，峰值 \(String(format: "%.1f", latest.peakPressureBar))bar，液重 \(String(format: "%.1f", latest.finalWeightG))g。")
        }
        return lines.joined(separator: "\n")
    }

    private func callDeepSeek(messages: [[String: String]]) async throws -> String {
        guard let url = URL(string: "https://api.deepseek.com/chat/completions") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(deepSeek.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": deepSeek.model,
            "messages": messages,
            "temperature": 0.6
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "DeepSeek", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw NSError(domain: "DeepSeek", code: -1, userInfo: [NSLocalizedDescriptionKey: "响应解析失败"])
        }
        return content
    }

    private func extractProposedCurve(from text: String) -> HoyiCurve? {
        guard let start = text.range(of: "```json"),
              let end = text.range(of: "```", range: start.upperBound..<text.endIndex) else { return nil }
        let rawJson = String(text[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = rawJson.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = obj["name"] as? String else { return nil }
        let temp = (obj["temperatureC"] as? Int) ?? 92
        let flowMl = (obj["flowMl"] as? Int) ?? 65
        let pre = (obj["preinfusionSeconds"] as? Int) ?? 5
        let varFlow = (obj["variableFlowLogic"] as? Bool) ?? false
        let targets = (obj["targets"] as? [Int]) ?? [30, 90, 60, 0]
        let flows = (obj["segmentFlowMl"] as? [Int]) ?? [15, 35, 15, 0]
        let segCount = max(2, min(4, flows.filter { $0 > 0 }.count))
        return HoyiCurve(
            id: "ai-\(UUID().uuidString.prefix(8))",
            isFactory: false,
            category: .medium,
            name: name,
            tips: "由 HOYI.AI 提议，需在原生界面确认后使用。",
            flowMl: flowMl,
            weightTenthsGram: 360,
            weightCompensationTenthsGram: 0,
            preinfusionSeconds: pre,
            temperatureC: min(max(temp, 75), 105),
            pressureLogic: varFlow,
            variableFlowLogic: varFlow,
            segmentCount: segCount,
            targets: Array((targets + [0, 0, 0, 0]).prefix(4)),
            segmentFlowMl: Array((flows + [0, 0, 0, 0]).prefix(4)),
            firstDurationSeconds: 5
        )
    }

    // MARK: - Demo Simulation Mode (for testing 12.9" iPad Pro UI without physical machine)

    func toggleDemoMode(_ enabled: Bool) {
        demoModeEnabled = enabled
        demoTimer?.invalidate()
        demoTimer = nil
        if enabled {
            coffeeState = "READY"
            scaleState = "READY"
            connectedScaleProtocol = "bookoo"
            machineSettings.firmwareText = "1.1.6 (Demo)"
            machineSettings.brewHeating = true
            machineSettings.steamHeating = true
            brewTempC = 92.4
            steamTempC = 135.2
            scaleWeightG = 0.0
            scaleBattery = 92
            showBanner("已开启演示模式：可体验 12.9\" iPad Pro 实时曲线与全部功能")
        } else {
            isExtracting = false
            coffeeState = "DISCONNECTED"
            scaleState = "DISCONNECTED"
        }
    }

    private func startDemoExtraction(curve: HoyiCurve) {
        liveSamples.removeAll()
        demoTickCount = 0
        elapsedSec = 0
        totalWaterMl = 0
        scaleWeightG = 0
        isExtracting = true
        valveOpen = true
        activeShotStart = Date()
        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isExtracting else { return }
                self.demoTickCount += 1
                let t = Double(self.demoTickCount) * 0.5
                self.elapsedSec = t
                let targetP = t < 5 ? 2.5 : (t < 20 ? 9.0 : max(4.0, 9.0 - (t - 20) * 0.35))
                self.brewPressureBar = max(0, targetP + Double.random(in: -0.15...0.15))
                self.brewTempC = Double(curve.temperatureC) + Double.random(in: -0.3...0.3)
                self.machineFlowMlS = t < 5 ? 1.8 : 2.2 + Double.random(in: -0.15...0.15)
                self.totalWaterMl += self.machineFlowMlS * 0.5
                self.scaleFlowGS = t < 6 ? 0.1 : max(0, 1.7 + Double.random(in: -0.2...0.2))
                self.scaleWeightG += self.scaleFlowGS * 0.5
                self.liveSamples.append(
                    ExtractionSample(
                        elapsedSec: t,
                        pressureBar: self.brewPressureBar,
                        brewTempC: self.brewTempC,
                        machineFlowMlS: self.machineFlowMlS,
                        totalWaterMl: self.totalWaterMl,
                        scaleWeightG: self.scaleWeightG,
                        scaleFlowGS: self.scaleFlowGS
                    )
                )
                if t >= 30.0 {
                    self.finishDemoExtraction()
                }
            }
        }
    }

    private func finishDemoExtraction() {
        demoTimer?.invalidate()
        demoTimer = nil
        isExtracting = false
        valveOpen = false
        brewPressureBar = 0
        machineFlowMlS = 0
        scaleFlowGS = 0
        finalizeShotIfNeeded()
    }

    // MARK: - KMP Event Handlers

    func handleCoffeeState(stateName: String, firmware: String?, failure: String?) {
        coffeeState = stateName
        if let fw = firmware { machineSettings.firmwareText = fw }
        if let fail = failure {
            appendDiagnostic("咖啡机连接失败: \(fail)")
            showBanner("咖啡机状态异常: \(fail)")
        }
    }

    func handleScaleState(stateName: String, protocolId: String?) {
        scaleState = stateName
        connectedScaleProtocol = protocolId
    }

    func handleSettings(_ s: Settings) {
        machineSettings = MachineSettingsSnapshot(
            firmwareText: "\(s.firmwareMajor).\(s.firmwareMinor).\(s.firmwarePatch)",
            brewTemperatureC: Int(s.brewTemperatureC),
            brewCompensationC: Int(s.brewCompensationTenthsC) / 10,
            steamTemperatureC: Int(s.steamTemperatureC),
            brewHeating: s.brewHeating,
            steamHeating: s.steamHeating,
            lightOn: (s.flags & 0x08) != 0,
            studioMode: (s.flags & 0x04) != 0,
            pipedWater: (s.flags & 0x02) != 0,
            sleepScheduleEnabled: (s.flags & 0x01) != 0,
            leverPressure: (s.flags & 0x80) != 0,
            leverFlow: (s.flags & 0x40) != 0,
            standbyMinutes: Int(s.standbyMinutes),
            standbyTemperatureC: Int(s.standbyTemperatureC),
            cupCount: Int(s.cupCount),
            filterInstalled: s.filterInstalled?.boolValue
        )
    }

    func handleIdleTelemetry(_ t: IdleTelemetry) {
        if isExtracting {
            finalizeShotIfNeeded()
            isExtracting = false
        }
        brewTempC = Double(t.brewTemperatureHundredthsC) / 100.0
        steamTempC = Double(t.steamTemperatureHundredthsC) / 100.0
        brewPressureBar = Double(t.brewPressureTenthsBar) / 10.0
        steamPressureBar = Double(t.steamPressureTenthsBar) / 10.0
        alarmBits = Int(t.alarmBits)
        machineSettings.cupCount = Int(t.cupCount)
        valveOpen = false
    }

    func handleExtractionTelemetry(_ t: ExtractionTelemetry) {
        if !isExtracting {
            isExtracting = true
            liveSamples.removeAll()
            activeShotStart = Date()
        }
        elapsedSec = Double(t.elapsedSeconds)
        brewPressureBar = Double(t.pressureTenthsBar) / 10.0
        totalWaterMl = Double(t.totalWaterTenthsMl) / 10.0
        brewTempC = Double(t.brewTemperatureHundredthsC) / 100.0
        machineFlowMlS = Double(t.flowTenthsMlPerSecond) / 10.0
        valveOpen = t.valveOpen
        liveSamples.append(
            ExtractionSample(
                elapsedSec: elapsedSec,
                pressureBar: brewPressureBar,
                brewTempC: brewTempC,
                machineFlowMlS: machineFlowMlS,
                totalWaterMl: totalWaterMl,
                scaleWeightG: scaleWeightG,
                scaleFlowGS: scaleFlowGS
            )
        )
    }

    func handleWeeklySchedule(_ schedule: WeeklySleepSchedule) {
        let items = schedule.days.enumerated().map { idx, d in
            SleepDayEditorItem(
                id: idx,
                enabled: d.enabled,
                sleepHour: Int(d.time.sleepHour),
                sleepMinute: Int(d.time.sleepMinute),
                wakeHour: Int(d.time.wakeHour),
                wakeMinute: Int(d.time.wakeMinute)
            )
        }
        if items.count == 7 { weeklySleepDays = items }
    }

    func handleScaleObservation(_ obs: ScaleObservation) {
        scaleWeightG = Double(obs.hundredthsGram) / 100.0
        if let flow = obs.deviceFlowHundredths {
            scaleFlowGS = Double(flow.int32Value) / 100.0
        }
        if let bat = obs.batteryPercent {
            scaleBattery = Int(bat.int32Value)
        }
    }

    private func finalizeShotIfNeeded() {
        guard !liveSamples.isEmpty else { return }
        let curve = activeCurve
        let peakP = liveSamples.map(\.pressureBar).max() ?? 0
        let avgT = liveSamples.map(\.brewTempC).reduce(0, +) / Double(liveSamples.count)
        let linkedDose = (pendingBeanDose?.confirmed == true) ? pendingBeanDose : nil
        let record = ExtractionRecord(
            createdAt: activeShotStart ?? Date(),
            curveId: curve?.id ?? "unknown",
            curveName: curve?.name ?? "萃取记录",
            durationSec: Int(liveSamples.last?.elapsedSec ?? elapsedSec),
            peakPressureBar: peakP,
            avgTempC: avgT,
            totalWaterMl: liveSamples.last?.totalWaterMl ?? totalWaterMl,
            finalWeightG: liveSamples.last?.scaleWeightG ?? scaleWeightG,
            samples: liveSamples,
            beanBatchId: linkedDose?.batchId,
            beanName: linkedDose?.beanName,
            beanDoseMg: linkedDose?.doseMg
        )
        if linkedDose != nil {
            pendingBeanDose = nil
        }
        history.insert(record, at: 0)
        persistState()
        triggerAutoShotReviewIfEnabled(record: record)
    }

    // MARK: - Bean Inventory Actions

    private var beanLedgerURL: URL { appSupportDirectory().appendingPathComponent("bean-inventory-v1.json") }

    func reloadBeanInventory() {
        beanEngine.load(from: beanLedgerURL)
        beanBatches = beanEngine.batches
        beanEvents = beanEngine.events
        beanCorruptionWarning = beanEngine.corruptionWarning
    }

    func addBeanBatch(
        beanName: String,
        roaster: String,
        initialGrams: Double,
        purchasedOn: Date?,
        roastedOn: Date?,
        openedOn: Date?,
        notes: String,
        existingBeanId: String? = nil
    ) {
        do {
            _ = try beanEngine.addBatch(
                beanName: beanName,
                roaster: roaster,
                initialGrams: initialGrams,
                purchasedOn: purchasedOn,
                roastedOn: roastedOn,
                openedOn: openedOn,
                notes: notes,
                existingBeanId: existingBeanId,
                storageURL: beanLedgerURL
            )
            reloadBeanInventory()
            showBanner("已入库：\(beanName)（\(String(format: "%.1f", initialGrams))g）")
        } catch {
            showBanner("入库失败：\(error.localizedDescription)")
        }
    }

    func savePendingBeanDose(batch: CoffeeBeanBatch, grams: Double) {
        let mg = Int64((grams * 1000.0).rounded())
        guard mg > 0 else { return }
        pendingBeanDose = PendingBeanDose(
            eventId: UUID().uuidString,
            batchId: batch.id,
            beanName: batch.bean.name,
            doseMg: mg,
            confirmed: false,
            confirmedAt: nil
        )
        persistState()
        showBanner("已保存本次用豆选择（尚未扣库存），请核对后点击确认扣减")
    }

    func confirmPendingBeanDose() {
        guard var pending = pendingBeanDose, !pending.confirmed else { return }
        do {
            _ = try beanEngine.consume(
                eventId: pending.eventId,
                batchId: pending.batchId,
                amountMg: pending.doseMg,
                storageURL: beanLedgerURL
            )
            pending.confirmed = true
            pending.confirmedAt = Date()
            pendingBeanDose = pending
            reloadBeanInventory()
            persistState()
            showBanner("已确认扣减 \(String(format: "%.2f", Double(pending.doseMg) / 1000.0))g，将关联下一杯萃取")
        } catch {
            showBanner("扣减失败：\(error.localizedDescription)")
        }
    }

    func cancelPendingBeanDose() {
        pendingBeanDose = nil
        persistState()
        showBanner("已清除本次用豆选择（已扣库存不自动返还，如需更正请使用库存调整）")
    }

    func adjustBeanBatch(batchId: String, deltaGrams: Double, reason: String) {
        let deltaMg = Int64((deltaGrams * 1000.0).rounded())
        do {
            _ = try beanEngine.adjust(batchId: batchId, deltaMg: deltaMg, reason: reason, storageURL: beanLedgerURL)
            reloadBeanInventory()
            showBanner("库存调整已记录")
        } catch {
            showBanner("调整失败：\(error.localizedDescription)")
        }
    }

    func exportBeanInventoryURL() -> URL? {
        guard let data = beanEngine.exportJSON() else { return nil }
        let fileUrl = FileManager.default.temporaryDirectory.appendingPathComponent("openhoyi-beans-\(Int(Date().timeIntervalSince1970)).json")
        try? data.write(to: fileUrl)
        return fileUrl
    }

    // MARK: - Persistence & Helpers

    func appendDiagnostic(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        diagnostics.append("[\(stamp)] \(line)")
        if diagnostics.count > 500 { diagnostics.removeFirst(diagnostics.count - 500) }
    }

    func showBanner(_ message: String) {
        lastBannerMessage = message
        appendDiagnostic("UI: \(message)")
    }

    private struct PersistedPayload: Codable {
        var customCurves: [HoyiCurve]
        var quickSlotIds: [String]
        var activeCurveId: String
        var history: [ExtractionRecord]
        var legacyHistory: [LegacyShotRecord]
        var legacyCurves: LegacyCurveBundle?
        var appearance: AppAppearanceSettings
        var deepSeek: DeepSeekSettings
        var aiMessages: [AiChatMessage]
        var coffeePassword: String
        var pendingBeanDose: PendingBeanDose?
    }

    private func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("OpenHOYI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var stateFileURL: URL { appSupportDirectory().appendingPathComponent("state-v1.json") }

    func persistState() {
        let payload = PersistedPayload(
            customCurves: customCurves,
            quickSlotIds: quickSlotIds,
            activeCurveId: activeCurveId,
            history: Array(history.prefix(500)),
            legacyHistory: legacyHistory,
            legacyCurves: legacyCurves,
            appearance: appearance,
            deepSeek: deepSeek,
            aiMessages: Array(aiMessages.suffix(60)),
            coffeePassword: coffeePassword,
            pendingBeanDose: pendingBeanDose
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(payload) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    private func loadPersistedState() {
        guard let data = try? Data(contentsOf: stateFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(PersistedPayload.self, from: data) else { return }
        customCurves = payload.customCurves
        if payload.quickSlotIds.count == 5 { quickSlotIds = payload.quickSlotIds }
        activeCurveId = payload.activeCurveId
        history = payload.history
        legacyHistory = payload.legacyHistory
        legacyCurves = payload.legacyCurves
        appearance = payload.appearance
        deepSeek = payload.deepSeek
        aiMessages = payload.aiMessages
        coffeePassword = payload.coffeePassword
        pendingBeanDose = payload.pendingBeanDose
    }
}

private final class BridgeListenerProxy: NSObject, IosBridgeListener {
    weak var store: OpenHoyiStore?

    func onCoffeeStateChanged(stateName: String, firmware: String?, failureReason: String?) {
        Task { @MainActor in store?.handleCoffeeState(stateName: stateName, firmware: firmware, failure: failureReason) }
    }

    func onScaleStateChanged(stateName: String, protocolId: String?) {
        Task { @MainActor in store?.handleScaleState(stateName: stateName, protocolId: protocolId) }
    }

    func onSettings(settings: Settings) {
        Task { @MainActor in store?.handleSettings(settings) }
    }

    func onIdleTelemetry(telemetry: IdleTelemetry) {
        Task { @MainActor in store?.handleIdleTelemetry(telemetry) }
    }

    func onExtractionTelemetry(telemetry: ExtractionTelemetry) {
        Task { @MainActor in store?.handleExtractionTelemetry(telemetry) }
    }

    func onWeeklySleepSchedule(schedule: WeeklySleepSchedule) {
        Task { @MainActor in store?.handleWeeklySchedule(schedule) }
    }

    func onScaleObservation(observation: ScaleObservation) {
        Task { @MainActor in store?.handleScaleObservation(observation) }
    }

    func onDiagnostic(message: String) {
        Task { @MainActor in store?.appendDiagnostic(message) }
    }
}
