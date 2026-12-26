package com.mangrin.mangrin

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

class DownloadForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "mangrin_downloads"
        const val NOTIFICATION_ID = 41001

        const val ACTION_START_OR_UPDATE = "manga.grin.action.DOWNLOAD_UPDATE"
        const val ACTION_STOP = "manga.grin.action.DOWNLOAD_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val EXTRA_PROGRESS = "progress"
        const val EXTRA_MAX = "max"
        const val EXTRA_INDETERMINATE = "indeterminate"
        const val EXTRA_PAUSED = "paused"

        fun ensureChannels(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "Chapter Downloads",
                        NotificationManager.IMPORTANCE_LOW,
                    ).apply {
                        description = "Shows background chapter download progress and controls"
                        setShowBadge(false)
                    },
                )
            }
            if (nm.getNotificationChannel("mangrin_updates") == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        "mangrin_updates",
                        "Content Updates",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    ).apply {
                        description = "Notifications for tracked manga updates"
                    },
                )
            }
            if (nm.getNotificationChannel("mangrin_news") == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        "mangrin_news",
                        "News",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    ).apply {
                        description = "Notifications for editorial and industry news"
                    },
                )
            }
            if (nm.getNotificationChannel("mangrin_chapters") == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        "mangrin_chapters",
                        "New Chapters",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    ).apply {
                        description = "Notifications when tracked series release new chapters"
                    },
                )
            }
        }

        fun buildDownloadNotification(
            context: Context,
            title: String,
            body: String,
            progress: Int,
            max: Int,
            indeterminate: Boolean,
            paused: Boolean,
        ): Notification {
            ensureChannels(context)

            val openIntent = Intent(context, MainActivity::class.java).apply {
                action = "manga.grin.OPEN_DOWNLOADS_QUEUE"
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(
                    MainActivity.EXTRA_NOTIFICATION_PAYLOAD,
                    """{"type":"downloads_queue"}""",
                )
            }
            val openPending = PendingIntent.getActivity(
                context,
                100,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val toggleAction = if (paused) {
                DownloadNotificationReceiver.ACTION_RESUME
            } else {
                DownloadNotificationReceiver.ACTION_PAUSE
            }
            val toggleLabel = if (paused) "Resume" else "Pause"
            val togglePending = PendingIntent.getBroadcast(
                context,
                101,
                Intent(context, DownloadNotificationReceiver::class.java).apply {
                    action = toggleAction
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val cancelPending = PendingIntent.getBroadcast(
                context,
                102,
                Intent(context, DownloadNotificationReceiver::class.java).apply {
                    action = DownloadNotificationReceiver.ACTION_CANCEL
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            builder
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(title)
                .setContentText(body)
                .setContentIntent(openPending)
                .setOngoing(!paused)
                .setOnlyAlertOnce(true)
                .addAction(0, toggleLabel, togglePending)
                .addAction(0, "Cancel", cancelPending)

            if (max > 0) {
                builder.setProgress(max, progress.coerceIn(0, max), indeterminate)
            } else if (indeterminate) {
                builder.setProgress(0, 0, true)
            }

            return builder.build()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannels(this)
        when (intent?.action) {
            ACTION_STOP -> {
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Downloading chapters"
                val body = intent?.getStringExtra(EXTRA_BODY) ?: "Working in background..."
                val progress = intent?.getIntExtra(EXTRA_PROGRESS, 0) ?: 0
                val max = intent?.getIntExtra(EXTRA_MAX, 0) ?: 0
                val indeterminate = intent?.getBooleanExtra(EXTRA_INDETERMINATE, max <= 0) ?: true
                val paused = intent?.getBooleanExtra(EXTRA_PAUSED, false) ?: false

                val notification = buildDownloadNotification(
                    this,
                    title,
                    body,
                    progress,
                    max,
                    indeterminate,
                    paused,
                )
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        startForeground(
                            NOTIFICATION_ID,
                            notification,
                            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                        )
                    } else {
                        startForeground(NOTIFICATION_ID, notification)
                    }
                } catch (_: Exception) {
                    stopForegroundCompat()
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        stopForegroundCompat()
        super.onDestroy()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        DownloadNotificationReceiver.listener?.invoke("pause")
        stopForegroundCompat()
        stopSelf(startId)
    }

    @Suppress("DEPRECATION")
    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            stopForeground(true)
        }
    }
}
