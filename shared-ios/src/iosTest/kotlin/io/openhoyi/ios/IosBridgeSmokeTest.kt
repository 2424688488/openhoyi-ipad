@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)

package io.openhoyi.ios

import io.openhoyi.protocol.*
import io.openhoyi.session.KnownGatt
import platform.Foundation.NSData
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

private class FakeLoopbackTransport : IosGattTransport {
    data class SentWrite(val gen: Long, val token: Long, val service: String, val char: String, val hex: String)
    val writes = mutableListOf<SentWrite>()
    val connectionAddresses = mutableListOf<String>()
    var closeCount = 0
    var lastConnect: Pair<Long, Long>? = null
    var lastDiscover: Pair<Long, Long>? = null
    var lastSubscribe: Pair<Long, Long>? = null

    override fun executeConnect(generation: Long, token: Long, address: String): Boolean {
        connectionAddresses += address
        lastConnect = generation to token
        return true
    }
    override fun executeDiscover(generation: Long, token: Long): Boolean {
        lastDiscover = generation to token
        return true
    }
    override fun executeSubscribe(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        indication: Boolean,
    ): Boolean {
        lastSubscribe = generation to token
        return true
    }
    override fun executeWrite(
        generation: Long,
        token: Long,
        serviceUuid: String,
        characteristicUuid: String,
        data: NSData,
        withResponse: Boolean,
    ): Boolean {
        val hex = ByteFrame(IosByteCodec.toByteArray(data)).hex()
        writes += SentWrite(generation, token, serviceUuid, characteristicUuid, hex)
        return true
    }
    override fun close(generation: Long) { closeCount++ }
}

private class RecordingListener : IosBridgeListener {
    val coffeeStates = mutableListOf<String>()
    val extStates = mutableListOf<String>()
    val firmwares = mutableListOf<String?>()
    override fun onCoffeeStateChanged(stateName: String, firmware: String?, failureReason: String?) {
        coffeeStates += stateName
        firmwares += firmware
    }
    override fun onScaleStateChanged(stateName: String, protocolId: String?) = Unit
    override fun onSettings(settings: Settings) = Unit
    override fun onIdleTelemetry(telemetry: IdleTelemetry) = Unit
    override fun onExtractionTelemetry(telemetry: ExtractionTelemetry) = Unit
    override fun onWeeklySleepSchedule(schedule: WeeklySleepSchedule) = Unit
    override fun onScaleObservation(observation: ScaleObservation) = Unit
    override fun onExtractionStateChanged(
        stateName: String,
        stopReason: String?,
        baselineHundredthsGram: Int,
        hasBaseline: Boolean,
        outcomeUnknown: Boolean,
    ) {
        extStates += stateName
    }
    override fun onPassiveShotEvent(eventName: String, telemetry: ExtractionTelemetry?) = Unit
    override fun onTareStateChanged(stateName: String) = Unit
    override fun onPreheatStateChanged(stateName: String, targetC: Int) = Unit
    override fun onDiagnostic(message: String) = Unit
}

private fun hexBytes(hex: String): NSData {
    val arr = hex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
    return IosByteCodec.toNSData(arr)
}

private fun withXorChecksum(prefixHexWithoutLastByte: String): String {
    val bytes = prefixHexWithoutLastByte.chunked(2).map { it.toInt(16) }
    val xor = bytes.fold(0) { acc, v -> acc xor v }
    val digits = "0123456789ABCDEF"
    return prefixHexWithoutLastByte + digits[xor ushr 4] + digits[xor and 0x0F]
}

class IosBridgeSmokeTest {
    @Test
    fun disconnectedUnknownStopDoesNotClaimAnUnsentCommandSucceeded() {
        var nowMs = 10_000L
        val coffeeTx = FakeLoopbackTransport()
        val scaleTx = FakeLoopbackTransport()
        val listener = RecordingListener()
        val factoryHex = "02175C0046005A3C000001F41900C8000000004D"
        val bridge = IosDeviceBridge(coffeeTx, scaleTx, listener,
            legacyVerifiedStartFrames = setOf(factoryHex), persistTareState = false,
            clockOverrideMs = { nowMs })
        bridge.connectCoffee("00000000-0000-0000-0000-000000000001", "123456")
        val (gen, connectToken) = requireNotNull(coffeeTx.lastConnect)
        bridge.onCoffeeComplete(gen, connectToken, true, "", emptyList())
        bridge.onCoffeeComplete(gen, requireNotNull(coffeeTx.lastDiscover).second, true, "", listOf(
            IosCharacteristicInfo(KnownGatt.coffeeWrite.service, KnownGatt.coffeeWrite.characteristic, true, true, false, false),
            IosCharacteristicInfo(KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, false, false, true, false),
        ))
        bridge.onCoffeeComplete(gen, requireNotNull(coffeeTx.lastSubscribe).second, true, "", emptyList())
        bridge.onCoffeeComplete(gen, coffeeTx.writes.last().token, true, "", emptyList())
        for (prefix in listOf("830116305C0087023C001000", "8340FE0A00071E0A00071E0A00071E0A00071E",
            "83800A00071E0A00071E0A00071E", "400023F034BC000900000000000000100000")) {
            nowMs += 100
            bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service,
                KnownGatt.coffeeNotify.characteristic, hexBytes(withXorChecksum(prefix)))
        }
        assertEquals("READY", listener.coffeeStates.last())
        val params = StartParameters(pressureLogic = false, variableFlowLogic = false, segmentCount = 2,
            slot = 7, temperatureC = 92, maximumWaterMl = 70, firstSegmentFlowMode = false,
            preinfusionSeconds = 0, target1 = 90, target2 = 60, target3 = 0, target4 = 0,
            firstFlowTenths = 500, firstDurationSeconds = 25, secondFlowTenths = 200,
            thirdFlowTenths = 0, fourthFlowTenths = 0)
        assertTrue(bridge.startManagedExtraction(params, 0, 0).success)
        bridge.onCoffeeComplete(gen, coffeeTx.writes.last().token, true, "", emptyList())
        assertEquals("RUNNING", listener.extStates.last())
        val originalAddress = requireNotNull(bridge.coffeeConnectionAddress)
        val otherAddress = "00000000-0000-0000-0000-000000000002"
        val closesBefore = coffeeTx.closeCount + scaleTx.closeCount
        val connectionsBefore = coffeeTx.connectionAddresses.size + scaleTx.connectionAddresses.size
        assertTrue(!bridge.connectCoffee(otherAddress, "123456").success)
        assertTrue(!bridge.disconnectCoffee().success)
        assertTrue(!bridge.connectScale(otherAddress, "bookoo").success)
        assertTrue(!bridge.disconnectScale().success)
        assertEquals(closesBefore, coffeeTx.closeCount + scaleTx.closeCount)
        assertEquals(connectionsBefore, coffeeTx.connectionAddresses.size + scaleTx.connectionAddresses.size)
        assertEquals(originalAddress, bridge.coffeeConnectionAddress)
        bridge.onCoffeeDisconnected(gen, "link lost during extraction")
        bridge.tick()
        assertEquals("OUTCOME_UNKNOWN", listener.extStates.last())
        assertTrue(!bridge.connectCoffee(otherAddress, "123456").success)
        assertTrue(!bridge.connectScale(otherAddress, "bookoo").success)
        assertEquals(null, bridge.coffeeConnectionBlockReason(originalAddress))
        assertEquals(originalAddress, bridge.coffeeConnectionAddress)
        val writesBefore = coffeeTx.writes.size
        var result: IosCommandResult? = null
        bridge.stopManagedExtraction(7) { result = it }
        assertEquals(false, requireNotNull(result).success)
        assertEquals(writesBefore, coffeeTx.writes.size, "Disconnected stop did not submit a transport write")
        assertTrue(requireNotNull(result).message.contains("尚未确认"))
        assertTrue(bridge.connectCoffee(originalAddress, "123456").success)
        assertEquals(originalAddress, coffeeTx.connectionAddresses.last())
    }

    @Test
    fun endToEndCoffeeFirmware116ConnectStartAndStopThroughExtractionController() {
        var nowMs = 10_000L
        val coffeeTx = FakeLoopbackTransport()
        val scaleTx = FakeLoopbackTransport()
        val listener = RecordingListener()
        // Factory curve 001 slot 7 (no scale): 02175C0046005A3C000001F41900C8000000004D
        val factory001Hex = "02175C0046005A3C000001F41900C8000000004D"
        val bridge = IosDeviceBridge(
            coffeeTransport = coffeeTx,
            scaleTransport = scaleTx,
            listener = listener,
            legacyVerifiedStartFrames = setOf(factory001Hex),
            persistTareState = false,
            clockOverrideMs = { nowMs },
        )

        bridge.connectCoffee("00000000-0000-0000-0000-000000000001", "123456")
        val (gen, cTok) = requireNotNull(coffeeTx.lastConnect)
        bridge.onCoffeeComplete(gen, cTok, true, "", emptyList())
        val (_, dTok) = requireNotNull(coffeeTx.lastDiscover)
        bridge.onCoffeeComplete(
            gen,
            dTok,
            true,
            "",
            listOf(
                IosCharacteristicInfo(KnownGatt.coffeeWrite.service, KnownGatt.coffeeWrite.characteristic, true, true, false, false),
                IosCharacteristicInfo(KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, false, false, true, false),
            ),
        )
        val (_, sTok) = requireNotNull(coffeeTx.lastSubscribe)
        bridge.onCoffeeComplete(gen, sTok, true, "", emptyList())

        // Complete authentication write (0x01)
        val authWrite = coffeeTx.writes.last()
        assertTrue(authWrite.hex.startsWith("010C"))
        bridge.onCoffeeComplete(gen, authWrite.token, true, "", emptyList())

        // Machine sends firmware 1.1.6 Settings (0x83, major=1, minor/patch=0x16, brew=92C, steam=135C)
        nowMs += 100
        val settingsHex = withXorChecksum("830116305C0087023C001000")
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(settingsHex))
        // Machine sends Weekly Sleep Part 1 & Part 2 + fresh Idle (0x40) so session transitions to READY
        nowMs += 50
        val sleep1 = withXorChecksum("8340FE0A00071E0A00071E0A00071E0A00071E")
        val sleep2 = withXorChecksum("83800A00071E0A00071E0A00071E")
        val idleHex = withXorChecksum("400023F034BC000900000000000000100000")
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(sleep1))
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(sleep2))
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(idleHex))

        assertTrue(listener.coffeeStates.contains("READY"), "Session should reach READY on firmware 1.1.6")
        assertEquals("1.1.6", listener.firmwares.last())

        // Start factory-v3-001 through ExtractionController
        val params = StartParameters(
            pressureLogic = false,
            variableFlowLogic = false,
            segmentCount = 2,
            slot = 7,
            temperatureC = 92,
            maximumWaterMl = 70,
            firstSegmentFlowMode = false,
            preinfusionSeconds = 0,
            target1 = 90,
            target2 = 60,
            target3 = 0,
            target4 = 0,
            firstFlowTenths = 500,
            firstDurationSeconds = 25,
            secondFlowTenths = 200,
            thirdFlowTenths = 0,
            fourthFlowTenths = 0,
        )
        assertEquals(factory001Hex, IosByteCodec.encodeStartHex(params))
        val startRes = bridge.startManagedExtraction(params, 0, 0)
        assertTrue(startRes.success, "Expected startManagedExtraction to succeed: ${startRes.message}")

        val startWrite = coffeeTx.writes.last()
        assertEquals(factory001Hex, startWrite.hex)
        bridge.onCoffeeComplete(gen, startWrite.token, true, "", emptyList())
        assertTrue(listener.extStates.contains("RUNNING"))

        // Feed live extraction frame (0x80, valve open = 0x40)
        nowMs += 500
        bridge.onCoffeeNotification(
            gen,
            KnownGatt.coffeeNotify.service,
            KnownGatt.coffeeNotify.characteristic,
            hexBytes("80080700055A006423F0164000"),
        )

        // Request manual stop and confirm stop frame (0200070000)
        var stopOk = false
        var stopMessage = ""
        bridge.stopManagedExtraction(7) { stopOk = it.success; stopMessage = it.message }
        val stopWrite = coffeeTx.writes.last()
        assertEquals("0200070000", stopWrite.hex)
        bridge.onCoffeeComplete(gen, stopWrite.token, true, "", emptyList())
        assertTrue(stopOk)
        assertTrue(stopMessage.contains("等待"), "A submitted stop must still await machine readback")

        // Feed post-stop idle > 2.8s later -> ENDED_OBSERVED
        nowMs += 3200
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(idleHex))
        assertEquals("ENDED_OBSERVED", listener.extStates.last())

        // Regression 1: targetHundredthsGram > 0 MUST NOT silently downgrade to 0 when scale is disconnected!
        val writesBefore = coffeeTx.writes.size
        val rejectedWeightStart = bridge.startManagedExtraction(params, 3600, 0)
        assertTrue(!rejectedWeightStart.success, "Weight-target start must be blocked when scale is not ready")
        assertEquals(writesBefore, coffeeTx.writes.size, "No start write may be dispatched on rejected weight target")

        // Regression 2: Unresolved scale tare (UNKNOWN after disconnect mid-tare) MUST NOT be cleared on disconnect!
        bridge.connectScale("00000000-0000-0000-0000-000000000099", "bookoo")
        val (sGen, scTok) = requireNotNull(scaleTx.lastConnect)
        bridge.onScaleComplete(sGen, scTok, true, "", emptyList())
        val (_, sdTok) = requireNotNull(scaleTx.lastDiscover)
        bridge.onScaleComplete(
            sGen,
            sdTok,
            true,
            "",
            listOf(
                IosCharacteristicInfo(KnownGatt.bookooWrite.service, KnownGatt.bookooWrite.characteristic, true, true, false, false),
                IosCharacteristicInfo(KnownGatt.bookooNotify.service, KnownGatt.bookooNotify.characteristic, false, false, true, false),
            ),
        )
        val (_, ssTok) = requireNotNull(scaleTx.lastSubscribe)
        bridge.onScaleComplete(sGen, ssTok, true, "", emptyList())
        // Advance through 3 Bookoo init commands (delays: 500ms, 1000ms, 2000ms)
        for (stepMs in listOf(600L, 1100L, 2100L)) {
            nowMs += stepMs
            bridge.tick()
            val w = scaleTx.writes.last()
            bridge.onScaleComplete(sGen, w.token, true, "", emptyList())
        }
        // Feed a valid 20-byte Bookoo weight notification (15.00g, +sign=0x2B, battery=90%) so scale reaches READY
        nowMs += 50
        val bookooReadyHex = withXorChecksum("030B000000002B0005DC2B00005A0000000000")
        bridge.onScaleNotification(
            sGen,
            KnownGatt.bookooNotify.service,
            KnownGatt.bookooNotify.characteristic,
            hexBytes(bookooReadyHex),
        )
        assertTrue(bridge.scaleSupportsTare, "Bookoo scale should be READY and support tare")

        // Start tare then disconnect before zero confirmation -> tareState becomes UNKNOWN and MUST persist!
        bridge.tareScale { }
        val tareWrite = scaleTx.writes.last()
        bridge.onScaleComplete(sGen, tareWrite.token, true, "", emptyList())
        bridge.onScaleDisconnected(sGen, "link lost")
        assertEquals("UNKNOWN", bridge.tareStateName)
        nowMs += 100
        bridge.onCoffeeNotification(gen, KnownGatt.coffeeNotify.service, KnownGatt.coffeeNotify.characteristic, hexBytes(idleHex))
        val blockedByUnknownTare = bridge.startManagedExtraction(params, 0, 0)
        assertTrue(!blockedByUnknownTare.success, "Unresolved UNKNOWN tare must block extraction even after scale disconnect")
    }
}
