package com.tahmeel.downloader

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

/**
 * خدمة أمامية للتحميلات في الخلفية (المرحلة 5: التنفيذ الكامل).
 *
 * يملكها `YtdlpBridge`: تبدأ عند أول تحميل نشط، ويُحدَّث إشعارها
 * بنسبة التقدّم (بحد أقصى مرة/ثانية من الجسر)، وتتوقف عند فراغ كل
 * التحميلات. الإشعار دائم ويعرض عنوان التحميل الجاري ونسبته، مع زر
 * "إيقاف" يلغي التحميلات الجارية نظيفًا.
 *
 * إيقاف الخدمة (زر الإشعار، أو موتها من النظام) يلغي التحميلات
 * الجارية عبر `YtdlpBridge.cancelAllActive` — فيقتل الجسر العمليات
 * ويحذف ملفاتها الجزئية عبر مسار الإلغاء المعتاد.
 *
 * ملاحظات أندرويد:
 * - النوع `dataSync` (أندرويد 14+ يتطلب نوعًا معلنًا — معلن في
 *   AndroidManifest).
 * - بدء خدمة أمامية من الخلفية مقيّد في أندرويد 12+: أي استدعاء
 *   قد يفشل يُغلَّف بـ try/catch (التحميل يستمر دون خدمة كأفضل جهد).
 * - `startForeground` بالصيغة ثلاثية الوسائط (مع النوع) من API 29+؛
 *   الأقدم يستخدم الصيغة الثنائية.
 */
class DownloadForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "tahmeel_downloads"
        const val NOTIFICATION_ID = 1001
        const val ACTION_START = "com.tahmeel.downloader.action.START"
        const val ACTION_UPDATE = "com.tahmeel.downloader.action.UPDATE"
        const val ACTION_STOP = "com.tahmeel.downloader.action.STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_PROGRESS = "progress"
        const val EXTRA_ACTIVE_COUNT = "activeCount"

        /** يبدأ الخدمة (أول تحميل نشط) — من الجسر فقط. */
        fun start(context: Context, title: String, progress: Float) {
            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_PROGRESS, progress)
                putExtra(EXTRA_ACTIVE_COUNT, 1)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    @Suppress("DEPRECATION")
                    context.startService(intent)
                }
            } catch (_: Exception) {
                // بدء خدمة أمامية من الخلفية مقيّد (أندرويد 12+)؛
                // التحميل يستمر دون خدمة (قد يقتله النظام إن أُغلق التطبيق).
            }
        }

        /** يحدّث الإشعار (خدمة جارية أصلًا — startService آمن هنا). */
        fun update(
            context: Context,
            title: String,
            progress: Float,
            activeCount: Int,
        ) {
            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_PROGRESS, progress)
                putExtra(EXTRA_ACTIVE_COUNT, activeCount)
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
                // الخدمة ميتة غالبًا؛ لا شيء يُحدَّث.
            }
        }

        /** يوقف الخدمة (من الجسر عند فراغ التحميلات). */
        fun stop(context: Context) {
            val intent = Intent(context, DownloadForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
                // الخدمة ميتة غالبًا؛ لا شيء يُوقف.
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                YtdlpBridge.cancelAllActive()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START, ACTION_UPDATE -> {
                createNotificationChannel()
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "تحميل"
                val progress = intent.getFloatExtra(EXTRA_PROGRESS, 0f)
                val activeCount = intent.getIntExtra(EXTRA_ACTIVE_COUNT, 1)
                val notification = buildNotification(title, progress, activeCount)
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
                    // لا يمكن بدء خدمة أمامية من الخلفية (أندرويد 12+)؛
                    // أوقف الخدمة بدل تركها عالقة.
                    stopSelf()
                }
                return START_STICKY
            }
            else -> {
                // إعادة تشغيل لاصقة بعد قتل النظام بلا نيّة: لا تحميل
                // جارٍ (ماتت العمليات مع العملية) — أوقف نفسك.
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        // موت الخدمة يلغي التحميلات الجارية نظيفًا (الجسر يقتل
        // العمليات؛ الملفات الجزئية تُحذف عبر مسار الإلغاء).
        YtdlpBridge.cancelAllActive()
        super.onDestroy()
    }

    private fun buildNotification(
        title: String,
        progress: Float,
        activeCount: Int,
    ): Notification {
        val percent = progress.toInt().coerceIn(0, 100)
        val contentTitle =
            if (activeCount > 1) "جارٍ تحميل $activeCount ملفات" else title
        val contentText =
            if (activeCount > 1) "$title — $percent%" else "جارٍ التحميل… $percent%"
        val stopIntent = Intent(this, DownloadForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            0,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val openIntent = Intent(this, MainActivity::class.java)
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle(contentTitle)
            .setContentText(contentText)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setProgress(100, percent, false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "إيقاف",
                stopPending,
            )
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "التحميلات",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "إشعارات تقدّم التحميل"
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }
}
