package com.zm5.zm5

import android.Manifest
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Dart ↔ 原生的小通道：**只管后台保活**（`zm5/keepalive`）。
 *
 * 方法：
 * - `start`   起前台服务（有账号在线时由 `OnlineKeepAlive` 调）；
 * - `stop`    停（没有在线账号 / 用户关掉开关 / 退出程序）；
 * - `status`  查真实状态：服务在跑吗 / 两把锁 / 通知 / 电池白名单 / 后台流量 / 网络类型。
 *             服务是异步起的，`start` 返回 true 只代表"请求发出去了"，真相看这里；
 * - `batteryIgnored` / `requestBattery` 电池优化白名单（Doze 会掐后台网络，前台服务不豁免）；
 * - `requestNotifications` 通知权限：没问过就弹系统框，选过"不再询问"则开通知设置页；
 * - `openBackgroundData` 打开本应用的"忽略数据限制"页（API 24+）；
 * - `brand` 厂商名（`Build.MANUFACTURER`，Dart 侧据此选菜单路径文案）；
 * - `openAutoStart` 跳厂商的"后台启动 / 自启动"页，逐条候选、失败退应用详情页。
 *   厂商没有公开接口，**读不到到底开没开** —— 这里只负责把用户送过去。
 *
 * 原生侧**不做业务判断**（谁在线、该不该保活全在 Dart），这里只执行。
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "zm5/keepalive"
        private const val LOG_CHANNEL = "zm5/logshare"
        private const val REQ_NOTIFICATION = 4301
        private const val KEY_NOTIF_ASKED = "notif_asked"

        /**
         * 厂商「后台启动 / 自启动」页面的候选（包名 to Activity）。
         *
         * 各家系统升级经常改页面路径，也可能换了包名 —— 逐条尝试，
         * 全失败再退到本应用详情页。页面不存在 / 未导出都按失败处理。
         */
        private val AUTO_START_PAGES = listOf(
            // 荣耀 / 华为（MagicOS / EMUI）
            "com.hihonor.systemmanager" to
                "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.hihonor.systemmanager" to
                "com.hihonor.systemmanager.optimize.process.ProtectActivity",
            "com.huawei.systemmanager" to
                "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
            "com.huawei.systemmanager" to
                "com.huawei.systemmanager.optimize.process.ProtectActivity",
            // 小米 / 红米
            "com.miui.securitycenter" to
                "com.miui.permcenter.autostart.AutoStartManagementActivity",
            // OPPO / 一加 / 真我
            "com.coloros.safecenter" to
                "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.coloros.safecenter" to
                "com.coloros.safecenter.startupapp.StartupAppListActivity",
            "com.oppo.safe" to
                "com.oppo.safe.permission.startup.StartupAppListActivity",
            // OPPO 的耗电管理（自启动页不存在时的后备）
            "com.coloros.oppoguardelf" to
                "com.coloros.powermanager.fuelgaue.PowerUsageModelActivity",
            // vivo / iQOO
            "com.vivo.permissionmanager" to
                "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.iqoo.secure" to
                "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity",
            // 三星
            "com.samsung.android.lool" to
                "com.samsung.android.sm.ui.battery.BatteryActivity",
            // 魅族 / 联想 / 华硕
            "com.meizu.safe" to "com.meizu.safe.security.ShowAppSecActivity",
            "com.lenovo.security" to
                "com.lenovo.security.purebackground.PureBackgroundActivity",
            "com.asus.mobilemanager" to
                "com.asus.mobilemanager.powersaver.PowerSaverSettings",
        )
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        // 通知权限不在这里要：起服务后 Dart 会查真实状态，只对缺的弹框
                        // （这里再要一次会和那次请求撞车，可能弹出两个系统框）。
                        try {
                            OnlineKeepAliveService.start(this)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "stop" -> {
                        OnlineKeepAliveService.stop(this)
                        result.success(null)
                    }

                    "status" -> result.success(
                        mapOf(
                            "running" to OnlineKeepAliveService.isRunning(),
                            "wakeLock" to OnlineKeepAliveService.wakeLockHeld(),
                            "wifiLock" to OnlineKeepAliveService.wifiLockHeld(),
                            "startError" to OnlineKeepAliveService.lastStartError,
                            "notifications" to notificationsEnabled(),
                            "batteryIgnored" to isBatteryIgnored(),
                            "dataRestricted" to isDataRestricted(),
                            "backgroundRestricted" to isBackgroundRestricted(),
                            "network" to networkType(),
                        ),
                    )

                    "batteryIgnored" -> result.success(isBatteryIgnored())

                    "requestBattery" -> {
                        requestBatteryExemption()
                        result.success(null)
                    }

                    "requestNotifications" -> {
                        requestOrOpenNotifications()
                        result.success(null)
                    }

                    "openBackgroundData" -> {
                        openBackgroundDataSettings()
                        result.success(null)
                    }

                    "brand" -> result.success(Build.MANUFACTURER ?: "")

                    "openAutoStart" -> result.success(openAutoStart())

                    else -> result.notImplemented()
                }
            }

        // 日志导出分享：把日志（含上一份 .1）加头部信息后用系统分享面板发出去。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LOG_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "shareLog" -> {
                        val path = call.argument<String>("path")
                        val prevPath = call.argument<String>("prevPath")
                        val version = call.argument<String>("version")
                        try {
                            result.success(shareLog(path, prevPath, version))
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// 生成带头部信息的临时日志文件，并用 FileProvider + ACTION_SEND 分享。
    /// 文件不存在返回 false；原生侧不做业务判断，只执行。
    private fun shareLog(path: String?, prevPath: String?, version: String?): Boolean {
        if (path == null) return false
        val src = File(path)
        if (!src.exists()) return false

        val stampFmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US)
        val stamp = stampFmt.format(Date())
        val body = StringBuilder()
        body.append("// zm5 日志导出\n")
        body.append("// 应用版本: ${version ?: "?"}\n")
        body.append("// 设备型号: ${Build.MANUFACTURER} ${Build.MODEL}\n")
        body.append("// Android: ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})\n")
        body.append("// 导出时间: $stamp\n")
        body.append("// ------------------------------------------------\n\n")

        val prev = if (prevPath == null) null else File(prevPath)
        if (prev != null && prev.exists()) {
            body.append("// ===== 上一份日志（.1）=====\n")
            body.append(prev.readText())
            body.append("\n// ===== 当前日志 =====\n")
        }
        body.append(src.readText())

        val outDir = File(cacheDir, "logshare")
        outDir.mkdirs()
        val fileFmt = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US)
        val outFile = File(outDir, "zm5_log_${fileFmt.format(Date())}.txt")
        outFile.writeText(body.toString())

        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", outFile)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "zm5日志 ${fileFmt.format(Date())}")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "导出 / 分享日志"))
        return true
    }

    // ------------------------------------------------------------------ 状态

    private fun notificationsEnabled(): Boolean {
        if (Build.VERSION.SDK_INT < 24) return true
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.areNotificationsEnabled()
    }

    private fun isBatteryIgnored(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    /** 省流量 / 后台流量限制：ENABLED = 本应用被限制后台联网。 */
    private fun isDataRestricted(): Boolean {
        if (Build.VERSION.SDK_INT < 24) return false
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        return cm.restrictBackgroundStatus ==
            ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
    }

    /** 应用信息里的「限制后台运行」（Android 9+，部分国产系统没有这一项）。 */
    private fun isBackgroundRestricted(): Boolean {
        if (Build.VERSION.SDK_INT < 28) return false
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        return am.isBackgroundRestricted
    }

    private fun networkType(): String {
        if (Build.VERSION.SDK_INT < 23) return "unknown"
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val caps = cm.getNetworkCapabilities(cm.activeNetwork ?: return "none")
            ?: return "none"
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cell"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "vpn"
            else -> "other"
        }
    }

    // ------------------------------------------------------------------ 授权

    /**
     * 通知：优先弹系统框；用户选过「不再询问」时系统不会再弹，只能开通知设置页。
     * 权限已给但通知总开关被关掉，也走设置页。
     */
    private fun requestOrOpenNotifications() {
        val granted = Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) {
            openNotificationSettings()
            return
        }
        val prefs = getPreferences(MODE_PRIVATE)
        val asked = prefs.getBoolean(KEY_NOTIF_ASKED, false)
        val canAskAgain = shouldShowRequestPermissionRationale(
            Manifest.permission.POST_NOTIFICATIONS,
        )
        if (asked && !canAskAgain) {
            openNotificationSettings()
            return
        }
        prefs.edit().putBoolean(KEY_NOTIF_ASKED, true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFICATION)
    }

    private fun openNotificationSettings() {
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                startActivity(
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                )
            } else {
                openAppDetails()
            }
        } catch (e: Exception) {
            openAppDetails()
        }
    }

    private fun openBackgroundDataSettings() {
        if (Build.VERSION.SDK_INT >= 24) {
            try {
                startActivity(
                    Intent(
                        Settings.ACTION_IGNORE_BACKGROUND_DATA_RESTRICTIONS_SETTINGS,
                        Uri.parse("package:$packageName"),
                    ),
                )
                return
            } catch (e: Exception) {
                // 个别系统没有这一页 → 退应用详情页。
            }
        }
        openAppDetails()
    }

    private fun openAppDetails(): Boolean = try {
        startActivity(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:$packageName"),
            ),
        )
        true
    } catch (ignored: Exception) {
        false
    }

    /**
     * 打开厂商的「后台启动 / 自启动」页；没有直达页就退到本应用详情页。
     * 返回 `startup` / `details` / `failed`，Dart 侧只用来给用户一句状态。
     */
    private fun openAutoStart(): String {
        for ((pkg, cls) in AUTO_START_PAGES) {
            try {
                startActivity(
                    Intent().apply {
                        component = ComponentName(pkg, cls)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    },
                )
                return "startup"
            } catch (e: Exception) {
                // 页面不存在 / 未导出：试下一个候选
            }
        }
        return if (openAppDetails()) "details" else "failed"
    }

    private fun requestBatteryExemption() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        if (isBatteryIgnored()) return
        try {
            // 直接弹「允许后台运行」的系统框（比跳设置列表少几步）。
            startActivity(
                Intent(
                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                    Uri.parse("package:$packageName"),
                ),
            )
        } catch (e: Exception) {
            openAppDetails()
        }
    }
}
