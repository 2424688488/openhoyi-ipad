@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlinx.cinterop.BetaInteropApi::class)

package io.openhoyi.ios

import io.openhoyi.protocol.*
import io.openhoyi.session.*
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSData
import platform.Foundation.NSProcessInfo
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

/** Implemented in Swift to receive live protocol, telemetry, and state events on main thread. */
interface IosBridgeListener {
    fun onCoffeeStateChanged(stateName: String, firmware: String?, failureReason: String?)
    fun onScaleStateChanged(stateName: String, protocolId: String?)
    fun onSettings(settings: Settings)
    fun onIdleTelemetry(telemetry: IdleTelemetry)
    fun onExtractionTelemetry(telemetry: ExtractionTelemetry)
    fun onWeeklySleepSchedule(schedule: WeeklySleepSchedule)
    fun onScaleObservation(observation: ScaleObservation)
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

/**
 * Main-thread bridge owning OpenHOYI's real DeviceSession state machines for both
 * the HOYI espresso machine and BLE coffee scales.
 */
class IosDeviceBridge(
    coffeeTransport: IosGattTransport,
    private val scaleTransport: IosGattTransport,
    private val listener: IosBridgeListener,
    legacyVerifiedStartFrames: Set<String> = emptySet(),
) {
    private val monotonicMs: () -> Long = {
        (NSProcessInfo.processInfo.systemUptime * 1000.0).toLong()
    }

    private var sleepPartFirst: SleepPart? = null
    private var sleepPartSecond: SleepPart? = null
    var latestWeeklySchedule: WeeklySleepSchedule? = null
        private set
    var latestSettings: Settings? = null
        private set

    private lateinit var coffeeSession: DeviceSession

    private var activeScaleProtocolId: String = BookooScaleProtocolAdapter.id
    private lateinit var scaleSession: DeviceSession

    init {
        coffeeSession = DeviceSession(
            role = DeviceRole.COFFEE,
            driver = TransportAdapter(coffeeTransport),
            clock = monotonicMs,
            stateChanged = { state ->
                val fw = coffeeSession.observedFirmware?.let { "${it.major}.${it.minor}.${it.patch}" }
                listener.onCoffeeStateChanged(state.name, fw, coffeeSession.lastFailure?.name)
            },
            coffeeFrame = { frame, _ ->
                when (frame) {
                    is Settings -> {
                        latestSettings = frame
                        listener.onSettings(frame)
                    }
                    is IdleTelemetry -> listener.onIdleTelemetry(frame)
                    is ExtractionTelemetry -> listener.onExtractionTelemetry(frame)
                    is SleepPart -> {
                        if (frame.firstDaySundayIndex == 0) sleepPartFirst = frame
                        else if (frame.firstDaySundayIndex == 4) sleepPartSecond = frame
                        WeeklySleepSchedule.fromReadback(sleepPartFirst, sleepPartSecond)?.let { sched ->
                            latestWeeklySchedule = sched
                            listener.onWeeklySleepSchedule(sched)
                        }
                    }
                }
            },
            diagnostic = { listener.onDiagnostic("[coffee] $it") },
            legacyVerifiedStartFrames = legacyVerifiedStartFrames,
            customPressureStartPermit = { params -> CustomPressureStartPolicy.permits(params) },
            customCurveStartPermit = { params -> CustomCurveStartPolicy.permits(params) },
            trackCoffeeDelivery = true,
        )
        scaleSession = createScaleSession(BookooScaleProtocolAdapter)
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
                listener.onScaleStateChanged(state.name, activeScaleProtocolId)
            },
            diagnostic = { listener.onDiagnostic("[scale:${adapter.id}] $it") },
            scaleAdapter = adapter,
            scaleObservation = { obs -> listener.onScaleObservation(obs) },
        )
    }

    fun connectCoffee(address: String, password6Digits: String) {
        sleepPartFirst = null
        sleepPartSecond = null
        val auth = CoffeeAuthentication(currentPlatformDateTime(), password6Digits)
        coffeeSession.connect(address, auth)
    }

    fun disconnectCoffee() {
        coffeeSession.disconnect()
    }

    fun connectScale(address: String, protocolId: String) {
        val adapter = adapterForId(protocolId)
        if (adapter.id != activeScaleProtocolId) {
            scaleSession.disconnect()
            scaleSession = createScaleSession(adapter)
        }
        scaleSession.connect(address, null)
    }

    fun disconnectScale() {
        scaleSession.disconnect()
    }

    fun tick() {
        coffeeSession.tick()
        scaleSession.tick()
    }

    fun onCoffeeComplete(
        generation: Long,
        token: Long,
        success: Boolean,
        reason: String,
        characteristics: List<IosCharacteristicInfo>,
    ) {
        coffeeSession.onComplete(generation, token, toResult(success, reason, characteristics))
    }

    fun onCoffeeDisconnected(generation: Long, reason: String) {
        coffeeSession.onDisconnected(generation, reason)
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
    }

    fun onScaleDisconnected(generation: Long, reason: String) {
        scaleSession.onDisconnected(generation, reason)
    }

    fun onScaleNotification(generation: Long, serviceUuid: String, characteristicUuid: String, data: NSData) {
        scaleSession.onNotification(
            generation,
            Endpoint(serviceUuid.lowercase(), characteristicUuid.lowercase()),
            IosByteCodec.toByteArray(data),
            monotonicMs(),
        )
    }

    fun startExtraction(parameters: StartParameters, completion: (IosCommandResult) -> Unit) {
        coffeeSession.yieldSettingsReadbackForStart()
        coffeeSession.startExtraction(parameters) { res ->
            completion(IosCommandResult(res is OperationResult.Success, resultMessage(res)))
        }
    }

    fun stopExtraction(slot: Int, completion: (IosCommandResult) -> Unit) {
        coffeeSession.stopExtraction(slot) { res ->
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
        scaleSession.tare({ true }) { res ->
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
