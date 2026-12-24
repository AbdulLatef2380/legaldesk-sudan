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

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تذكيرات المهام والجلسات",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "تنبيهات محلية خاصة بمواعيد الجلسات والمهام القانونية"
                enableVibration(true)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PRIVATE
            }
            manager.createNotificationChannel(channel)
        }

        val publicVersion = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("LegalDesk Sudan")
            .setContentText("لديك تنبيه محلي جديد.")
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(title)
            .setContentText(body)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setAutoCancel(true)
            .build()

        manager.notify(alarmId, notification)
    }

    companion object {
        const val CHANNEL_ID = "legaldesk_local_reminders"
        const val EXTRA_ALARM_ID = "alarmId"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
    }
}
