package online.jahez.worker_mobile

import android.Manifest
import android.app.Notification
import android.app.PendingIntent
import android.provider.Settings
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.GeneralSecurityException
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

class MainActivity : FlutterActivity() {
    companion object {
        private var channel: MethodChannel? = null
        private const val requestCode = 950
        @JvmStatic fun received(id: String?) {
            Handler(Looper.getMainLooper()).post { channel?.invokeMethod("received", id) }
        }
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
    private var alertOwner: String? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "online.jahez.worker/app-info")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") result.notImplemented()
                else {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else {
                        @Suppress("DEPRECATION")
                        info.versionCode.toLong()
                    }
                    result.success(mapOf("version" to info.versionName, "build" to code.toString()))
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "online.jahez.worker/quick-pin")
            .setMethodCallHandler { call, result ->
                if (call.method != "derive" || Build.VERSION.SDK_INT < 26) {
                    result.notImplemented()
                } else {
                    deriveQuickPin(
                        call.argument<String>("pin"),
                        call.argument<ByteArray>("salt"),
                        call.argument<Int>("rounds"),
                        result
                    )
                }
            }
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "online.jahez.worker/staff-alerts")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> {
                    alertOwner = call.argument<String>("owner")
                    result.success(mapOf("sound" to settings.getBoolean("sound.$alertOwner", true)))
                }
                "sound" -> {
                    if (call.argument<String>("owner") == alertOwner) settings.edit().putBoolean("sound.$alertOwner", call.argument<Boolean>("enabled") != false).apply()
                    result.success(null)
                }
                "settings" -> {
                    val intent = if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    startActivity(intent)
                    result.success(null)
                }
                "present" -> { present(call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()); result.success(null) }
                "register" -> register(call.argument<Boolean>("ask") == true, result)
                "takeTap" -> {
                    val id = if (intent?.action == "${packageName}.STAFF_NOTIFICATION")
                        intent?.getStringExtra("notificationId") else null
                    if (id != null && alertOwner != null) {
                        val key = "seen.$alertOwner"
                        val seen = settings.getStringSet(key, emptySet())!!.toMutableSet()
                        seen.add(id)
                        settings.edit().putStringSet(key, seen.toList().takeLast(512).toSet()).apply()
                    }
                    intent?.removeExtra("notificationId")
                    result.success(id)
                }
                "clear" -> {
                    pending?.success(null)
                    pending = null
                    if (supported && settings.getBoolean("opted", false)) XiaomiRoute.clear(this)
                    alertOwner = null
                    settings.edit().remove("opted").apply()
                    lastRegistration = null
                    if (intent?.hasExtra("notificationId") == true) intent?.putExtra("notificationId", "")
                    manager.cancelAll()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun deriveQuickPin(
        pin: String?, salt: ByteArray?, rounds: Int?, result: MethodChannel.Result
    ) {
        if (pin == null || pin.length != 6 || pin.any { it !in '0'..'9' } ||
            salt?.size != 16 || rounds != 600_000
        ) {
            result.error("quick_pin_parameters", null, null)
            return
        }
        Thread {
            val spec = PBEKeySpec(pin.toCharArray(), salt, rounds, 256)
            try {
                val key = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                    .generateSecret(spec).encoded
                runOnUiThread { result.success(key) }
            } catch (_: GeneralSecurityException) {
                runOnUiThread { result.error("quick_pin_key", null, null) }
            } finally {
                spec.clearPassword()
            }
        }.start()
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
            val id = getString(R.string.jahez_xiaomi_channel_id).ifBlank { "staff_alerts" }
            manager.createNotificationChannel(NotificationChannel(id, applicationInfo.loadLabel(packageManager),
                NotificationManager.IMPORTANCE_DEFAULT))
            manager.createNotificationChannel(NotificationChannel(id + "_silent", "Jahez updates (silent)", NotificationManager.IMPORTANCE_LOW).apply { setSound(null, null) })
            if (manager.getNotificationChannel(id)?.importance == NotificationManager.IMPORTANCE_NONE) return status("denied")
        }
        if (!supported) return status("foreground")
        val now = SystemClock.elapsedRealtime()
        val token = XiaomiRoute.token(this)?.takeIf { it.isNotBlank() }
        if (lastRegistration == null || (token == null && now - lastRegistration!! >= 30000)) {
            lastRegistration = now
            XiaomiRoute.register(this)
        }
        result.success(mapOf("permission" to "allowed", "token" to token))
    }

    private fun present(args: Map<*, *>) {
        val owner = alertOwner ?: return
        if (args["owner"] != owner) return
        val id = args["id"] as? String ?: return
        val dedupe = args["dedupe"] as? String ?: id
        val seen = settings.getStringSet("seen.$owner", emptySet())!!.toMutableSet()
        if (seen.contains(dedupe) || seen.contains(id)) return
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 23 && manager.activeNotifications.any { it.tag == id }) return
        val audible = settings.getBoolean("sound.$owner", true) && args["sound"] != false
        val base = getString(R.string.jahez_xiaomi_channel_id).ifBlank { "staff_alerts" }
        val channelId = if (audible) base else base + "_silent"
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(base, "Jahez work alerts", NotificationManager.IMPORTANCE_DEFAULT))
            manager.createNotificationChannel(NotificationChannel(base + "_silent", "Jahez updates (silent)", NotificationManager.IMPORTANCE_LOW).apply { setSound(null, null) })
        }
        val tap = Intent(this, MainActivity::class.java).setAction("${packageName}.STAFF_NOTIFICATION")
            .putExtra("notificationId", id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pendingTap = PendingIntent.getActivity(this, id.hashCode(), tap, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId) else Notification.Builder(this)
        builder.setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle(args["title"] as? String ?: "Jahez")
            .setContentText(args["body"] as? String ?: "You have a warehouse update.").setAutoCancel(true)
            .setContentIntent(pendingTap).setOnlyAlertOnce(true)
        if (Build.VERSION.SDK_INT < 26 && audible) builder.setDefaults(Notification.DEFAULT_SOUND)
        manager.notify(id, id.hashCode(), builder.build())
        seen.add(dedupe)
        settings.edit().putStringSet("seen.$owner", seen.toList().takeLast(512).toSet()).apply()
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
