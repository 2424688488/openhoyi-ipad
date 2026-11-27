@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)

package io.openhoyi.ios

import io.openhoyi.protocol.*
import platform.Foundation.NSData
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

private class NoOpTransport : IosGattTransport {
    override fun executeConnect(generation: Long, token: Long, address: String) = true
    override fun executeDiscover(generation: Long, token: Long) = true
    override fun executeSubscribe(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        indication: Boolean,
    ) = true
    override fun executeWrite(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        data: NSData,
        withResponse: Boolean,
    ) = true
    override fun close(generation: Long) = Unit
}

private class RecordingListener : IosBridgeListener {
    val states = mutableListOf<String>()
    override fun onCoffeeStateChanged(stateName: String, firmware: String?, failureReason: String?) {
        states += "coffee:$stateName"
    }
    override fun onScaleStateChanged(stateName: String, protocolId: String?) {
        states += "scale:$stateName"
    }
    override fun onSettings(settings: Settings) = Unit
    override fun onIdleTelemetry(telemetry: IdleTelemetry) = Unit
    override fun onExtractionTelemetry(telemetry: ExtractionTelemetry) = Unit
    override fun onWeeklySleepSchedule(schedule: WeeklySleepSchedule) = Unit
    override fun onScaleObservation(observation: ScaleObservation) = Unit
    override fun onDiagnostic(message: String) = Unit
}

class IosBridgeSmokeTest {
    @Test
    fun bridgeInitializesAndTicksWithoutCrashingOnIos() {
        val listener = RecordingListener()
        val bridge = IosDeviceBridge(
            coffeeTransport = NoOpTransport(),
            scaleTransport = NoOpTransport(),
            listener = listener,
            legacyVerifiedStartFrames = setOf("02175C0046005A3C000001F41900C8000000004D"),
        )
        bridge.tick()
        bridge.connectCoffee("00000000-0000-0000-0000-000000000001", "123456")
        bridge.tick()
        assertTrue(listener.states.any { it == "coffee:CONNECTING" })
        bridge.disconnectCoffee()
    }

    @Test
    fun scaleClassifierAndByteCodecWorkOnIos() {
        assertTrue(IosScaleClassifier.isCoffeeMachine("HOYI-001"))
        assertEquals("bookoo", IosScaleClassifier.protocolId("BOOKOO_SC"))
        val raw = byteArrayOf(0x01, 0x02, 0x7F, (-1).toByte())
        val nsData = IosByteCodec.toNSData(raw)
        val roundTrip = IosByteCodec.toByteArray(nsData)
        assertTrue(raw.contentEquals(roundTrip))
        assertNotNull(currentPlatformDateTime())
    }
}
