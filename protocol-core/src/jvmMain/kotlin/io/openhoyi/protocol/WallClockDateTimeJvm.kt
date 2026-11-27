package io.openhoyi.protocol

import java.time.LocalDateTime

actual typealias PlatformDateTime = LocalDateTime

actual fun platformDateTimeOf(
    year: Int,
    month: Int,
    dayOfMonth: Int,
    hour: Int,
    minute: Int,
    second: Int,
): PlatformDateTime = LocalDateTime.of(year, month, dayOfMonth, hour, minute, second)

actual fun currentPlatformDateTime(): PlatformDateTime = LocalDateTime.now()

actual fun PlatformDateTime.dtYear(): Int = year
actual fun PlatformDateTime.dtMonthValue(): Int = monthValue
actual fun PlatformDateTime.dtDayOfMonth(): Int = dayOfMonth
actual fun PlatformDateTime.dtHour(): Int = hour
actual fun PlatformDateTime.dtMinute(): Int = minute
actual fun PlatformDateTime.dtSecond(): Int = second
