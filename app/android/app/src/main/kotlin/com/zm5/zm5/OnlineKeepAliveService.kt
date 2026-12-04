package com.zm5.zm5

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

/**
 * 「有账号在线就保活」的前台服务。
 *
 * 为什么需要它：安卓会把退到后台的进程当「缓存进程」冻结（计时器不走、socket 收发停摆），
 * 长连接因此断掉。前台服务（带一条常驻通知）能让进程**不进**那一步 —— 心跳照回、连接
 * 不断、在线时长继续累计。Dart 侧经 `MethodChannel("zm5/keepalive")` 起停，见
 * `lib/platform/keep_alive.dart`。
 *
 * 类型用 **specialUse**（而不是 dataSync）：Android 15 起 `dataSync` 型前台服务在
 * 24 小时内累计只能跑 6 小时，到点系统强制停 —— 挂着过夜必断。`specialUse` 没有这个
 * 上限；用途说明写在 `AndroidManifest.xml` 的 `<property>` 里（侧载 APK 不走商店审核）。
 *
 * 另持两把锁，各管一摊：
 * - **PARTIAL_WAKE_LOCK**（CPU）：前台服务只保证进程不被冻结，CPU 灭屏后照样会睡，
 *   心跳定时器不走 = 服务端等不到回包就关连接。唤醒锁只保 CPU、不亮屏。
 * - **WifiLock**（射频）：CPU 醒着也没用，Wi-Fi 射频省电休眠时收不到包。安卓兼容性
 *   规范（CDD C-3-1）要求持有该锁时关闭 Wi-Fi 省电；HIGH_PERF 在新系统标记为过时，
 *   但 CDD 仍要求生效，故继续用它（没网线时拿到锁是空操作，不报错）。
 *
 * Doze 掐网仍需要用户把本应用加入电池优化白名单（设置页「允许后台联网」，App 会
 * 在起服务时自动弹一次系统框）。
 */
class OnlineKeepAliveService : Service() {

    companion object {
        private const val TAG = "Zm5KeepAlive"
        private const val CHANNEL_ID = "zm5_online"
        private const val NOTIF_ID = 4301
        private const val TITLE = "zm5日常助手 · 保持在线"
        private const val WAKE_TAG = "zm5:online-keepalive"
        private const val WIFI_TAG = "zm5:online-wifi"

        /** 当前实例（用于给 Dart 报「服务真的在前台吗」）。 */
        @Volatile
        private var instance: OnlineKeepAliveService? = null

        /** 最近一次 startForeground 失败的原因（成功时为 null）。 */
        @Volatile
        var lastStartError: String? = null
            private set

        fun isRunning(): Boolean = instance?.foreground == true

        fun wakeLockHeld(): Boolean = instance?.wakeLock?.isHeld == true

        fun wifiLockHeld(): Boolean = instance?.wifiLock?.isHeld == true

        /** 起服务（已经在跑时系统只会再走一次 onStartCommand，等于刷新通知）。 */
        fun start(ctx: Context) {
            val i = Intent(ctx, OnlineKeepAliveService::class.java)
            // 低于 API 26 没有 startForegroundService；ContextCompat 自己按版本选。
            ContextCompat.startForegroundService(ctx, i)
        }

        /** 停服务（没有在线账号 / 用户关掉开关 / 退出程序）。 */
        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, OnlineKeepAliveService::class.java))
        }
    }

    /** 只保 CPU、不亮屏。前台服务挡不住 CPU 睡眠，灭屏后心跳要靠它。 */
    private var wakeLock: PowerManager.WakeLock? = null

    /** 保 Wi-Fi 射频不休眠（灭屏收不到包时，就是它在起作用）。 */
    private var wifiLock: WifiManager.WifiLock? = null

    /** startForeground 成功后才为 true —— 「进程里有服务」不等于「系统认它是前台服务」。 */
    @Volatile
    private var foreground = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        acquireWakeLock()
        acquireWifiLock()
        // 必须在 onStartCommand 里 5 秒内把通知挂上，否则系统会判定 ANR / 直接杀掉。
        foreground = startAsForeground()
        if (!foreground) {
            // 起不来就退场：不留一条假通知和两把白拿的锁（Dart 侧会重试）。
            stopSelf()
            return START_NOT_STICKY
        }
        // **不用 START_STICKY**：进程被系统杀掉后就算把服务拉起来，Dart 那边（连接、
        // 在线账号）也全没了 —— 只会留下一条"保持在线"的假通知。谁改状态谁通知的规矩：
        // 由 Dart（`OnlineKeepAlive`）在下次有账号在线时重新起服务。
        return START_NOT_STICKY
    }

    /**
     * 用户从最近任务把应用划掉：Activity 销毁会连带销毁 Flutter 引擎（Dart 全停，
     * 连接必断）。此时服务再挂着只是白拿锁 + 显示假通知，直接停掉。
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "任务被划掉 → 停服务（Dart 已随 Activity 销毁，连接无法维持）")
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        Log.i(
            TAG,
            "服务结束（wakeLock=${wakeLock?.isHeld == true}, wifiLock=${wifiLock?.isHeld == true}）",
        )
        foreground = false
        releaseWakeLock()
        releaseWifiLock()
        instance = null
        super.onDestroy()
    }

    /** 持有到服务结束：只要还有账号在线，心跳就必须能按时发出去。 */
    @SuppressLint("WakelockTimeout")
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_TAG).apply {
                setReferenceCounted(false)
                acquire()
            }
            Log.i(TAG, "PARTIAL_WAKE_LOCK acquired")
        } catch (e: Exception) {
            wakeLock = null
            Log.w(TAG, "PARTIAL_WAKE_LOCK acquire failed", e)
        }
    }

    /** CPU 醒着但射频睡了，包照样收不到 —— 灭屏后台掉线缺的就是这把锁。 */
    @Suppress("DEPRECATION")
    private fun acquireWifiLock() {
        if (wifiLock?.isHeld == true) return
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wifiLock = wm.createWifiLock(
                WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                WIFI_TAG,
            ).apply {
                setReferenceCounted(false)
                acquire()
            }
            Log.i(TAG, "WifiLock acquired (HIGH_PERF)")
        } catch (e: Exception) {
            wifiLock = null
            Log.w(TAG, "WifiLock acquire failed", e)
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
                Log.i(TAG, "PARTIAL_WAKE_LOCK released")
            }
        } catch (e: Exception) {
            Log.w(TAG, "PARTIAL_WAKE_LOCK release failed", e)
        } finally {
            wakeLock = null
        }
    }

    private fun releaseWifiLock() {
        try {
            if (wifiLock?.isHeld == true) {
                wifiLock?.release()
                Log.i(TAG, "WifiLock released")
            }
        } catch (e: Exception) {
            Log.w(TAG, "WifiLock release failed", e)
        } finally {
            wifiLock = null
        }
    }

    /** 返回是否真的挂上了前台通知（失败原因留在 [lastStartError]）。 */
    private fun startAsForeground(): Boolean {
        val notification = buildNotification()
        return try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIF_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
                )
            } else {
                startForeground(NOTIF_ID, notification)
            }
            lastStartError = null
            Log.i(TAG, "startForeground ok (specialUse)")
            true
        } catch (e: Exception) {
            // Android 12+ 可能拒绝「从后台启动前台服务」：记下原因给 Dart 报，
            // 不再静默 stopSelf（那样 Dart 会以为保活成功）。
            lastStartError = e.toString()
            Log.e(TAG, "startForeground failed", e)
            false
        }
    }

    private fun buildNotification(): Notification {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(TITLE)
            .setContentText("切后台 / 锁屏时保持长连接，在线时长照常累计")
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            // Android 12+ 默认可能延迟 10 秒才把通知挂出来（这期间系统不全按前台服务
            // 对待）；要求立即显示。
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(open)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (mgr.getNotificationChannel(CHANNEL_ID) != null) return
        val ch = NotificationChannel(
            CHANNEL_ID,
            "后台保持在线",
            NotificationManager.IMPORTANCE_LOW,
        )
        ch.description = "有账号在线时保持连接用（关掉它不影响连接，只是通知栏不再显示）"
        ch.setShowBadge(false)
        mgr.createNotificationChannel(ch)
    }
}
