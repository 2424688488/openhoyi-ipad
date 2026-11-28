import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct SettingsAppearanceView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var section: String = "boilers"
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showFileImporter = false
    @State private var confirmSleepNow = false
    @State private var showCupResetSheet = false
    @State private var cupResetInput = ""

    @State private var batchSleepHour = 22
    @State private var batchSleepMinute = 0
    @State private var batchWakeHour = 7
    @State private var batchWakeMinute = 30

    private let standbyOptions = [0, 15, 30, 60, 120]

    private var settingsSections: [(String, String, String)] {
        [
            ("boilers", "thermometer.medium", store.tr("温度与双锅炉", "Boilers & Temp")),
            ("machine", "switch.2", store.tr("机器功能与供水", "Machine & Water")),
            ("sleep", "moon.zzz", store.tr("待机与每周睡眠", "Standby & Sleep")),
            ("backup", "externaldrive.badge.checkmark", store.tr("备份恢复与核对", "Backup & Recovery")),
            ("appearance", "paintbrush", store.tr("外观字号与提示音", "Appearance & Audio")),
            ("device", "antenna.radiowaves.left.and.right", store.tr("设备信息与日志", "Device & Logs"))
        ]
    }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        GeometryReader { geometry in
            let wide = geometry.size.width >= 800
            let panelWidth = geometry.size.width - (wide ? 248 : 0)
            let summaryColumns = panelWidth >= 720 ? 4 : (panelWidth >= 390 ? 2 : 1)
            VStack(spacing: 0) {
                if !wide {
                    Picker(store.tr("设置分类", "Settings Category"), selection: $section) {
                        ForEach(settingsSections, id: \.0) { item in
                            Label(item.2, systemImage: item.1).tag(item.0)
                        }
                    }
                    .pickerStyle(.menu)
                    .font(.system(size: 16 * fs, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, 16)
                    .background(tokens.paper)
                }
                HStack(spacing: 0) {
                if wide {
            // Left Categorized Settings Navigation
            VStack(alignment: .leading, spacing: 8) {
                Text(store.tr("系统与机器设置", "Machine & App Settings"))
                    .font(.system(size: 18 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)
                    .padding(.horizontal, 14)
                    .padding(.top, 18)
                    .padding(.bottom, 6)

                ForEach(settingsSections, id: \.0) { item in
                    let active = section == item.0
                    Button {
                        section = item.0
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.1)
                                .frame(width: 22)
                            Text(item.2)
                                .font(.system(size: 15 * fs, weight: active ? .bold : .medium))
                            Spacer()
                            if item.0 == "backup" && store.hasUnresolvedMachineWrite {
                                Circle().fill(Color.orange).frame(width: 8, height: 8)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(active ? tokens.activeFill : Color.clear)
                        .foregroundStyle(active ? tokens.accent : tokens.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(width: 248)
            .background(tokens.paper)
            .overlay(alignment: .trailing) {
                Rectangle().fill(tokens.line).frame(width: 1)
            }
                }

            // Right Active Settings Panel
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Top 4 Readback Summary Cards
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: summaryColumns), spacing: 12) {
                        readbackTile(
                            store.tr("连接与固件", "Firmware"),
                            store.isCoffeeReady ? (store.machineSettings.firmwareText.isEmpty ? "已连接" : "FW \(store.machineSettings.firmwareText)") : store.tr("未连接", "Offline"),
                            tokens: tokens, fs: fs
                        )
                        readbackTile(
                            store.tr("冲泡 / 蒸汽目标", "Targets"),
                            store.isSettingsFresh ? "\(store.machineSettings.brewTemperatureC)°C / \(store.machineSettings.steamTemperatureC)°C" : "-- / --",
                            tokens: tokens, fs: fs
                        )
                        readbackTile(
                            store.tr("运行与供水", "Mode & Water"),
                            store.isSettingsFresh
                                ? "\(store.machineSettings.studioMode ? store.tr("工作室", "Studio") : store.tr("家用", "Home")) · \(store.machineSettings.pipedWater ? store.tr("上下水", "Plumbed") : store.tr("水箱", "Tank"))"
                                : "--",
                            tokens: tokens, fs: fs
                        )
                        readbackTile(
                            store.tr("累计出品杯数", "Cup Count"),
                            store.machineSettings.cupCount.map { "\($0) \(store.tr("杯", "cups"))" } ?? "--",
                            tokens: tokens, fs: fs
                        )
                    }

                    switch section {
                    case "boilers":
                        boilersPanel(tokens: tokens, fs: fs)
                    case "machine":
                        machineHardwarePanel(tokens: tokens, fs: fs)
                    case "sleep":
                        sleepSchedulePanel(tokens: tokens, fs: fs)
                    case "backup":
                        backupAndRecoveryPanel(tokens: tokens, fs: fs)
                    case "appearance":
                        appearanceAudioPanel(tokens: tokens, fs: fs)
                    default:
                        deviceAndLogsPanel(tokens: tokens, fs: fs)
                    }
                }
                .padding(wide ? 24 : 16)
            }
            .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear { consumeRequestedSection() }
        .onChange(of: store.requestedSettingsSection) { _ in consumeRequestedSection() }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.json]) { res in
            if case let .success(url) = res {
                store.importLegacyOrBackupFile(url: url)
            }
        }
        .alert(store.tr("确认让咖啡机立即进入休眠？", "Put machine to sleep now?"), isPresented: $confirmSleepNow) {
            Button(store.tr("取消", "Cancel"), role: .cancel) {}
            Button(store.tr("立即休眠", "Sleep Now")) { store.enterSleepNow() }
        }
        .sheet(isPresented: $showCupResetSheet) {
            NavigationStack {
                Form {
                    Section(store.tr("为防误清零，请输入上方显示的当前累计杯数进行核对", "Enter current cup count to confirm reset")) {
                        TextField(store.tr("输入当前累计杯数", "Current cup count"), text: $cupResetInput)
                            .keyboardType(.numberPad)
                    }
                }
                .navigationTitle(store.tr("清零累计杯数", "Reset Cup Count"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(store.tr("取消", "Cancel")) { showCupResetSheet = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(store.tr("确认清零", "Reset"), role: .destructive) {
                            if let count = Int(cupResetInput) {
                                store.resetCupCount(confirmedCurrentCount: count)
                                showCupResetSheet = false
                            } else {
                                store.showBanner("请输入有效的数字杯数")
                            }
                        }
                    }
                }
            }
        }
    }

    private func consumeRequestedSection() {
        if let requested = store.requestedSettingsSection,
           settingsSections.contains(where: { $0.0 == requested }) {
            section = requested
            store.requestedSettingsSection = nil
        }
    }

    private func boilersPanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("冲泡锅炉参数（75–105 °C）", "Brew Boiler (75–105 °C)"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                Toggle(store.tr("冲泡锅炉加热开关", "Brew Boiler Heating"), isOn: Binding(
                    get: { store.machineSettings.brewHeating ?? false },
                    set: { store.setBrewHeating($0) }
                ))
                .font(.system(size: 15 * fs, weight: .medium))

                Stepper(store.tr("冲泡目标水温：\(store.machineSettings.brewTemperatureC) °C", "Brew Target: \(store.machineSettings.brewTemperatureC) °C"),
                        value: Binding(
                            get: { store.machineSettings.brewTemperatureC },
                            set: { store.setBrewTemperature($0) }
                        ), in: 75...105)
                .font(.system(size: 15 * fs))

                Stepper(store.tr("冲泡温度补偿：\(store.machineSettings.brewCompensationC) °C（0–5 °C）", "Brew Temp Compensation: \(store.machineSettings.brewCompensationC) °C"),
                        value: Binding(
                            get: { store.machineSettings.brewCompensationC },
                            set: { store.setBrewCompensation($0) }
                        ), in: 0...5)
                .font(.system(size: 15 * fs))
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("蒸汽锅炉参数（110–145 °C）", "Steam Boiler (110–145 °C)"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                Toggle(store.tr("蒸汽锅炉加热开关", "Steam Boiler Heating"), isOn: Binding(
                    get: { store.machineSettings.steamHeating ?? false },
                    set: { store.setSteamHeating($0) }
                ))
                .font(.system(size: 15 * fs, weight: .medium))

                Stepper(store.tr("蒸汽目标温度：\(store.machineSettings.steamTemperatureC) °C", "Steam Target: \(store.machineSettings.steamTemperatureC) °C"),
                        value: Binding(
                            get: { store.machineSettings.steamTemperatureC },
                            set: { store.setSteamTemperature($0) }
                        ), in: 110...145)
                .font(.system(size: 15 * fs))
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func machineHardwarePanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("照明、运行模式、供水与拨杆控制", "Lighting, Mode, Water & Lever"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                Toggle(store.tr("机身照明灯", "Cup Warmer / Brew Light"), isOn: Binding(
                    get: { store.machineSettings.lightOn },
                    set: { store.setLight($0) }
                ))
                .font(.system(size: 15 * fs))

                Toggle(store.tr("工作室模式（关闭为家用模式）", "Studio Mode (Off = Home Mode)"), isOn: Binding(
                    get: { store.machineSettings.studioMode },
                    set: { store.setRunMode(studio: $0) }
                ))
                .font(.system(size: 15 * fs))

                Toggle(store.tr("外接上下水管路（关闭为内置水箱）", "Plumbed Water Supply (Off = Tank)"), isOn: Binding(
                    get: { store.machineSettings.pipedWater },
                    set: { store.setWaterSupply(piped: $0) }
                ))
                .font(.system(size: 15 * fs))

                Divider()

                HStack {
                    Text(store.tr("拨杆控制逻辑", "Lever Logic"))
                        .font(.system(size: 15 * fs, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.machineSettings.leverPressure },
                        set: { store.setLeverMode(pressure: $0, flow: store.machineSettings.leverFlow) }
                    )) {
                        Text(store.tr("跟随", "Follow")).tag(true)
                        Text(store.tr("恒压", "Fixed")).tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }

                HStack {
                    Text(store.tr("拨杆萃取模式", "Lever Brew Mode"))
                        .font(.system(size: 15 * fs, weight: .medium))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.machineSettings.leverFlow },
                        set: { store.setLeverMode(pressure: store.machineSettings.leverPressure, flow: $0) }
                    )) {
                        Text(store.tr("变压", "Pressure")).tag(false)
                        Text(store.tr("变流", "Flow")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 12) {
                Text(store.tr("机身维护操作", "Maintenance"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)
                HStack(spacing: 12) {
                    Button {
                        confirmSleepNow = true
                    } label: {
                        Label(store.tr("让咖啡机立即休眠", "Enter Sleep Now"), systemImage: "moon.fill")
                            .font(.system(size: 14 * fs, weight: .bold))
                            .padding(.horizontal, 18)
                            .frame(minHeight: 48)
                            .background(tokens.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)

                    Button {
                        cupResetInput = ""
                        showCupResetSheet = true
                    } label: {
                        Label(store.tr("清零累计杯数", "Reset Cup Count"), systemImage: "arrow.counterclockwise")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 18)
                            .frame(minHeight: 48)
                            .background(tokens.paper)
                            .foregroundStyle(tokens.dangerStop)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func sleepSchedulePanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.tr("自动待机与保温", "Auto Standby"))
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Toggle(store.tr("启用每周睡眠计划", "Weekly Sleep Schedule"), isOn: Binding(
                        get: { store.machineSettings.sleepScheduleEnabled },
                        set: { store.setSleepScheduleEnabled($0) }
                    ))
                    .font(.system(size: 14 * fs))
                    .frame(minHeight: 48)
                }

                Picker(store.tr("无操作待机时长", "Standby Delay"), selection: Binding(
                    get: { store.machineSettings.standbyMinutes },
                    set: { store.setStandby(minutes: $0, temperatureC: store.machineSettings.standbyTemperatureC) }
                )) {
                    ForEach(standbyOptions, id: \.self) { m in
                        Text(m == 0 ? store.tr("不待机", "Off") : "\(m) min").tag(m)
                    }
                }
                .pickerStyle(.segmented)

                Stepper(store.tr("待机保温温度：\(store.machineSettings.standbyTemperatureC) °C", "Standby Temp: \(store.machineSettings.standbyTemperatureC) °C"),
                        value: Binding(
                            get: { store.machineSettings.standbyTemperatureC },
                            set: { store.setStandby(minutes: store.machineSettings.standbyMinutes, temperatureC: $0) }
                        ), in: 0...100, step: 5)
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.tr("7 天定时休眠与唤醒（周日–周六）", "7-Day Sleep & Wake Schedule"))
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Button(store.tr("一键套用到全周", "Apply to All 7 Days")) {
                        for idx in store.weeklySleepDays.indices {
                            store.weeklySleepDays[idx].enabled = true
                            store.weeklySleepDays[idx].sleepHour = batchSleepHour
                            store.weeklySleepDays[idx].sleepMinute = batchSleepMinute
                            store.weeklySleepDays[idx].wakeHour = batchWakeHour
                            store.weeklySleepDays[idx].wakeMinute = batchWakeMinute
                        }
                    }
                    .font(.system(size: 13 * fs, weight: .bold))
                    .foregroundStyle(tokens.accent)
                    .frame(minHeight: 48)
                }

                VStack(alignment: .leading, spacing: 10) {
                    DatePicker(store.tr("批量休眠", "Sleep Time"), selection: timeBinding(hour: $batchSleepHour, minute: $batchSleepMinute), displayedComponents: .hourAndMinute)
                    DatePicker(store.tr("批量唤醒", "Wake Time"), selection: timeBinding(hour: $batchWakeHour, minute: $batchWakeMinute), displayedComponents: .hourAndMinute)
                }
                .font(.system(size: 14 * fs))

                ForEach($store.weeklySleepDays) { $day in
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(day.dayName(store.isEn), isOn: $day.enabled)
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .frame(minHeight: 48)
                        if day.enabled {
                            DatePicker(store.tr("休眠", "Sleep"), selection: timeBinding(hour: $day.sleepHour, minute: $day.sleepMinute), displayedComponents: .hourAndMinute)
                            DatePicker(store.tr("唤醒", "Wake"), selection: timeBinding(hour: $day.wakeHour, minute: $day.wakeMinute), displayedComponents: .hourAndMinute)
                        }
                    }
                    .font(.system(size: 14 * fs))
                    .padding(12)
                    .background(tokens.paper)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Button {
                    store.saveWeeklySleepSchedule()
                } label: {
                    Text(store.tr("保存 7 天睡眠计划到咖啡机", "Write 7-Day Schedule to Machine"))
                        .font(.system(size: 15 * fs, weight: .bold))
                        .padding(.horizontal, 22)
                        .frame(minHeight: 48)
                        .background(tokens.accent)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func timeBinding(hour: Binding<Int>, minute: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: hour.wrappedValue, minute: minute.wrappedValue, second: 0, of: Date()) ?? Date()
            },
            set: { value in
                let time = Calendar.current.dateComponents([.hour, .minute], from: value)
                hour.wrappedValue = time.hour ?? 0
                minute.wrappedValue = time.minute ?? 0
            }
        )
    }

    private func backupAndRecoveryPanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.hasUnresolvedMachineWrite {
                VStack(alignment: .leading, spacing: 10) {
                    Label(store.tr("待人工核对的机器指令（不会自动重发）", "Unconfirmed Machine Writes"), systemImage: "exclamationmark.shield.fill")
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(.orange)
                    if store.controlRecoveryReadFailed {
                        Text(store.tr("操作记录未能正常读取或保存，原记录保留；新控制已暂停。", "Operation records could not be read or saved. Existing records are kept; new controls are blocked."))
                            .font(.system(size: 14 * fs))
                    }
                    if let shot = store.pendingShotIntent {
                        Text(store.tr("上次萃取的停水状态待核对 · \(shot.createdAt.formatted(date: .abbreviated, time: .shortened))", "Verify the previous shot stopped · \(shot.createdAt.formatted(date: .abbreviated, time: .shortened))"))
                            .font(.system(size: 14 * fs, weight: .semibold))
                        Text(store.tr("请连接原咖啡机，在机器旁确认已停水；不会自动恢复或重发萃取。", "Connect the original machine and physically verify water has stopped. Extraction is never resumed or resent automatically."))
                            .font(.system(size: 14 * fs))
                    }
                    ForEach(store.pendingMachineWrites) { item in
                        Text("• \(item.summary) — \(item.createdAt.formatted(date: .abbreviated, time: .standard))")
                            .font(.system(size: 14 * fs))
                            .foregroundStyle(tokens.ink)
                    }
                    Button {
                        store.acknowledgeUnknownWritesAfterHumanCheck()
                    } label: {
                        Text(store.tr("我已在机器旁核对实际状态，解除锁定", "I Verified Machine State — Unlock"))
                            .font(.system(size: 14 * fs, weight: .bold))
                            .padding(.horizontal, 18)
                            .frame(minHeight: 48)
                            .background(Color.orange)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tokens.stableSurface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.orange, lineWidth: 1.4))
            }

            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("完整备份、恢复与数据迁移", "Full Backup, Restore & Export"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)
                Text(store.tr("完整备份包含：自定义配方、首页 5 槽位绑定、本机萃取记录、咖啡豆库存流水及外观偏好（不含 API 密钥与蓝牙密码）。恢复前会自动留存一份恢复前快照，且在萃取中拒绝覆盖。",
                              "Backs up custom curves, quick slots, shot history, bean ledger, and appearance."))
                    .font(.system(size: 14 * fs))
                    .foregroundStyle(tokens.muted)

                HStack(spacing: 12) {
                    if let backupUrl = store.exportFullBackupURL() {
                        ShareLink(item: backupUrl) {
                            Label(store.tr("导出完整应用备份", "Export Full Backup"), systemImage: "square.and.arrow.up")
                                .font(.system(size: 14 * fs, weight: .bold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label(store.tr("从文件恢复备份 / 导入旧数据", "Restore Backup / Import JSON"), systemImage: "square.and.arrow.down")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .background(tokens.paper)
                            .foregroundStyle(tokens.ink)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if let zipUrl = store.exportHistoryZipURL() {
                        ShareLink(item: zipUrl) {
                            Label(store.tr("导出历史与库存 ZIP", "Export History ZIP"), systemImage: "doc.zipper")
                                .font(.system(size: 14 * fs, weight: .semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(tokens.paper)
                                .foregroundStyle(tokens.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func appearanceAudioPanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // Color Mode, Palette, Font Scale & Language
            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("深浅外观、主题色板、字号与语言", "Theme, Font Size & Language"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                HStack {
                    Text(store.tr("深浅模式", "Color Mode")).font(.system(size: 14 * fs, weight: .semibold))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.appearance.colorMode },
                        set: { store.appearance.colorMode = $0; store.persistState() }
                    )) {
                        ForEach(AppColorMode.allCases) { m in Text(m.title(store.isEn)).tag(m) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)
                }

                HStack {
                    Text(store.tr("应用内字号缩放", "App Font Size")).font(.system(size: 14 * fs, weight: .semibold))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.appearance.fontScale },
                        set: { store.appearance.fontScale = $0; store.persistState() }
                    )) {
                        ForEach(AppFontScale.allCases) { s in Text(s.label(store.isEn)).tag(s) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)
                }

                HStack {
                    Text(store.tr("界面语言", "Language")).font(.system(size: 14 * fs, weight: .semibold))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { store.appearance.language },
                        set: { store.appearance.language = $0; store.persistState() }
                    )) {
                        ForEach(AppLanguage.allCases) { lang in Text(lang.title).tag(lang) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 280)
                }

                Divider()

                Text(store.tr("主题配色", "Color Palette")).font(.system(size: 14 * fs, weight: .semibold))
                HStack(spacing: 14) {
                    ForEach(AppThemePalette.allCases) { palette in
                        let selected = store.appearance.palette == palette
                        Button {
                            store.appearance.palette = palette
                            store.persistState()
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(palette.accentColor).frame(width: 22, height: 22)
                                Text(palette.title(store.isEn))
                                    .font(.system(size: 14 * fs, weight: selected ? .bold : .medium))
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(selected ? palette.softSurfaceColor : tokens.paper)
                            .foregroundStyle(tokens.ink)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? palette.accentColor : tokens.line, lineWidth: selected ? 1.6 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            // Background Photo & Brew Completion Audio
            VStack(alignment: .leading, spacing: 14) {
                Text(store.tr("自定义背景与萃取完成提示音", "Custom Backdrop & Brew Audio"))
                    .font(.system(size: 17 * fs, weight: .bold))
                    .foregroundStyle(tokens.ink)

                HStack(spacing: 14) {
                    Picker(store.tr("背景样式", "Backdrop"), selection: Binding(
                        get: { store.appearance.background },
                        set: { store.appearance.background = $0; store.persistState() }
                    )) {
                        ForEach(BuiltInBackground.allCases) { bg in
                            Text(bg.title(store.isEn)).tag(bg)
                        }
                    }
                    .pickerStyle(.menu)

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(store.tr("选择相册图片", "Choose Photo"), systemImage: "photo")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(tokens.paper)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                    }
                    .onChange(of: selectedPhotoItem) { newItem in
                        guard let newItem else { return }
                        Task {
                            if let data = try? await newItem.loadTransferable(type: Data.self) {
                                store.saveCustomBackgroundImage(data: data)
                            }
                        }
                    }

                    if store.appearance.background != .none {
                        Button(store.tr("恢复纯色", "Reset")) {
                            store.appearance.background = .none
                            store.persistState()
                        }
                        .font(.system(size: 13 * fs, weight: .semibold))
                        .foregroundStyle(tokens.muted)
                    }
                }

                if store.appearance.background != .none {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.tr("背景遮罩浓度：\(Int(store.appearance.maskOpacity * 100))%（关键曲线与读数自动保持高对比衬底）", "Backdrop Mask: \(Int(store.appearance.maskOpacity * 100))%"))
                            .font(.system(size: 13 * fs))
                            .foregroundStyle(tokens.muted)
                        Slider(value: Binding(
                            get: { store.appearance.maskOpacity },
                            set: { store.appearance.maskOpacity = $0; store.persistState() }
                        ), in: 0.15...0.85)
                    }
                }

                Divider()

                Toggle(store.tr("萃取正常完成时播放语音/提示音", "Play Sound When Brew Completes"), isOn: Binding(
                    get: { store.appearance.brewSoundEnabled },
                    set: { store.appearance.brewSoundEnabled = $0; store.persistState() }
                ))
                .font(.system(size: 15 * fs, weight: .medium))

                HStack(spacing: 14) {
                    Picker(store.tr("提示音选择", "Sound Clip"), selection: Binding(
                        get: { store.appearance.brewSoundClipId },
                        set: { store.appearance.brewSoundClipId = $0; store.persistState() }
                    )) {
                        ForEach(BrewFeedbackAudioManager.clips, id: \.id) { clip in
                            Text(clip.label).tag(clip.id)
                        }
                    }
                    .pickerStyle(.menu)

                    Button {
                        BrewFeedbackAudioManager.shared.play(clipId: store.appearance.brewSoundClipId)
                    } label: {
                        Label(store.tr("试听音效", "Preview"), systemImage: "speaker.wave.2.fill")
                            .font(.system(size: 14 * fs, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .background(tokens.activeFill)
                            .foregroundStyle(tokens.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func deviceAndLogsPanel(tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.tr("蓝牙连接与固件兼容状态", "Bluetooth & Firmware Compatibility"))
                            .font(.system(size: 17 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        Text(store.firmwareStatusLabel)
                            .font(.system(size: 14 * fs, weight: .medium))
                            .foregroundStyle(tokens.accent)
                    }
                    Spacer()
                    Button {
                        store.showBleSheet = true
                    } label: {
                        Text(store.tr("打开蓝牙连接面板", "Bluetooth Devices"))
                            .font(.system(size: 14 * fs, weight: .bold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .background(tokens.accent)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }

                Toggle(store.tr("打开应用或意外断线后自动重连常用设备", "Auto-Reconnect Remembered Devices"), isOn: Binding(
                    get: { store.appearance.autoReconnectEnabled },
                    set: { store.appearance.autoReconnectEnabled = $0; store.persistState() }
                ))
                .font(.system(size: 14 * fs))

                Text(store.tr("协议说明：本版本采用最新 OpenHOYI 原生核心协议（支持固件 1.1.3 实机已核验协议，以及 1.1.4 / 1.1.5 / 1.1.6 新固件协议档案；若遇到更高未知固件将自动进入安全只读与急停保护，不盲发旧指令）。",
                              "Powered by latest OpenHOYI KMP protocol-core & device-session (FW 1.1.3–1.1.6 supported; unknown firmware enters safe read-only mode)."))
                    .font(.system(size: 13 * fs))
                    .foregroundStyle(tokens.muted)
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(store.tr("运行与通讯诊断日志", "Diagnostics Log"))
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Spacer()
                    if let logUrl = store.exportDiagnosticsURL() {
                        ShareLink(item: logUrl) {
                            Label(store.tr("导出日志", "Export"), systemImage: "square.and.arrow.up")
                                .font(.system(size: 13 * fs, weight: .semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 48)
                                .background(tokens.paper)
                                .foregroundStyle(tokens.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Button(store.tr("清空", "Clear")) {
                        store.diagnostics.removeAll()
                    }
                    .font(.system(size: 13 * fs, weight: .semibold))
                    .foregroundStyle(tokens.muted)
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(store.diagnostics.suffix(100).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 12 * fs, design: .monospaced))
                                .foregroundStyle(tokens.muted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
                .padding(12)
                .background(tokens.paper)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(18)
            .background(tokens.stableSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
        }
    }

    private func readbackTile(_ title: String, _ value: String, tokens: OhThemeTokens, fs: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12 * fs)).foregroundStyle(tokens.muted)
            Text(value)
                .font(.system(size: 15 * fs, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tokens.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tokens.stableSurface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tokens.line, lineWidth: 1))
    }
}
