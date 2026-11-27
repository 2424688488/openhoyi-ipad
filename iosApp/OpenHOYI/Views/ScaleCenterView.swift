import SwiftUI
import Charts

struct ScaleCenterView: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        let fs = store.fontScale
        let fresh = store.isScaleFresh || store.demoModeEnabled

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.tr("蓝牙电子秤工作中心", "Bluetooth Scale Center"))
                            .font(.system(size: 24 * fs, weight: .bold))
                            .foregroundStyle(tokens.ink)
                        Text(store.isScaleReady
                             ? store.tr("已连接协议：\(store.connectedScaleProtocol?.uppercased() ?? "BOOKOO")\(store.scaleBattery.map { " · 电量 \($0)%" } ?? "")",
                                        "Connected: \(store.connectedScaleProtocol?.uppercased() ?? "BOOKOO")")
                             : store.tr("未连接电子秤 · 支持目标液重自动停水与称粉读取", "Scale Offline"))
                            .font(.system(size: 14 * fs))
                            .foregroundStyle(tokens.muted)
                    }
                    Spacer()

                    if store.isScaleReady && !store.demoModeEnabled {
                        Button {
                            store.disconnectScale()
                        } label: {
                            Text(store.tr("断开电子秤", "Disconnect"))
                                .font(.system(size: 14 * fs, weight: .semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .background(tokens.stableSurface)
                                .foregroundStyle(tokens.dangerStop)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(tokens.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            store.showBleSheet = true
                        } label: {
                            Label(store.tr("扫描并连接电子秤", "Connect Scale"), systemImage: "dot.radiowaves.left.and.right")
                                .font(.system(size: 15 * fs, weight: .bold))
                                .padding(.horizontal, 18)
                                .frame(minHeight: 48)
                                .background(tokens.accent)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Big Graphical Weight & Flow Readouts + Tare Control
                HStack(spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(store.tr("实时重量", "Live Weight"))
                            .font(.system(size: 15 * fs, weight: .semibold))
                            .foregroundStyle(tokens.muted)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(fresh ? String(format: "%.2f", store.scaleWeightG) : "--")
                                .font(.system(size: 54 * fs, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(fresh ? tokens.ink : tokens.muted)
                            Text("g")
                                .font(.system(size: 22 * fs, weight: .bold))
                                .foregroundStyle(tokens.muted)
                        }
                        Text(tareStatusDescription)
                            .font(.system(size: 13 * fs, weight: .medium))
                            .foregroundStyle(store.tareStateName == "UNKNOWN" ? .orange : tokens.accent)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(tokens.line, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 8) {
                        Text(store.tr("实时流速与自动计时", "Live Flow & Timer"))
                            .font(.system(size: 15 * fs, weight: .semibold))
                            .foregroundStyle(tokens.muted)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(fresh ? String(format: "%.2f", store.scaleFlowGS) : "--")
                                .font(.system(size: 54 * fs, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(fresh ? tokens.plotBlue : tokens.muted)
                            Text("g/s")
                                .font(.system(size: 22 * fs, weight: .bold))
                                .foregroundStyle(tokens.muted)
                        }
                        Text(store.scaleAutoTimerText)
                            .font(.system(size: 13 * fs, weight: .medium))
                            .foregroundStyle(tokens.muted)
                    }
                    .padding(22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tokens.stableSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(tokens.line, lineWidth: 1))

                    VStack(spacing: 12) {
                        Button {
                            store.tareScale()
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.counterclockwise.circle.fill")
                                    .font(.system(size: 32 * fs))
                                Text(store.tr("去皮归零", "Tare Scale"))
                                    .font(.system(size: 17 * fs, weight: .bold))
                            }
                            .frame(width: 170, height: 124)
                            .background(store.isScaleReady && !store.isExtracting ? tokens.accent : tokens.muted.opacity(0.35))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                        .disabled(!store.isScaleReady || store.isExtracting)

                        Text(store.tr("萃取中禁止手动去皮", "Disabled during shot"))
                            .font(.system(size: 12 * fs))
                            .foregroundStyle(tokens.muted)
                    }
                }

                // Live 60s Weight Trend Chart
                VStack(alignment: .leading, spacing: 12) {
                    Text(store.tr("最近采样重量趋势", "Recent Weight Trend"))
                        .font(.system(size: 17 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)

                    Chart {
                        ForEach(Array(store.scaleWeightTrend.enumerated()), id: \.offset) { idx, item in
                            LineMark(
                                x: .value("点", idx),
                                y: .value("克", item.g)
                            )
                            .foregroundStyle(tokens.ring)
                            .lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }
                    .frame(height: 220)
                }
                .padding(18)
                .background(tokens.stableSurface)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(tokens.line, lineWidth: 1))

                // Supported Scale Protocols Card
                VStack(alignment: .leading, spacing: 10) {
                    Text(store.tr("支持的蓝牙电子秤协议（与 OpenHOYI 最新协议层一致）", "Supported BLE Scale Families"))
                        .font(.system(size: 16 * fs, weight: .bold))
                        .foregroundStyle(tokens.ink)
                    Text(store.tr("• BOOKOO Themis Mini / Ultra（支持称重、流速、电量、指令去皮与目标液重停水）\n• Felicita 蓝牙电子秤（支持称重、去皮与目标液重联动）\n• Acaia Lunar / Pearl / Pyxis 及兼容协议\n• DiFluid Microbalance / Microbalance Ti\n• Timemore 黑镜 Dot / Basic 3 Link 及只读广播型号",
                                  "Supports BOOKOO, Felicita, Acaia, DiFluid, and Timemore BLE scales."))
                        .font(.system(size: 14 * fs))
                        .lineSpacing(4)
                        .foregroundStyle(tokens.muted)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tokens.paper)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(tokens.line, lineWidth: 1))
            }
            .padding(24)
        }
    }

    private var tareStatusDescription: String {
        switch store.tareStateName {
        case "CONFIRMED":
            return store.tr("去皮已确认归零（误差 ≤ 0.50g）", "Zero confirmed")
        case "WRITING", "WAITING_ZERO":
            return store.tr("已发送去皮指令，等待秤读数归零...", "Waiting for zero reading...")
        case "UNKNOWN":
            return store.tr("上一次去皮未确认归零 · 启动萃取前必须重新去皮确认", "Unconfirmed tare — re-tare before brewing")
        default:
            return store.isScaleReady ? store.tr("称重稳定 · 点击右侧可随时去皮", "Ready to tare") : store.tr("请先连接蓝牙电子秤", "Connect scale first")
        }
    }
}
