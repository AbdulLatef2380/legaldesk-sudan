package com.legaldesk.sudan

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * يعيد جدولة المنبهات بعد إعادة تشغيل الجهاز دون فك أي خزينة.
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            AlarmStore.rescheduleAll(context)
        }
    }
}
