import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case workbench = "萃取工作台"
    case curves = "曲线配方库"
    case beans = "豆子库存"
    case machine = "机器控制"
    case history = "萃取历史"
    case ai = "HOYI.AI"
    case settings = "外观与设置"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .workbench: return "gauge.with.dots.needle.67percent"
        case .curves: return "waveform.path.ecg"
        case .beans: return "shippingbox"
        case .machine: return "slider.horizontal.3"
        case .history: return "clock.arrow.circlepath"
        case .ai: return "sparkles"
        case .settings: return "paintbrush"
        }
    }
}

struct MainSplitView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @State private var selection: SidebarSection? = .workbench
    @State private var showBleSheet = false

    var body: some View {
        ZStack {
            CustomAppBackgroundLayer()
                .ignoresSafeArea()

            NavigationSplitView {
                List(SidebarSection.allCases, selection: $selection) { section in
                    Label(section.rawValue, systemImage: section.icon)
                        .font(.headline)
                        .padding(.vertical, 6)
                        .tag(section)
                }
                .navigationTitle("OpenHOYI")
                .listStyle(.sidebar)
                .safeAreaInset(edge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Divider()
                        HStack {
                            Circle()
                                .fill(store.isCoffeeReady ? Color.green : Color.orange)
                                .frame(width: 9, height: 9)
                            Text("咖啡机: \(store.coffeeState)")
                                .font(.caption)
                                .lineLimit(1)
                        }
                        HStack {
                            Circle()
                                .fill(store.isScaleReady ? Color.green : Color.secondary)
                                .frame(width: 9, height: 9)
                            Text("电子秤: \(store.scaleState)")
                                .font(.caption)
                                .lineLimit(1)
                        }
                        Button {
                            showBleSheet = true
                        } label: {
                            Label("连接蓝牙设备", systemImage: "dot.radiowaves.left.and.right")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                    }
                    .padding()
                    .background(.ultraThinMaterial)
                }
            } detail: {
                VStack(spacing: 0) {
                    TopTelemetryStatusBar(showBleSheet: $showBleSheet)
                    if let banner = store.lastBannerMessage {
                        HStack {
                            Image(systemName: "info.circle.fill")
                            Text(banner).font(.subheadline)
                            Spacer()
                            Button("关闭") { store.lastBannerMessage = nil }
                                .font(.caption.bold())
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(store.appearance.palette.accentColor.opacity(0.18))
                    }
                    Group {
                        switch selection ?? .workbench {
                        case .workbench: BrewWorkbenchView()
                        case .curves: CurveLibraryView()
                        case .beans: BeanInventoryView()
                        case .machine: MachineControlView()
                        case .history: HistoryView()
                        case .ai: AiAssistantView()
                        case .settings: SettingsAppearanceView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color.clear)
            }
            .navigationSplitViewStyle(.balanced)
        }
        .sheet(isPresented: $showBleSheet) {
            BleConnectionSheet()
                .environmentObject(store)
                .onAppear { store.activateBluetoothIfNeeded() }
        }
    }
}

struct CustomAppBackgroundLayer: View {
    @EnvironmentObject var store: OpenHoyiStore

    var body: some View {
        switch store.appearance.background {
        case .none:
            Color(uiColor: .systemGroupedBackground)
        case .customPhoto:
            if let img = store.loadCustomBackgroundImage() {
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                    Color.black.opacity(store.appearance.maskOpacity)
                }
            } else {
                Color(uiColor: .systemGroupedBackground)
            }
        default:
            ZStack {
                LinearGradient(
                    colors: store.appearance.background.gradientColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Color.black.opacity(store.appearance.maskOpacity * 0.45)
            }
        }
    }
}

struct TopTelemetryStatusBar: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Binding var showBleSheet: Bool

    var body: some View {
        HStack(spacing: 16) {
            Button { showBleSheet = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cup.and.saucer.fill")
                    Text(store.isCoffeeReady ? "HOYI \(store.machineSettings.firmwareText)" : "未连接咖啡机")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(store.isCoffeeReady ? Color.green.opacity(0.18) : Color.secondary.opacity(0.15))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button { showBleSheet = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "scalemass.fill")
                    Text(store.isScaleReady ? "\(String(format: "%.1f", store.scaleWeightG)) g" : "未连接电子秤")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                    if let bat = store.scaleBattery {
                        Text("\(bat)%").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(store.isScaleReady ? Color.blue.opacity(0.18) : Color.secondary.opacity(0.15))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 18) {
                Label("\(String(format: "%.1f", store.brewTempC))°C", systemImage: "thermometer.medium")
                    .font(.subheadline.monospacedDigit())
                Label("\(String(format: "%.1f", store.brewPressureBar)) bar", systemImage: "gauge.medium")
                    .font(.subheadline.monospacedDigit())
                Button("去皮") { store.tareScale() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!store.isScaleReady)
                Toggle("演示", isOn: Binding(
                    get: { store.demoModeEnabled },
                    set: { store.toggleDemoMode($0) }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                Text("演示").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }
}

struct BleConnectionSheet: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack {
                    Text("蓝牙状态：\(store.bluetoothStateText)")
                        .font(.headline)
                    Spacer()
                    if store.isScanning {
                        ProgressView().padding(.trailing, 6)
                        Button("停止扫描") { store.stopScan() }
                            .buttonStyle(.bordered)
                    } else {
                        Button("扫描设备") { store.startScan() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.horizontal)

                HStack {
                    Text("HOYI 6 位设备密码")
                        .font(.subheadline)
                    TextField("6 位数字密码", text: $store.coffeePassword)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.numberPad)
                        .frame(width: 160)
                    Spacer()
                    if store.coffeeState != "DISCONNECTED" {
                        Button("断开咖啡机", role: .destructive) { store.disconnectCoffee() }
                            .buttonStyle(.bordered)
                    }
                    if store.scaleState != "DISCONNECTED" {
                        Button("断开电子秤", role: .destructive) { store.disconnectScale() }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal)

                List {
                    if store.discoveredDevices.isEmpty {
                        Text("点击「扫描设备」搜索附近的 HOYI 咖啡机或 Bookoo / Felicita / Acaia / DiFluid / Timemore 电子秤。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.discoveredDevices) { dev in
                            HStack {
                                Image(systemName: dev.isCoffeeMachine ? "cup.and.saucer.fill" : "scalemass.fill")
                                    .foregroundStyle(dev.isCoffeeMachine ? .orange : .blue)
                                VStack(alignment: .leading) {
                                    Text(dev.name).font(.headline)
                                    Text(dev.isCoffeeMachine ? "HOYI 咖啡机 · RSSI \(dev.rssi)" : "电子秤 (\(dev.scaleProtocolId ?? "bookoo")) · RSSI \(dev.rssi)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("连接") {
                                    if dev.isCoffeeMachine {
                                        store.connectCoffee(device: dev)
                                    } else {
                                        store.connectScale(device: dev)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
            }
            .padding(.top)
            .navigationTitle("BLE 蓝牙设备管理")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 460)
    }
}
