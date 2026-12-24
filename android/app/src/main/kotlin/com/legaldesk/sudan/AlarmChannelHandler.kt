package com.legaldesk.sudan

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * ربط الجانب الأصلي في Android لقناة `com.legaldesk.sudan/alarms`
 * مع تحصين Android 12+ ضد:
 * - غياب package URI في نافذة إعدادات SCHEDULE_EXACT_ALARM
 * - SecurityException عند سحب الصلاحية في اللحظة الفاصلة قبل الجدولة
 * - إنشاء PendingIntent وهمي عند الإلغاء (استخدام FLAG_NO_CREATE)
 * - جدولة وقت في الماضي
 */
class AlarmChannelHandler(
    private val context: Context,
) : MethodChannel.MethodCallHandler {

    private val alarmManager: AlarmManager =
        context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL_NAME).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canScheduleExactAlarms" -> {
                result.success(canScheduleExact())
            }
            "openExactAlarmSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    try {
                        val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                            data = Uri.parse("package:${context.packageName}")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        context.startActivity(intent)
                    } catch (_: Exception) {
                        val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                            data = Uri.parse("package:${context.packageName}")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        context.startActivity(fallback)
                    }
                }
                result.success(null)
            }
            "scheduleReminder" -> {
                val alarmId = call.argument<Int>("alarmId")
                val triggerAt = call.argument<Long>("triggerAtEpochMillis")
                val title = call.argument<String>("title") ?: "LegalDesk Sudan"
                val body = call.argument<String>("body")
                    ?: "لديك تذكير محلي مستحق داخل التطبيق."

                if (alarmId == null || alarmId <= 0 || triggerAt == null) {
                    result.error(
                        "INVALID_ARGS",
                        "valid positive alarmId and triggerAtEpochMillis are required",
                        null,
                    )
                    return
                }
                if (triggerAt <= System.currentTimeMillis()) {
                    result.error(
                        "PAST_TIMESTAMP",
                        "لا يمكن جدولة منبه في وقت ماضٍ.",
                        null,
                    )
                    return
                }

                val sound = call.argument<Boolean>("sound") ?: true
                val vibrate = call.argument<Boolean>("vibrate") ?: true
                val pendingIntent =
                    buildPendingIntent(alarmId, title, body, create = true, sound, vibrate)
                    ?: run {
                        result.error("PENDING_INTENT_ERROR", "failed to create PendingIntent", null)
                        return
                    }

                AlarmStore.save(context, alarmId, triggerAt)

                if (canScheduleExact()) {
                    try {
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            triggerAt,
                            pendingIntent,
                        )
                        result.success(
                            mapOf(
                                "scheduled" to true,
                                "exact" to true,
                                "permissionRequired" to false,
                            ),
                        )
                        return
                    } catch (_: SecurityException) {
                        // سحب المستخدم الصلاحية أثناء التنفيذ: ننتقل بأمان للبديل غير الدقيق.
                    }
                }

                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAt,
                    pendingIntent,
                )
                result.success(
                    mapOf(
                        "scheduled" to true,
                        "exact" to false,
                        "permissionRequired" to true,
                    ),
                )
            }
            "cancelReminder" -> {
                val alarmId = call.argument<Int>("alarmId")
                if (alarmId != null && alarmId > 0) {
                    AlarmStore.remove(context, alarmId)
                    val existing = buildPendingIntent(alarmId, "", "", create = false)
                    if (existing != null) {
                        alarmManager.cancel(existing)
                        existing.cancel()
                    }
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun canScheduleExact(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager.canScheduleExactAlarms()
        } else {
            true
        }
    }

    private fun buildPendingIntent(
        alarmId: Int,
        title: String,
        body: String,
        create: Boolean,
        sound: Boolean = true,
        vibrate: Boolean = true,
    ): PendingIntent? {
        val intent = Intent(context, AlarmReceiver::class.java).apply {
            action = ACTION_TRIGGER_ALARM
            putExtra(AlarmReceiver.EXTRA_ALARM_ID, alarmId)
            putExtra(AlarmReceiver.EXTRA_TITLE, title)
            putExtra(AlarmReceiver.EXTRA_BODY, body)
            putExtra(AlarmReceiver.EXTRA_SOUND, sound)
            putExtra(AlarmReceiver.EXTRA_VIBRATE, vibrate)
        }
        val flags = if (create) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getBroadcast(context, alarmId, intent, flags)
    }

    companion object {
        const val CHANNEL_NAME = "com.legaldesk.sudan/alarms"
        const val ACTION_TRIGGER_ALARM = "com.legaldesk.sudan.ACTION_TRIGGER_ALARM"
    }
}
