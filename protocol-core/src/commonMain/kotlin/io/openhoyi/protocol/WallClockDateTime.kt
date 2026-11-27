package io.openhoyi.protocol

/**
 * Multiplatform wall-clock date/time used for HOYI 0x01 authentication frames.
 * On JVM/Android this typealiases directly to java.time.LocalDateTime for 100% source & binary compatibility.
 */
expect class PlatformDateTime

expect fun platformDateTimeOf(
    year: Int,
    month: Int,
    dayOfMonth: Int,
    hour: Int,
    minute: Int,
    second: Int,
): PlatformDateTime

expect fun currentPlatformDateTime(): PlatformDateTime

expect fun PlatformDateTime.dtYear(): Int
expect fun PlatformDateTime.dtMonthValue(): Int
expect fun PlatformDateTime.dtDayOfMonth(): Int
expect fun PlatformDateTime.dtHour(): Int
expect fun PlatformDateTime.dtMinute(): Int
expect fun PlatformDateTime.dtSecond(): Int
