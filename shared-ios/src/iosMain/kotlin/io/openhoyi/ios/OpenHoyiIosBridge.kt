@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlinx.cinterop.BetaInteropApi::class)

package io.openhoyi.ios

import io.openhoyi.protocol.*
import io.openhoyi.session.*
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.Foundation.NSProcessInfo
import platform.Foundation.NSUserDefaults
import platform.Foundation.create
import platform.posix.memcpy

/** Swift-friendly command result avoiding KotlinBoolean boxing in closures. */
data class IosCommandResult(
    val success: Boolean,
    val message: String,
)

/** Swift-friendly characteristic descriptor mirroring io.openhoyi.session.CharacteristicInfo. */
data class IosCharacteristicInfo(
    val serviceUuid: String,
    val characteristicUuid: String,
    val write: Boolean,
    val writeWithoutResponse: Boolean,
    val notify: Boolean,
    val indicate: Boolean,
)

/** Implemented in Swift by CoreBluetoothGattDriver (one per role: coffee / scale). */
interface IosGattTransport {
    fun executeConnect(generation: Long, token: Long, address: String): Boolean
    fun executeDiscover(generation: Long, token: Long): Boolean
    fun executeSubscribe(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        indication: Boolean,
    ): Boolean

    fun executeWrite(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        data: NSData,
        withResponse: Boolean,
    ): Boolean

    fun close(generation: Long)
}

/** Implemented in Swift to receive live protocol, ExtractionController, tare, preheat, and passive shot events. */
interface IosBridgeListener {
    fun onCoffeeStateChanged(stateName: String, firmware: String?, failureReason: String?)
    fun onScaleStateChanged(stateName: String, protocolId: String?)
    fun onSettings(settings: Settings)
    fun onIdleTelemetry(telemetry: IdleTelemetry)
    fun onExtractionTelemetry(telemetry: ExtractionTelemetry)
    fun onWeeklySleepSchedule(schedule: WeeklySleepSchedule)
    fun onScaleObservation(observation: ScaleObservation)
    fun onExtractionStateChanged(
        stateName: String,
        stopReason: String?,
        baselineHundredthsGram: Int,
        hasBaseline: Boolean,
        outcomeUnknown: Boolean,
    )
    fun onPassiveShotEvent(eventName: String, telemetry: ExtractionTelemetry?)
    fun onTareStateChanged(stateName: String)
    fun onPreheatStateChanged(stateName: String, targetC: Int)
    fun onDiagnostic(message: String)
}

object IosByteCodec {
    fun toByteArray(data: NSData): ByteArray {
        val len = data.length.toInt()
        if (len == 0) return ByteArray(0)
        val out = ByteArray(len)
        out.usePinned { pinned ->
            memcpy(pinned.addressOf(0), data.bytes, data.length)
        }
        return out
    }

    fun toNSData(bytes: ByteArray): NSData {
        if (bytes.isEmpty()) return NSData()
        return bytes.usePinned { pinned ->
            NSData.create(bytes = pinned.addressOf(0), length = bytes.size.toULong())
        }
    }

    fun encodeStartHex(parameters: StartParameters): String? =
        runCatching { CoffeeCommands.start(parameters).frame.hex() }.getOrNull()
}

object IosScaleClassifier {
    fun discoveryName(deviceName: String?, localName: String?): String {
        fun supported(name: String?): Boolean =
            name != null && (name.contains("HOYI", ignoreCase = true) || protocolId(name) != null)
        return when {
            supported(localName) -> localName!!
            supported(deviceName) -> deviceName!!
            !localName.isNullOrBlank() -> localName
            else -> deviceName.orEmpty()
        }
    }

    fun isCoffeeMachine(name: String): Boolean = name.contains("HOYI", ignoreCase = true)

    fun isCoffeeServiceUuid(uuid128Lower: String): Boolean =
        uuid128Lower.equals(KnownGatt.coffeeWrite.service, ignoreCase = true)

    fun protocolIdForServiceUuid(uuid128Lower: String): String? = when (uuid128Lower.lowercase()) {
        KnownGatt.bookooWrite.service -> BookooScaleProtocolAdapter.id
        else -> null
    }

    fun protocolId(name: String): String? {
        val normalized = name.lowercase().replace(Regex("[-_\\s]+"), " ").trim()
        return when {
            name.contains("BOOKOO", ignoreCase = true) -> BookooScaleProtocolAdapter.id
            name.contains("ULTRA", ignoreCase = true) -> BookooUltraLegacyScaleProtocolAdapter.id
            name.contains("FELICITA", ignoreCase = true) -> FelicitaScaleProtocolAdapter.id
            listOf("PEARL", "LUNAR", "PYXIS").any { name.contains(it, ignoreCase = true) } ->
                AcaiaPearlScaleProtocolAdapter.id
            listOf("PROCHBT", "ACAIA").any { name.contains(it, ignoreCase = true) } ->
                AcaiaLegacyScaleProtocolAdapter.id
            name.contains("Mb Ti", ignoreCase = true) -> DiFluidTiScaleProtocolAdapter.id
            name.contains("Microbalance", ignoreCase = true) || name.contains("difluid", ignoreCase = true) ->
                DiFluidScaleProtocolAdapter.id
            Regex("(?:timemore )?(?:dot|tes017)(?: [a-z0-9]+)?").matches(normalized) ->
                TimemoreDotScaleProtocolAdapter.id
            Regex("(?:timemore )?(?:basic ?3 link|tes016)(?: [a-z0-9]+)?").matches(normalized) ->
                TimemoreBasicLinkScaleProtocolAdapter.id
            normalized == "timemore scale" -> TimemoreLegacyReadOnlyScaleProtocolAdapter.id
            else -> null
        }
    }

    fun supportedScaleIds(): List<String> =
        (ScaleProtocolRegistry.connectable + ScaleProtocolRegistry.readOnlyCandidates).map { it.id }
}

private class TransportAdapter(private val transport: IosGattTransport) : GattDriver {
    override fun execute(generation: Long, token: Long, operation: GattOperation): Boolean = when (operation) {
        is GattOperation.Connect -> transport.executeConnect(generation, token, operation.address)
        GattOperation.Discover -> transport.executeDiscover(generation, token)
        is GattOperation.Subscribe -> transport.executeSubscribe(
            generation,
            token,
            operation.endpoint.service,
            operation.endpoint.characteristic,
            operation.indication,
        )
        is GattOperation.Write -> transport.executeWrite(
            generation,
            token,
            operation.endpoint.service,
            operation.endpoint.characteristic,
            IosByteCodec.toNSData(operation.bytes),
            operation.withResponse,
        )
    }

    override fun close(generation: Long) = transport.close(generation)
}

private class UserDefaultsTareStorage : StandaloneTare.Storage {
    private val key = "openhoyi.ios.standaloneTarePending"
    override fun read(): Boolean = NSUserDefaults.standardUserDefaults.boolForKey(key)
    override fun write(pending: Boolean): Boolean {
        NSUserDefaults.standardUserDefaults.setBool(pending, forKey = key)
        return true
    }
}

private class DynamicIosScaleControl(
    private val current: () -> ScaleControl?,
    private val tareUnresolved: () -> Boolean,
) : ScaleControl {
    override val ready: Boolean get() = current()?.ready == true
    override val startAllowed: Boolean get() = !tareUnresolved()
    override val capabilities: ScaleCapabilities
        get() = current()?.capabilities ?: ScaleCapabilities(weight = false)

    override fun tare(beforeDispatch: () -> Boolean, done: (OperationResult) -> Unit) {
        val delegate = current()
        if (delegate == null) {
            done(OperationResult.Failed("电子秤未连接"))
            return
        }
        delegate.tare(beforeDispatch, done)
    }
}

/**
 * Full upstream OpenHOYI KMP session & extraction coordinator for iPadOS:
 * - DeviceSession (COFFEE + Scale) with CoffeeFirmwareProfiles (1.1.3..1.1.6)
 * - ExtractionController + CoffeeSessionControl + ScaleSessionControl + StandaloneTare
 * - PassiveShotDetector (machine manual lever extraction)
 * - BrewPreparation (studio temperature wait / cancel)
 */
class IosDeviceBridge(
    coffeeTransport: IosGattTransport,
    private val scaleTransport: IosGattTransport,
    private val listener: IosBridgeListener,
    legacyVerifiedStartFrames: Set<String> = emptySet(),
    persistTareState: Boolean = true,
    clockOverrideMs: (() -> Long)? = null,
) {
    private val monotonicMs: () -> Long = clockOverrideMs ?: {
        (NSProcessInfo.processInfo.systemUptime * 1000.0).toLong()
    }

    private var sleepPartFirst: SleepPart? = null
    private var sleepPartSecond: SleepPart? = null
    var latestWeeklySchedule: WeeklySleepSchedule? = null
        private set
    var latestSettings: Settings? = null
        private set
    var latestIdle: IdleTelemetry? = null
        private set
    var latestIdleAtMs: Long = -1L
        private set

    private var coffeeSampleSerial: Long = 0L
    private var scaleSampleSerial: Long = 0L

    private val standaloneTare: StandaloneTare = if (persistTareState) {
        StandaloneTare(UserDefaultsTareStorage(), monotonicMs)
    } else {
        StandaloneTare(clock = monotonicMs)
    }
    private val passiveDetector = PassiveShotDetector()
    private val brewPrep = BrewPreparation()

    private lateinit var coffeeSession: DeviceSession
    private lateinit var coffeeControl: CoffeeSessionControl
    private var activeScaleProtocolId: String = BookooScaleProtocolAdapter.id
    private lateinit var scaleSession: DeviceSession
    private lateinit var scaleSessionControl: ScaleSessionControl
    private lateinit var extraction: ExtractionController
    val extractionStateName: String get() = extraction.state.name
    var coffeeConnectionAddress: String? = null
        private set
    var scaleConnectionAddress: String? = null
        private set

    private var lastReportedExtState: ExtractionState = ExtractionState.IDLE
    private var lastReportedStopReason: String? = null
    private var lastReportedTareState: StandaloneTare.State = standaloneTare.state
    private var lastReportedPreheatState: BrewPreparation.State = brewPrep.state

    init {
        coffeeSession = DeviceSession(
            role = DeviceRole.COFFEE,
            driver = TransportAdapter(coffeeTransport),
            clock = monotonicMs,
            stateChanged = { state ->
                if (state != DeviceState.READY) {
                    val discEvt = passiveDetector.disconnected()
                    if (discEvt != null) listener.onPassiveShotEvent("INTERRUPTED", null)
                    brewPrep.disconnected()
                    publishPreheatIfChanged()
                }
                val fw = coffeeSession.observedFirmware?.toString()
                listener.onCoffeeStateChanged(state.name, fw, coffeeSession.lastFailure?.name)
                publishExtractionIfChanged()
            },
            coffeeFrame = { frame, atMs ->
                coffeeSampleSerial++
                extraction.machineFrame(frame, atMs)
                val appBusy = extraction.state in setOf(
                    ExtractionState.STARTING,
                    ExtractionState.RUNNING,
                    ExtractionState.STOP_REQUESTED,
                )
                for (evt in passiveDetector.observe(frame, atMs, appBusy)) {
                    when (evt) {
                        is PassiveShotDetector.Event.Started -> listener.onPassiveShotEvent("STARTED", evt.second.frame)
                        is PassiveShotDetector.Event.Point -> listener.onPassiveShotEvent("POINT", evt.value.frame)
                        PassiveShotDetector.Event.Committed -> listener.onPassiveShotEvent("COMMITTED", null)
                        PassiveShotDetector.Event.Ended -> listener.onPassiveShotEvent("ENDED", null)
                        PassiveShotDetector.Event.Interrupted -> listener.onPassiveShotEvent("INTERRUPTED", null)
                    }
                }
                when (frame) {
                    is Settings -> {
                        latestSettings = frame
                        listener.onSettings(frame)
                    }
                    is IdleTelemetry -> {
                        latestIdle = frame
                        latestIdleAtMs = atMs
                        val compTenths = latestSettings?.brewCompensationTenthsC ?: 0
                        val corrected = BrewPreparation.correctedTemperature(
                            frame.brewTemperatureHundredthsC,
                            compTenths,
                        )
                        brewPrep.observe(coffeeSampleSerial, corrected)
                        if (brewPrep.state == BrewPreparation.State.CANCEL_WRITTEN) {
                            brewPrep.consumed()
                        }
                        publishPreheatIfChanged()
                        listener.onIdleTelemetry(frame)
                    }
                    is ExtractionTelemetry -> {
                        listener.onExtractionTelemetry(frame)
                    }
                    is SleepPart -> {
                        if (frame.firstDaySundayIndex == 0) sleepPartFirst = frame
                        else if (frame.firstDaySundayIndex == 4) sleepPartSecond = frame
                        WeeklySleepSchedule.fromReadback(sleepPartFirst, sleepPartSecond)?.let { sched ->
                            latestWeeklySchedule = sched
                            listener.onWeeklySleepSchedule(sched)
                        }
                    }
                }
                publishExtractionIfChanged()
            },
            diagnostic = { listener.onDiagnostic("[coffee] $it") },
            legacyVerifiedStartFrames = legacyVerifiedStartFrames,
            customPressureStartPermit = { params -> CustomPressureStartPolicy.permits(params) },
            customCurveStartPermit = { params -> CustomCurveStartPolicy.permits(params) },
            synchronizationRefreshPermit = {
                !DeviceConnectionGate.unsettled(extraction.state) && !passiveDetector.active
            },
            trackCoffeeDelivery = true,
        )
        coffeeControl = CoffeeSessionControl(coffeeSession)
        scaleSession = createScaleSession(BookooScaleProtocolAdapter)
        scaleSessionControl = ScaleSessionControl(scaleSession, standaloneTare) { scaleSampleSerial }
        val dynamicScale = DynamicIosScaleControl({ scaleSessionControl }, { standaloneTare.unresolved })
        extraction = ExtractionController(coffeeControl, dynamicScale, monotonicMs) { scaleSampleSerial }
    }

    private fun adapterForId(protocolId: String): ScaleProtocolAdapter {
        return (ScaleProtocolRegistry.connectable + ScaleProtocolRegistry.readOnlyCandidates)
            .firstOrNull { it.id.equals(protocolId, ignoreCase = true) }
            ?: BookooScaleProtocolAdapter
    }

    private fun createScaleSession(adapter: ScaleProtocolAdapter): DeviceSession {
        activeScaleProtocolId = adapter.id
        return DeviceSession(
            role = DeviceRole.BOOKOO,
            driver = TransportAdapter(scaleTransport),
            clock = monotonicMs,
            stateChanged = { state ->
                if (state != DeviceState.READY) {
                    standaloneTare.disconnected()
                    if (::extraction.isInitialized) extraction.scaleDisconnected()
                    publishTareIfChanged()
                    if (::extraction.isInitialized) publishExtractionIfChanged()
                }
                listener.onScaleStateChanged(state.name, activeScaleProtocolId)
            },
            diagnostic = { listener.onDiagnostic("[scale:${adapter.id}] $it") },
            scaleAdapter = adapter,
            scaleObservation = { obs ->
                if (obs.evidence in setOf(ScaleEvidence.VERIFIED_TRANSPORT, ScaleEvidence.DOCUMENTED_TRANSPORT) &&
                    obs.capabilities.weight && obs.capabilities.tare
                ) {
                    standaloneTare.sample(++scaleSampleSerial, obs.hundredthsGram, obs.receivedAtMs)
                } else {
                    ++scaleSampleSerial
                }
                extraction.weight(obs)
                publishTareIfChanged()
                publishExtractionIfChanged()
                listener.onScaleObservation(obs)
            },
        )
    }

    private fun publishExtractionIfChanged() {
        if (!::extraction.isInitialized) return
        val st = extraction.state
        val reason = extraction.stopReason?.name
        if (st != lastReportedExtState || reason != lastReportedStopReason) {
            lastReportedExtState = st
            lastReportedStopReason = reason
            val baseline = extraction.displayTareBaseline
            listener.onExtractionStateChanged(
                stateName = st.name,
                stopReason = reason,
                baselineHundredthsGram = baseline?.baselineHundredthsGram ?: 0,
                hasBaseline = baseline != null,
                outcomeUnknown = extraction.displayOutcomeWasUnknown,
            )
        }
    }

    private fun publishTareIfChanged() {
        val st = standaloneTare.state
        if (st != lastReportedTareState) {
            lastReportedTareState = st
            listener.onTareStateChanged(st.name)
        }
    }

    private fun publishPreheatIfChanged() {
        val st = brewPrep.state
        if (st != lastReportedPreheatState) {
            lastReportedPreheatState = st
            listener.onPreheatStateChanged(st.name, brewPrep.targetC ?: 0)
        }
    }

    val scaleSupportsTargetWeight: Boolean
        get() = scaleSession.state == DeviceState.READY &&
            scaleSession.scaleCapabilities.supportsTargetWeight &&
            scaleSession.scaleCapabilities.tare

    val scaleSupportsTare: Boolean
        get() = scaleSession.state == DeviceState.READY && scaleSession.scaleCapabilities.tare

    val tareStateName: String
        get() = standaloneTare.state.name

    fun coffeeConnectionBlockReason(address: String): String? = when {
        passiveDetector.active -> "机器正在手动萃取，请停稳后再更换或连接设备"
        !DeviceConnectionGate.mayConnectCoffee(extraction.state, coffeeControl.startAddress ?: coffeeConnectionAddress, address) ->
            if (extraction.state == ExtractionState.OUTCOME_UNKNOWN) "上次萃取结果未确认，只能重新连接原咖啡机核对状态"
            else "萃取进行中，请先停止并等待机器状态确认后再连接设备"
        else -> null
    }

    fun scaleConnectionBlockReason(): String? = when {
        passiveDetector.active -> "机器正在手动萃取，暂不能更换电子秤"
        !DeviceConnectionGate.mayChangeScale(extraction.state) -> "萃取进行中或结果未确认，暂不能更换电子秤"
        else -> null
    }

    fun disconnectionBlockReason(): String? = when {
        passiveDetector.active -> "机器正在手动萃取，请停稳后再断开设备"
        !DeviceConnectionGate.mayDisconnect(extraction.state) -> "萃取进行中或结果未确认，暂不能主动断开设备"
        else -> null
    }

    fun connectCoffee(address: String, password6Digits: String): IosCommandResult {
        coffeeConnectionBlockReason(address)?.let { return IosCommandResult(false, it) }
        val auth = CoffeeAuthentication(currentPlatformDateTime(), password6Digits)
        coffeeConnectionAddress = address
        sleepPartFirst = null
        sleepPartSecond = null
        latestIdle = null
        latestIdleAtMs = -1L
        coffeeSession.connect(address, auth)
        return IosCommandResult(true, "已提交咖啡机连接请求")
    }

    fun disconnectCoffee(): IosCommandResult {
        disconnectionBlockReason()?.let { return IosCommandResult(false, it) }
        coffeeSession.disconnect()
        return IosCommandResult(true, "已请求断开咖啡机")
    }

    fun connectScale(address: String, protocolId: String): IosCommandResult {
        scaleConnectionBlockReason()?.let { return IosCommandResult(false, it) }
        val adapter = adapterForId(protocolId)
        scaleConnectionAddress = address
        if (adapter.id != activeScaleProtocolId) {
            scaleSession.disconnect()
            scaleSession = createScaleSession(adapter)
            scaleSessionControl = ScaleSessionControl(scaleSession, standaloneTare) { scaleSampleSerial }
        }
        scaleSession.connect(address, null)
        return IosCommandResult(true, "已提交电子秤连接请求")
    }

    fun disconnectScale(): IosCommandResult {
        disconnectionBlockReason()?.let { return IosCommandResult(false, it) }
        scaleSession.disconnect()
        return IosCommandResult(true, "已请求断开电子秤")
    }

    fun tick() {
        coffeeSession.tick()
        scaleSession.tick()
        standaloneTare.tick()
        extraction.tick()
        publishTareIfChanged()
        publishExtractionIfChanged()
    }

    fun onCoffeeComplete(
        generation: Long,
        token: Long,
        success: Boolean,
        reason: String,
        characteristics: List<IosCharacteristicInfo>,
    ) {
        coffeeSession.onComplete(generation, token, toResult(success, reason, characteristics))
        publishExtractionIfChanged()
    }

    fun onCoffeeDisconnected(generation: Long, reason: String) {
        coffeeSession.onDisconnected(generation, reason)
        publishExtractionIfChanged()
    }

    fun onCoffeeNotification(generation: Long, serviceUuid: String, characteristicUuid: String, data: NSData) {
        coffeeSession.onNotification(
            generation,
            Endpoint(serviceUuid.lowercase(), characteristicUuid.lowercase()),
            IosByteCodec.toByteArray(data),
            monotonicMs(),
        )
    }

    fun onScaleComplete(
        generation: Long,
        token: Long,
        success: Boolean,
        reason: String,
        characteristics: List<IosCharacteristicInfo>,
    ) {
        scaleSession.onComplete(generation, token, toResult(success, reason, characteristics))
        publishTareIfChanged()
        publishExtractionIfChanged()
    }

    fun onScaleDisconnected(generation: Long, reason: String) {
        scaleSession.onDisconnected(generation, reason)
        publishTareIfChanged()
        publishExtractionIfChanged()
    }

    fun onScaleNotification(generation: Long, serviceUuid: String, characteristicUuid: String, data: NSData) {
        scaleSession.onNotification(
            generation,
            Endpoint(serviceUuid.lowercase(), characteristicUuid.lowercase()),
            IosByteCodec.toByteArray(data),
            monotonicMs(),
        )
    }

    /**
     * Full upstream ExtractionController start path:
     * - Checks coffee READY, firmware profile (1.1.3..1.1.6), fresh idle, non-sleeping, no blocking alarms,
     *   verified/custom curve permit, and scale readiness/freshness when targetHundredthsGram > 0.
     * - If targetHundredthsGram > 0, performs automatic preflight tare & waits for <= 0.50g before sending 0x02.
     */
    fun startManagedExtraction(
        parameters: StartParameters,
        targetHundredthsGram: Int,
        compensationHundredthsGram: Int,
    ): IosCommandResult {
        if (coffeeSession.state == DeviceState.UNSUPPORTED) {
            val fw = coffeeSession.observedFirmware?.toString() ?: "未知"
            return IosCommandResult(false, "当前咖啡机固件 $fw 暂不在 OpenHOYI 支持控制档案（1.1.3–1.1.6）内")
        }
        if (coffeeSession.state != DeviceState.READY) {
            return IosCommandResult(false, "咖啡机尚未就绪（当前状态：${coffeeSession.state.name}）")
        }
        if (passiveDetector.active) {
            return IosCommandResult(false, "机器正在手动拨杆出水中，请等待停稳后再启动")
        }
        val idle = latestIdle
        val now = monotonicMs()
        if (idle == null || latestIdleAtMs < 0 || now - latestIdleAtMs > 3000) {
            return IosCommandResult(false, "等待咖啡机回报新鲜待机状态（3 秒内）")
        }
        if (idle.sleepStateRaw != 0) {
            return IosCommandResult(false, "咖啡机处于睡眠状态，请先唤醒机器")
        }
        if ((idle.alarmBits and 0xBFFF) != 0) {
            return IosCommandResult(false, "咖啡机存在告警（0x${idle.alarmBits.toString(16).uppercase()}），请先检查机器")
        }
        if (standaloneTare.unresolved) {
            return IosCommandResult(false, "电子秤上一次去皮结果未确认，请先连接电子秤并重新执行一次去皮确认归零")
        }
        if (targetHundredthsGram > 0 && !scaleSupportsTargetWeight) {
            return IosCommandResult(
                false,
                "当前已选择按目标重量（${targetHundredthsGram / 100.0}g）自动停止，但支持联动的电子秤未就绪；请先连接电子秤，或明确切换为按水量结束模式",
            )
        }

        if (!coffeeSession.yieldSettingsReadbackForStart()) {
            return IosCommandResult(false, "正在等待上一条设置指令回读确认，请稍候重试")
        }
        if (brewPrep.state == BrewPreparation.State.READY && brewPrep.targetC == parameters.temperatureC) {
            brewPrep.consumed()
            publishPreheatIfChanged()
        }

        val accepted = extraction.start(parameters, targetHundredthsGram, compensationHundredthsGram) {
            !passiveDetector.active && coffeeSession.state == DeviceState.READY
        }
        publishExtractionIfChanged()
        return if (accepted) {
            val msg = if (targetHundredthsGram > 0) {
                "已进入预去皮与目标重量联动启动（目标 ${targetHundredthsGram / 100.0}g）"
            } else {
                "已通过安全门禁并提交开始萃取指令"
            }
            IosCommandResult(true, msg)
        } else {
            IosCommandResult(false, "启动未通过安全门禁（请检查配方许可、秤读数新鲜度或当前萃取状态）")
        }
    }

    /** Stops active ExtractionController shot, or falls back to direct urgent stop frame on fallbackSlot. */
    fun stopManagedExtraction(fallbackSlot: Int, completion: (IosCommandResult) -> Unit) {
        if (extraction.state in setOf(
                ExtractionState.STARTING,
                ExtractionState.RUNNING,
                ExtractionState.STOP_REQUESTED,
                ExtractionState.OUTCOME_UNKNOWN,
            )
        ) {
            extraction.manualStop()
            publishExtractionIfChanged()
            completion(when (extraction.state) {
                ExtractionState.STOP_REQUESTED -> IosCommandResult(true, "已请求停止，正在等待咖啡机状态回读")
                ExtractionState.IDLE -> IosCommandResult(true, "已取消尚未发出的启动请求")
                else -> IosCommandResult(false, "停止结果尚未确认，请在咖啡机旁检查实际状态")
            })
            return
        }
        coffeeSession.stopExtraction(fallbackSlot) { res ->
            publishExtractionIfChanged()
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun startStudioPreheat(profileId: String, targetC: Int, completion: (IosCommandResult) -> Unit) {
        val settings = latestSettings
        if (settings == null || (settings.flags and 0x04) == 0) {
            completion(IosCommandResult(false, "温度预热仅在「工作室模式」下可用"))
            return
        }
        val token = brewPrep.begin(profileId, targetC)
        if (token == null) {
            completion(IosCommandResult(false, "当前已有进行中或未确认的预热任务"))
            return
        }
        publishPreheatIfChanged()
        coffeeSession.setBrewWait(targetC, { brewPrep.permitsWrite(token, targetC) }) { res ->
            brewPrep.written(token, res, coffeeSampleSerial)
            publishPreheatIfChanged()
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun cancelStudioPreheat(completion: (IosCommandResult) -> Unit) {
        val token = brewPrep.beginCancel()
        if (token == null) {
            completion(IosCommandResult(false, "当前没有可取消的预热任务"))
            return
        }
        publishPreheatIfChanged()
        coffeeSession.setBrewWait(0, { brewPrep.permitsCancelWrite(token, passiveDetector.active) }) { res ->
            brewPrep.cancelled(token, res)
            publishPreheatIfChanged()
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun writeStoredLeverRecipe(parameters: StartParameters, completion: (IosCommandResult) -> Unit) {
        coffeeSession.writeStoredLeverRecipe(parameters, { !passiveDetector.active }) { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun writeBrewTemperature(celsius: Int, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.BrewTemperature(celsius), completion)

    fun writeBrewCompensation(celsius: Int, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.BrewCompensation(celsius), completion)

    fun writeSteamTemperature(celsius: Int, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.SteamTemperature(celsius), completion)

    fun writeBrewHeating(enabled: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.BrewHeating(enabled), completion)

    fun writeSteamHeating(enabled: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.SteamHeating(enabled), completion)

    fun writeLight(enabled: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.Light(enabled), completion)

    fun writeRunMode(studio: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.RunMode(studio), completion)

    fun writeWaterSupply(piped: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.WaterSupply(piped), completion)

    fun writeLeverMode(pressure: Boolean, flow: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.LeverMode(pressure, flow), completion)

    fun writeSleepScheduleEnabled(enabled: Boolean, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.SleepScheduleEnabled(enabled), completion)

    fun writeStandby(minutes: Int, temperatureC: Int, completion: (IosCommandResult) -> Unit) =
        writeSetting(MachineSettingChange.StandbyDelay(minutes, temperatureC), completion)

    fun writeWeeklySleepSchedule(days: List<WeeklySleepDay>, completion: (IosCommandResult) -> Unit) {
        val expected = latestWeeklySchedule
        if (expected == null) {
            completion(IosCommandResult(false, "尚未读取到机器当前睡眠计划"))
            return
        }
        val schedule = WeeklySleepSchedule(days)
        coffeeSession.writeSleepSchedule(schedule, expected) { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun enterSleepNow(completion: (IosCommandResult) -> Unit) {
        coffeeSession.enterSleep { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun resetCupCount(expectedCount: Int, completion: (IosCommandResult) -> Unit) {
        coffeeSession.resetCupCount(expectedCount) { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun tareScale(completion: (IosCommandResult) -> Unit) {
        if (extraction.state in setOf(ExtractionState.STARTING, ExtractionState.RUNNING, ExtractionState.STOP_REQUESTED) ||
            passiveDetector.active
        ) {
            completion(IosCommandResult(false, "萃取进行中禁止手动去皮"))
            return
        }
        scaleSessionControl.tare({ !passiveDetector.active }) { res ->
            publishTareIfChanged()
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    private fun writeSetting(change: MachineSettingChange, completion: (IosCommandResult) -> Unit) {
        coffeeSession.writeSetting(change) { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    private fun toResult(
        success: Boolean,
        reason: String,
        characteristics: List<IosCharacteristicInfo>,
    ): OperationResult {
        if (!success) return OperationResult.Failed(reason)
        return OperationResult.Success(
            characteristics.map {
                CharacteristicInfo(
                    endpoint = Endpoint(it.serviceUuid.lowercase(), it.characteristicUuid.lowercase()),
                    write = it.write,
                    writeWithoutResponse = it.writeWithoutResponse,
                    notify = it.notify,
                    indicate = it.indicate,
                )
            },
        )
    }

    private fun resultMessage(res: OperationResult): String = when (res) {
        is OperationResult.Success -> "OK"
        is OperationResult.Failed -> res.reason
        is OperationResult.Unknown -> "状态未知: ${res.reason}"
        is OperationResult.Cancelled -> "已取消: ${res.reason}"
    }
}
