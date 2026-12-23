package com.mangrin.mangrin

import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class DownloadNotificationReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_PAUSE = "manga.grin.action.DOWNLOAD_PAUSE"
        const val ACTION_RESUME = "manga.grin.action.DOWNLOAD_RESUME"
        const val ACTION_CANCEL = "manga.grin.action.DOWNLOAD_CANCEL"

        @Volatile
        var listener: ((String) -> Unit)? = null
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        val action = when (intent?.action) {
            ACTION_PAUSE -> "pause"
            ACTION_RESUME -> "resume"
            ACTION_CANCEL -> "cancel"
            else -> return
        }
        val activeListener = listener
        if (activeListener != null) {
            activeListener.invoke(action)
            if (action == "cancel" && context != null) stopDownloadService(context)
            return
        }
        // No Flutter engine attached (e.g. task swiped away): never leave the
        // foreground service running with dead notification actions.
        if (context != null) stopDownloadService(context)
    }

    private fun stopDownloadService(context: Context) {
        try {
            context.stopService(Intent(context, DownloadForegroundService::class.java))
        } catch (_: Exception) {
        }
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(DownloadForegroundService.NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }
}
