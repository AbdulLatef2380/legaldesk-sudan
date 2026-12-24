package com.legaldesk.sudan

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * مستقبل المنبه المحلي لعرض إشعارات LegalDesk Sudan:
 * - يتحقق من صلاحية POST_NOTIFICATIONS على Android 13+ (API 33)
 * - يضبط VISIBILITY_PRIVATE مع setPublicVersion لإخفاء أي تفاصيل حساسة على شاشة القفل (NFR-10)
 * - يتحقق من action المخصص لمنع الإطلاق العارض
 */
class AlarmReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != null && intent.action != AlarmChannelHandler.ACTION_TRIGGER_ALARM) {
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                return
            }
        }

        val alarmId = intent.getIntExtra(EXTRA_ALARM_ID, 0)
        AlarmStore.remove(context, alarmId)
        val title = intent.getStringExtra(EXTRA_TITLE) ?: "LegalDesk Sudan"
        val body = intent.getStringExtra(EXTRA_BODY)
            ?: "لديك تذكير محلي مستحق داخل التطبيق."

        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        // إعدادات القناة ثابتة بعد إنشائها، لذا قناة لكل تركيبة صوت/اهتزاز.
        val sound = intent.getBooleanExtra(EXTRA_SOUND, true)
        val vibrate = intent.getBooleanExtra(EXTRA_VIBRATE, true)
        val channelId = if (sound && vibrate) CHANNEL_ID else
            "${CHANNEL_ID}_s${if (sound) 1 else 0}v${if (vibrate) 1 else 0}"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "تذكيرات المهام والجلسات",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "تنبيهات محلية خاصة بمواعيد الجلسات والمهام القانونية"
                enableVibration(true)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PRIVATE
            }
            if (!sound) channel.setSound(null, null)
            channel.enableVibration(vibrate)
            manager.createNotificationChannel(channel)
        }

        val publicVersion = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("LegalDesk Sudan")
            .setContentText("لديك تنبيه محلي جديد.")
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()

        val notification = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setAutoCancel(true)
            .setDefaults(
                (if (sound) NotificationCompat.DEFAULT_SOUND else 0) or
                    (if (vibrate) NotificationCompat.DEFAULT_VIBRATE else 0),
            )
            .build()

        manager.notify(alarmId, notification)
    }

    companion object {
        const val CHANNEL_ID = "legaldesk_local_reminders"
        const val EXTRA_ALARM_ID = "alarmId"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_SOUND = "sound"
        const val EXTRA_VIBRATE = "vibrate"
    }
}
