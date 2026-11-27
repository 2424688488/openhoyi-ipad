import SwiftUI

struct MachineControlView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var confirmResetCups = false
    @State private var confirmSleepNow = false
    @State private var uniformSleepHour = 22
    @State private var uniformSleepMinute = 0
    @State private var uniformWakeHour = 7
    @State private var uniformWakeMinute = 30

    private let standbyOptions = [0, 15, 30, 60, 120]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("机器参数与睡眠计划").font(.title2.bold())
                    Spacer()
                    Text("固件：\(store.machineSettings.firmwareText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                // 2-Column Grid for 12.9" iPad Pro
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], spacing: 18) {
                    // Boiler & Temperature Card
                    VStack(alignment: .leading, spacing: 14) {
                        Text("锅炉与温度控制").font(.headline)
                        Toggle("冲煮锅炉加热", isOn: Binding(
                            get: { store.machineSettings.brewHeating },
                            set: { store.setBrewHeating($0) }
                        ))
                        Stepper("冲煮目标温度：\(store.machineSettings.brewTemperatureC) °C", value: Binding(
                            get: { store.machineSettings.brewTemperatureC },
                            set: { store.setBrewTemperature($0) }
                        ), in: 75...105)
                        Stepper("冲煮温度补偿：\(store.machineSettings.brewCompensationC) °C", value: Binding(
                            get: { store.machineSettings.brewCompensationC },
                            set: { store.setBrewCompensation($0) }
                        ), in: 0...5)
                        Divider()
                        Toggle("蒸汽锅炉加热", isOn: Binding(
                            get: { store.machineSettings.steamHeating },
                            set: { store.setSteamHeating($0) }
                        ))
                        Stepper("蒸汽目标温度：\(store.machineSettings.steamTemperatureC) °C", value: Binding(
                            get: { store.machineSettings.steamTemperatureC },
                            set: { store.setSteamTemperature($0) }
                        ), in: 110...145)
                    }
                    .padding(18)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Hardware Mode & Maintenance Card
                    VStack(alignment: .leading, spacing: 14) {
                        Text("运行模式与硬件开关").font(.headline)
                        Toggle("照明灯", isOn: Binding(
                            get: { store.machineSettings.lightOn },
                            set: { store.setLight($0) }
                        ))
                        Toggle("工作室模式（关闭为家用模式）", isOn: Binding(
                            get: { store.machineSettings.studioMode },
                            set: { store.setRunMode(studio: $0) }
                        ))
                        Toggle("外接上下水（关闭为内置水箱）", isOn: Binding(
                            get: { store.machineSettings.pipedWater },
                            set: { store.setWaterSupply(piped: $0) }
                        ))
                        HStack {
                            Text("拨杆模式")
                            Spacer()
                            Toggle("压力跟随", isOn: Binding(
                                get: { store.machineSettings.leverPressure },
                                set: { store.setLeverMode(pressure: $0, flow: store.machineSettings.leverFlow) }
                            )).labelsHidden()
                            Text("压力").font(.caption)
                            Toggle("变流", isOn: Binding(
                                get: { store.machineSettings.leverFlow },
                                set: { store.setLeverMode(pressure: store.machineSettings.leverPressure, flow: $0) }
                            )).labelsHidden()
                            Text("变流").font(.caption)
                        }
                        Divider()
                        HStack {
                            Text("累计杯数：\(store.machineSettings.cupCount) 杯").font(.subheadline.bold())
                            Spacer()
                            Button("清零杯数", role: .destructive) { confirmResetCups = true }
                                .buttonStyle(.bordered)
                            Button("立即休眠") { confirmSleepNow = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(18)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                // Standby & 7-Day Weekly Sleep Schedule Card
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("待机与 7 天睡眠计划").font(.headline)
                        Spacer()
                        Toggle("启用睡眠计划", isOn: Binding(
                            get: { store.machineSettings.sleepScheduleEnabled },
                            set: { store.setSleepScheduleEnabled($0) }
                        ))
                        .fixedSize()
                    }

                    HStack(spacing: 24) {
                        Picker("待机延迟", selection: Binding(
                            get: { store.machineSettings.standbyMinutes },
                            set: { store.setStandby(minutes: $0, temperatureC: store.machineSettings.standbyTemperatureC) }
                        )) {
                            ForEach(standbyOptions, id: \.self) { m in
                                Text(m == 0 ? "关闭" : "\(m) 分钟").tag(m)
                            }
                        }
                        .pickerStyle(.segmented)

                        Stepper("待机保温：\(store.machineSettings.standbyTemperatureC) °C", value: Binding(
                            get: { store.machineSettings.standbyTemperatureC },
                            set: { store.setStandby(minutes: store.machineSettings.standbyMinutes, temperatureC: $0) }
                        ), in: 0...100, step: 5)
                    }

                    Divider()

                    HStack {
                        Text("统一批量设置：").font(.subheadline.bold())
                        Stepper("休眠 \(String(format: "%02d:%02d", uniformSleepHour, uniformSleepMinute))", value: $uniformSleepHour, in: 0...23)
                        Stepper("唤醒 \(String(format: "%02d:%02d", uniformWakeHour, uniformWakeMinute))", value: $uniformWakeHour, in: 0...23)
                        Button("应用到全部 7 天") {
                            for i in store.weeklySleepDays.indices {
                                store.weeklySleepDays[i].enabled = true
                                store.weeklySleepDays[i].sleepHour = uniformSleepHour
                                store.weeklySleepDays[i].sleepMinute = uniformSleepMinute
                                store.weeklySleepDays[i].wakeHour = uniformWakeHour
                                store.weeklySleepDays[i].wakeMinute = uniformWakeMinute
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach($store.weeklySleepDays) { $day in
                            HStack {
                                Toggle(day.dayName, isOn: $day.enabled).frame(width: 90)
                                Stepper("睡 \(String(format: "%02d:00", day.sleepHour))", value: $day.sleepHour, in: 0...23)
                                Stepper("醒 \(String(format: "%02d:30", day.wakeHour))", value: $day.wakeHour, in: 0...23)
                            }
                            .font(.caption)
                            .padding(10)
                            .background(.thinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    Button("写入 7 天睡眠计划到机器") {
                        store.saveWeeklySleepSchedule()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.isCoffeeReady)
                }
                .padding(18)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding(20)
            .disabled(!store.isCoffeeReady)
        }
        .alert("确认清零累计杯数？", isPresented: $confirmResetCups) {
            Button("取消", role: .cancel) {}
            Button("确认清零", role: .destructive) { store.resetCupCount() }
        } message: {
            Text("该操作将向 HOYI 咖啡机发送 0x0A 维护清零指令。")
        }
        .alert("确认让咖啡机立即休眠？", isPresented: $confirmSleepNow) {
            Button("取消", role: .cancel) {}
            Button("立即休眠") { store.enterSleepNow() }
        }
    }
}
