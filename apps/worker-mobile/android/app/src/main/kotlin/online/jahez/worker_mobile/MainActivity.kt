package online.jahez.worker_mobile

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private var channel: MethodChannel? = null
        private const val requestCode = 950
        @JvmStatic fun signal(event: String) {
            Handler(Looper.getMainLooper()).post { channel?.invokeMethod(event, null) }
        }
    }

    private val settings by lazy { getSharedPreferences("staff_alerts", MODE_PRIVATE) }
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val supported get() = XiaomiRoute.configured &&
        listOf(Build.MANUFACTURER, Build.BRAND).any { it.lowercase() in setOf("xiaomi","redmi","poco") }
    private var lastRegistration: Long? = null
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "online.jahez.worker/staff-alerts")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "register" -> register(call.argument<Boolean>("ask") == true, result)
                "takeTap" -> {
                    val id = if (intent?.action == "${packageName}.STAFF_NOTIFICATION")
                        intent?.getStringExtra("notificationId") else null
                    intent?.removeExtra("notificationId")
                    result.success(id)
                }
                "clear" -> {
                    pending?.success(null)
                    pending = null
                    if (supported && settings.getBoolean("opted", false)) XiaomiRoute.clear(this)
                    settings.edit().clear().apply()
                    lastRegistration = null
                    if (intent?.hasExtra("notificationId") == true) intent?.putExtra("notificationId", "")
                    manager.cancelAll()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        channel?.setMethodCallHandler(null)
        channel = null
        pending?.success(null)
        pending = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == "${packageName}.STAFF_NOTIFICATION") signal("tap")
    }

    private fun register(ask: Boolean, result: MethodChannel.Result) {
        fun status(value: String) = result.success(mapOf("permission" to value))
        if (!supported) return status("unavailable")
        if (ask) settings.edit().putBoolean("opted", true).apply()
        if (!settings.getBoolean("opted", false)) return status("unasked")
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            if (ask && pending == null) {
                pending = result
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), requestCode)
            } else status("denied")
            return
        }
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return status("denied")
        if (Build.VERSION.SDK_INT >= 26) {
            val id = getString(R.string.jahez_xiaomi_channel_id)
            manager.createNotificationChannel(NotificationChannel(id, applicationInfo.loadLabel(packageManager),
                NotificationManager.IMPORTANCE_DEFAULT))
            if (manager.getNotificationChannel(id)?.importance == NotificationManager.IMPORTANCE_NONE) return status("denied")
        }
        val now = SystemClock.elapsedRealtime()
        val token = XiaomiRoute.token(this)?.takeIf { it.isNotBlank() }
        if (lastRegistration == null || (token == null && now - lastRegistration!! >= 30000)) {
            lastRegistration = now
            XiaomiRoute.register(this)
        }
        result.success(mapOf("permission" to "allowed", "token" to token))
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == requestCode) {
            val result = pending
            pending = null
            if (result != null) register(false, result)
        }
    }
}
