import SwiftUI

/// Kept outside individual pages so navigation cannot hide the stop action.
struct BrewStopFooter: View {
    @EnvironmentObject var store: OpenHoyiStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let tokens = store.tokens(colorScheme: colorScheme)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                statusText(tokens: tokens)
                Spacer(minLength: 12)
                stopButton(tokens: tokens)
            }
            VStack(alignment: .leading, spacing: 8) {
                statusText(tokens: tokens)
                stopButton(tokens: tokens, expands: true)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(tokens.stableSurface)
        .overlay(alignment: .top) { Rectangle().fill(tokens.line).frame(height: 1) }
    }

    private func statusText(tokens: OhThemeTokens) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(store.extractionState == "OUTCOME_UNKNOWN" || (!store.isExtracting && store.pendingShotIntent != nil)
                 ? store.tr("停水状态未确认", "Stop Not Confirmed")
                 : store.tr("萃取进行中", "Extraction Running"))
                .font(.system(size: 15 * store.fontScale, weight: .bold))
            Text(store.recoveryStopRequiresLever
                 ? store.tr("请在咖啡机上使用拨杆停止，再核对状态", "Use the machine lever to stop, then verify the state")
                 : store.tr("萃取时请保持应用前台；切换应用内页面仍可停止", "Keep the app in the foreground while brewing; Stop remains available on every page"))
                .font(.system(size: 12 * store.fontScale))
                .foregroundStyle(tokens.muted)
        }
        .foregroundStyle(tokens.ink)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stopButton(tokens: OhThemeTokens, expands: Bool = false) -> some View {
        Button {
            if store.recoveryStopRequiresLever { store.openControlRecovery() } else { store.stopExtraction() }
        } label: {
            Label(store.recoveryStopRequiresLever ? store.tr("核对停水状态", "VERIFY STOP") : store.tr("立即停止萃取", "STOP EXTRACTION"), systemImage: store.recoveryStopRequiresLever ? "checkmark.shield" : "stop.fill")
                .font(.system(size: 18 * store.fontScale, weight: .bold))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 24)
                .frame(minHeight: 54)
                .frame(maxWidth: expands ? .infinity : nil)
                .foregroundStyle(.white)
                .background(tokens.dangerStop)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("global-stop-extraction")
    }
}
