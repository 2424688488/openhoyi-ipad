package io.openhoyi.protocol

import platform.Foundation.NSCalendar
import platform.Foundation.NSCalendarUnitDay
import platform.Foundation.NSCalendarUnitHour
import platform.Foundation.NSCalendarUnitMinute
import platform.Foundation.NSCalendarUnitMonth
import platform.Foundation.NSCalendarUnitSecond
import platform.Foundation.NSCalendarUnitYear
import platform.Foundation.NSDate

actual class PlatformDateTime(
    val year: Int,
    val monthValue: Int,
    val dayOfMonth: Int,
    val hour: Int,
    val minute: Int,
    val second: Int,
) {
    override fun equals(other: Any?): Boolean =
        other is PlatformDateTime &&
            year == other.year &&
            monthValue == other.monthValue &&
            dayOfMonth == other.dayOfMonth &&
            hour == other.hour &&
            minute == other.minute &&
            second == other.second

    override fun hashCode(): Int {
        var result = year
        result = 31 * result + monthValue
        result = 31 * result + dayOfMonth
        result = 31 * result + hour
        result = 31 * result + minute
        result = 31 * result + second
        return result
    }

    override fun toString(): String =
        "$year-$monthValue-$dayOfMonth $hour:$minute:$second"
}

actual fun platformDateTimeOf(
    year: Int,
    month: Int,
    dayOfMonth: Int,
    hour: Int,
    minute: Int,
    second: Int,
): PlatformDateTime = PlatformDateTime(year, month, dayOfMonth, hour, minute, second)

actual fun currentPlatformDateTime(): PlatformDateTime {
    val calendar = NSCalendar.currentCalendar
    val comps = calendar.components(
        NSCalendarUnitYear or NSCalendarUnitMonth or NSCalendarUnitDay or
            NSCalendarUnitHour or NSCalendarUnitMinute or NSCalendarUnitSecond,
        fromDate = NSDate(),
    )
    return PlatformDateTime(
        year = comps.year.toInt(),
        monthValue = comps.month.toInt(),
        dayOfMonth = comps.day.toInt(),
        hour = comps.hour.toInt(),
        minute = comps.minute.toInt(),
        second = comps.second.toInt(),
    )
}

actual fun PlatformDateTime.dtYear(): Int = year
actual fun PlatformDateTime.dtMonthValue(): Int = monthValue
actual fun PlatformDateTime.dtDayOfMonth(): Int = dayOfMonth
actual fun PlatformDateTime.dtHour(): Int = hour
actual fun PlatformDateTime.dtMinute(): Int = minute
actual fun PlatformDateTime.dtSecond(): Int = second
