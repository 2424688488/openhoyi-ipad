import SwiftUI

struct MainSplitView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var stageWidth: CGFloat = 1000
    private var compact: Bool { stageWidth < 700 }

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale

        ZStack {
            CustomAppBackgroundLayer(tokens: tokens)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                // Fixed Left Graphical Navigation Rail (Matches 10-横屏首页 & 拨杆设置-展开)
                VStack(spacing: 0) {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(NavTab.allCases) { tab in
                                let active = store.selectedTab == tab
                                Button {
                                    if store.selectedTab != tab {
                                        BrewFeedbackAudioManager.shared.stop()
                                        store.selectedTab = tab
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: tab.systemIcon)
                                            .font(.system(size: 17 * fs, weight: .medium))
                                            .frame(width: 22)
                                        if !compact {
                                            Text(tab.title(store.isEn))
                                                .font(.system(size: 16 * fs, weight: active ? .bold : .medium))
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.85)
                                            Spacer(minLength: 0)
                                        }
                                        if tab == .extract && store.isExtracting {
                                            Circle()
                                                .fill(Color.red)
                                                .frame(width: 8, height: 8)
                                        }
                                    }
                                    .padding(.horizontal, compact ? 0 : 12)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .accessibilityLabel(tab.title(store.isEn))
                                    .background(active ? tokens.activeFill : Color.clear)
                                    .foregroundStyle(active ? tokens.accent : tokens.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 14)
                        .padding(.horizontal, 10)
                    }

                    Spacer(minLength: 8)

                    // Bottom-Left Dual Device Status Cards (Matches 10-横屏首页)
                    VStack(spacing: 8) {
                        Rectangle().fill(tokens.line).frame(height: 1)

                        if compact {
                            compactDeviceButtons(tokens: tokens)
                        } else {
                        // Coffee Machine Card
                        VStack(spacing: 5) {
                            Text(store.tr("咖啡机", "Machine"))
                                .font(.system(size: 14 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(store.isCoffeeReady ? tokens.ring : tokens.muted)
                                    .frame(width: 7, height: 7)
                                Text(store.isCoffeeReady ? store.tr("已连接", "Connected") : store.tr("未连接", "Offline"))
                                    .font(.system(size: 12 * fs, weight: .medium))
                                    .foregroundStyle(store.isCoffeeReady ? tokens.accent : tokens.muted)
                                    .lineLimit(1)
                            }
                            Button {
                                if store.isCoffeeReady && !store.demoModeEnabled {
                                    store.selectedTab = .settings
                                } else {
                                    store.showBleSheet = true
                                }
                            } label: {
                                Text(store.isCoffeeReady ? store.tr("设备状态", "Status") : store.tr("连接", "Connect"))
                                    .font(.system(size: 13 * fs, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(tokens.stableSurface)
                                    .foregroundStyle(tokens.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(tokens.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(tokens.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        // Scale Card
                        VStack(spacing: 5) {
                            Text(store.tr("电子秤", "Scale"))
                                .font(.system(size: 14 * fs, weight: .bold))
                                .foregroundStyle(tokens.ink)
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(store.isScaleReady ? tokens.ring : tokens.muted)
                                    .frame(width: 7, height: 7)
                                Text(store.isScaleReady ? (store.isScaleFresh ? String(format: "%.1f g", store.scaleWeightG) : store.tr("已连接", "Ready")) : store.tr("未连接", "Offline"))
                                    .font(.system(size: 12 * fs, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(store.isScaleReady ? tokens.accent : tokens.muted)
                                    .lineLimit(1)
                            }
                            Button {
                                if store.isScaleReady && !store.demoModeEnabled {
                                    store.disconnectScale()
                                } else {
                                    store.showBleSheet = true
                                }
                            } label: {
                                Text(store.isScaleReady && !store.demoModeEnabled ? store.tr("断开", "Disconnect") : store.tr("连接", "Connect"))
                                    .font(.system(size: 13 * fs, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(tokens.stableSurface)
                                    .foregroundStyle(tokens.ink)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(tokens.line, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(tokens.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
                .frame(width: compact ? 76 : 156)
                .background(tokens.paper)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(tokens.line).frame(width: 1)
                }

                // Right Main Stage
                VStack(spacing: 0) {
                    if let banner = store.lastBannerMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(tokens.accent)
                            Text(banner)
                                .font(.system(size: 14 * fs, weight: .medium))
                                .foregroundStyle(tokens.ink)
                            Spacer()
                            Button(store.tr("知道了", "OK")) {
                                store.lastBannerMessage = nil
                            }
                            .font(.system(size: 13 * fs, weight: .bold))
                            .foregroundStyle(tokens.accent)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 48)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(tokens.activeFill)
                    }

                    Group {
                        switch store.selectedTab {
                        case .home: HomeGraphicalDashboardView()
                        case .extract: BrewWorkbenchView()
                        case .curves: CurveLibraryView()
                        case .history: HistoryView()
                        case .beans: BeanInventoryView()
                        case .scale: ScaleCenterView()
                        case .ai: AiAssistantView()
                        case .settings: SettingsAppearanceView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(GeometryReader { g in
            Color.clear
                .onAppear { stageWidth = g.size.width }
                .onChange(of: g.size.width) { stageWidth = $0 }
        })
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.isExtracting || store.extractionState == "OUTCOME_UNKNOWN" || store.pendingShotIntent != nil {
                BrewStopFooter()
            }
        }
        .sheet(isPresented: $store.showBleSheet) {
            BleConnectionSheet()
                .environmentObject(store)
                .onAppear { store.activateBluetoothIfNeeded() }
        }
    }
}

extension MainSplitView {
    @ViewBuilder
    func compactDeviceButtons(tokens: OhThemeTokens) -> some View {
        VStack(spacing: 8) {
            Button {
                if store.isCoffeeReady && !store.demoModeEnabled { store.selectedTab = .settings } else { store.showBleSheet = true }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "cup.and.saucer.fill").font(.system(size: 20)).foregroundStyle(store.isCoffeeReady ? tokens.accent : tokens.muted)
                        .frame(maxWidth: .infinity, minHeight: 48)
                    Circle().fill(store.isCoffeeReady ? tokens.ring : tokens.muted).frame(width: 8, height: 8).padding(6)
                }
                .background(tokens.panel).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.tr("咖啡机", "Machine"))
            Button {
                if store.isScaleReady && !store.demoModeEnabled { store.selectedTab = .scale } else { store.showBleSheet = true }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "scalemass.fill").font(.system(size: 20)).foregroundStyle(store.isScaleReady ? tokens.accent : tokens.muted)
                        .frame(maxWidth: .infinity, minHeight: 48)
                    Circle().fill(store.isScaleReady ? tokens.ring : tokens.muted).frame(width: 8, height: 8).padding(6)
                }
                .background(tokens.panel).clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.tr("电子秤", "Scale"))
        }
    }
}

struct CustomAppBackgroundLayer: View {
    @EnvironmentObject var store: OpenHoyiStore
    let tokens: OhThemeTokens

    var body: some View {
        switch store.appearance.background {
        case .none:
            tokens.page
        case .customPhoto:
            if let img = store.loadCustomBackgroundImage() {
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                    Color.black.opacity(store.appearance.maskOpacity)
                }
            } else {
                tokens.page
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

struct BleConnectionSheet: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let narrow = geometry.size.width < 620
                VStack(spacing: 12) {
                    if narrow {
                        VStack(alignment: .leading, spacing: 8) {
                            connectionStatus
                            scanControls
                        }
                    } else {
                        HStack(spacing: 16) {
                            connectionStatus
                            Spacer(minLength: 8)
                            scanControls
                        }
                    }

                    if narrow {
                        VStack(alignment: .leading, spacing: 10) {
                            passwordInput
                            reconnectControls
                        }
                    } else {
                        HStack(spacing: 16) {
                            passwordInput
                            reconnectControls
                        }
                    }

                    List {
                        if store.discoveredDevices.isEmpty {
                            Text(store.tr("点击「扫描设备」搜索附近的咖啡机与电子秤。请先断开其他 App 与设备的连接。", "Tap Scan to find nearby machines and scales. Disconnect other apps first."))
                                .font(.system(size: 15 * store.fontScale))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(store.discoveredDevices) { device in
                                deviceRow(device, narrow: narrow)
                            }
                        }
                    }
                    .listStyle(.plain)
                }
                .padding(.horizontal, narrow ? 16 : 24)
                .padding(.top, 12)
            }
            .navigationTitle(store.tr("连接咖啡机与电子秤", "Connect Devices"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(store.tr("关闭", "Close")) { dismiss() }
                }
            }
        }
    }

    private var connectionStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(store.tr("蓝牙：\(store.bluetoothStateText)", "Bluetooth: \(store.bluetoothStateText)"))
                .font(.system(size: 17 * store.fontScale, weight: .semibold))
            Text(store.tr("咖啡机：\(store.firmwareStatusLabel)", "Machine: \(store.firmwareStatusLabel)"))
                .font(.system(size: 13 * store.fontScale))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scanControls: some View {
        HStack(spacing: 12) {
            Toggle(store.tr("演示预览", "Demo"), isOn: Binding(
                get: { store.demoModeEnabled },
                set: { store.toggleDemoMode($0) }
            ))
            .font(.system(size: 14 * store.fontScale))
            .fixedSize()
            Spacer(minLength: 0)
            if store.isScanning { ProgressView() }
            Button(store.isScanning ? store.tr("停止扫描", "Stop") : store.tr("扫描设备", "Scan")) {
                if store.isScanning { store.stopScan() } else { store.startScan() }
            }
            .font(.system(size: 15 * store.fontScale, weight: .semibold))
            .frame(minHeight: 48)
            .buttonStyle(.borderedProminent)
        }
    }

    private var passwordInput: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(store.tr("咖啡机连接密码（6 位数字）", "Machine Password (6 digits)"))
                .font(.system(size: 14 * store.fontScale, weight: .medium))
            SecureField(store.tr("输入连接密码", "Enter password"), text: Binding(
                get: { store.coffeePassword },
                set: { store.coffeePassword = String($0.filter(\.isNumber).prefix(6)); store.persistState() }
            ))
            .font(.system(size: 16 * store.fontScale))
            .textFieldStyle(.roundedBorder)
            .keyboardType(.numberPad)
            .frame(minHeight: 48)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reconnectControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(store.tr("自动重连", "Auto Reconnect"), isOn: Binding(
                get: { store.appearance.autoReconnectEnabled },
                set: { store.appearance.autoReconnectEnabled = $0; store.persistState() }
            ))
            .font(.system(size: 14 * store.fontScale))
            .frame(minHeight: 48)
            if store.coffeeState != "DISCONNECTED" && !store.demoModeEnabled {
                Button(store.tr("断开咖啡机", "Disconnect Machine"), role: .destructive) { store.disconnectCoffee() }
                    .font(.system(size: 14 * store.fontScale))
                    .frame(minHeight: 48)
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deviceRow(_ device: DiscoveredBleDevice, narrow: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.isCoffeeMachine ? "cup.and.saucer.fill" : "scalemass.fill")
                .foregroundStyle(device.isCoffeeMachine ? .orange : .blue)
            VStack(alignment: .leading, spacing: 3) {
                Text(device.name).font(.system(size: 16 * store.fontScale, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.tr("信号 \(device.rssi) dBm", "Signal \(device.rssi) dBm"))
                    .font(.system(size: 12 * store.fontScale)).foregroundStyle(.secondary)
                if narrow { connectButton(device) }
            }
            Spacer(minLength: 0)
            if !narrow { connectButton(device) }
        }
        .padding(.vertical, 6)
    }

    private func connectButton(_ device: DiscoveredBleDevice) -> some View {
        Button(store.tr("连接", "Connect")) {
            if device.isCoffeeMachine { store.connectCoffee(device: device) }
            else { store.connectScale(device: device) }
        }
        .font(.system(size: 15 * store.fontScale, weight: .semibold))
        .frame(minHeight: 48)
        .buttonStyle(.borderedProminent)
    }
}
