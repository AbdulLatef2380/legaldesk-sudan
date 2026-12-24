package com.legaldesk.sudan

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * سجل المنبهات المجدولة خارج الخزينة المشفرة كي تُعاد جدولتها بعد إعادة التشغيل.
 * لا يحفظ سوى رقم المنبه ووقته؛ بلا عناوين أو أسماء (NFR-10).
 */
object AlarmStore {
    private const val PREFS = "legaldesk_alarms"

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun save(context: Context, alarmId: Int, triggerAt: Long) {
        prefs(context).edit().putLong(alarmId.toString(), triggerAt).apply()
    }

    fun remove(context: Context, alarmId: Int) {
        prefs(context).edit().remove(alarmId.toString()).apply()
    }

    fun rescheduleAll(context: Context) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for ((key, value) in prefs(context).all) {
            val alarmId = key.toIntOrNull() ?: continue
            val triggerAt = value as? Long ?: continue
            val intent = Intent(context, AlarmReceiver::class.java).apply {
                action = AlarmChannelHandler.ACTION_TRIGGER_ALARM
                putExtra(AlarmReceiver.EXTRA_ALARM_ID, alarmId)
            }
            val pending = PendingIntent.getBroadcast(
                context,
                alarmId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            // المنبه الذي فات أثناء إطفاء الجهاز ينطلق فوراً.
            val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                manager.canScheduleExactAlarms()
            try {
                if (exact) {
                    manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                } else {
                    manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
                }
            } catch (_: SecurityException) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pending)
            }
        }
    }
}
