package com.taskman.taskman

import android.Manifest
import android.app.ActivityManager
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.TrafficStats
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.SystemClock
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    private var sharingChannel: MethodChannel? = null
    private var clipboardManager: ClipboardManager? = null

    private val clipboardListener = ClipboardManager.OnPrimaryClipChangedListener {
        val text = clipboardManager?.primaryClip
            ?.takeIf { it.itemCount > 0 }
            ?.getItemAt(0)
            ?.text
            ?.toString()
        sharingChannel?.invokeMethod("phoneClipboardChanged", text)
    }

    override fun configureFlutterEngine(e: FlutterEngine) {
        super.configureFlutterEngine(e)
        sharingChannel = MethodChannel(e.dartExecutor.binaryMessenger, "taskman/sharing")
        sharingChannel?.setMethodCallHandler { call, res ->
            when (call.method) {
                "startSharing" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 47821)
                    }
                    TaskmanForegroundService.start(this)
                    registerClipboardListener()
                    res.success(null)
                }
                "stopSharing" -> {
                    unregisterClipboardListener()
                    TaskmanForegroundService.stop(this)
                    res.success(null)
                }
                else -> res.notImplemented()
            }
        }
        MethodChannel(e.dartExecutor.binaryMessenger, "taskman/stats").setMethodCallHandler { call, res ->
            when (call.method) {
                "stats" -> res.success(stats())
                "apps" -> res.success(apps())
                "openSettings" -> {
                    val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:" + call.argument<String>("pkg")))
                    i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(i)
                    res.success(null)
                }
                else -> res.notImplemented()
            }
        }
    }

    private fun registerClipboardListener() {
        clipboardManager = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboardManager?.addPrimaryClipChangedListener(clipboardListener)
    }

    private fun unregisterClipboardListener() {
        clipboardManager?.removePrimaryClipChangedListener(clipboardListener)
        clipboardManager = null
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        sharingChannel?.invokeMethod("stopSharing", null)
        unregisterClipboardListener()
        TaskmanForegroundService.stop(this)
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        sharingChannel?.invokeMethod("stopSharing", null)
        unregisterClipboardListener()
        TaskmanForegroundService.stop(this)
        super.onDestroy()
    }

    private fun stats(): Map<String, Any> {
        val mi = ActivityManager.MemoryInfo()
        (getSystemService(ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mi)
        val sf = StatFs(Environment.getDataDirectory().path)
        val b = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val (swapTotal, swapFree) = swapMemory()
        val rx = TrafficStats.getTotalRxBytes()
        val tx = TrafficStats.getTotalTxBytes()
        val networkSampleTime = SystemClock.elapsedRealtimeNanos()
        val lvl = b?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = b?.getIntExtra(BatteryManager.EXTRA_SCALE, 0) ?: 0
        val batteryPercent = if (lvl >= 0 && scale > 0) (lvl * 100 / scale).coerceIn(0, 100) else -1
        return mapOf(
            "ramTotal" to mi.totalMem, "ramFree" to mi.availMem,
            "swapTotal" to swapTotal, "swapFree" to swapFree,
            "diskTotal" to sf.totalBytes, "diskFree" to sf.availableBytes,
            "battery" to batteryPercent,
            "batteryTemp" to (b?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1) / 10.0,
            "charging" to ((b?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0),
            "cpuFrequency" to cpuFrequency(),
            "rx" to rx, "tx" to tx, "networkSampleTime" to networkSampleTime
        )
    }

    private fun swapMemory(): Pair<Long, Long> {
        return try {
            val lines = File("/proc/meminfo").readLines()
            fun valueBytes(name: String): Long? = lines
                .firstOrNull { it.startsWith("$name:") }
                ?.substringAfter(':')
                ?.trim()
                ?.substringBefore(' ')
                ?.toLongOrNull()
                ?.times(1024)

            val total = valueBytes("SwapTotal")
            val free = valueBytes("SwapFree")
            if (total == null || free == null || free > total) -1L to -1L else total to free
        } catch (_: IOException) {
            -1L to -1L
        } catch (_: SecurityException) {
            -1L to -1L
        }
    }

    // Android blocks /proc/stat for apps, so this reports clock frequency, not CPU utilization.
    private fun cpuFrequency(): Int {
        var sum = 0.0
        var n = 0
        for (i in 0 until Runtime.getRuntime().availableProcessors()) {
            try {
                val d = "/sys/devices/system/cpu/cpu$i/cpufreq/"
                val cur = File(d + "scaling_cur_freq").readText().trim().toDouble()
                val max = File(d + "cpuinfo_max_freq").readText().trim().toDouble()
                if (max > 0) {
                    sum += (cur / max).coerceIn(0.0, 1.0)
                    n++
                }
            } catch (_: Exception) {}
        }
        return if (n == 0) -1 else (sum / n * 100).toInt()
    }

    private fun apps(): List<Map<String, String>> {
        val pm = packageManager
        return pm.getInstalledApplications(0)
            .filter { pm.getLaunchIntentForPackage(it.packageName) != null }
            .map { mapOf("name" to pm.getApplicationLabel(it).toString(), "pkg" to it.packageName) }
            .sortedBy { it["name"]!!.lowercase() }
    }
}
