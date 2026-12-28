package io.github.davekingdoms.homemade

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth needs a FragmentActivity to show the biometric prompt.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // "Nascondi il contenuto tra le app recenti" (I9) is on by default:
        // the app covers itself before Dart reads the choice of the device.
        setHideRecents(true)
        createNotificationChannels()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openSecuritySettings" ->
                        if (open(Settings.ACTION_SECURITY_SETTINGS) || open(Settings.ACTION_SETTINGS)) {
                            result.success(null)
                        } else {
                            result.error("unavailable", null, null)
                        }
                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "setNotificationChannel" -> {
                        val id = call.argument<String>("id")
                        val name = call.argument<String>("name")
                        if (id != null && name != null) {
                            setNotificationChannel(id, name, call.argument<Boolean>("on") == true)
                        }
                        result.success(null)
                    }
                    "appBuild" -> result.success(versionCode())
                    "appVersion" -> result.success(versionName())
                    "canHideRecents" -> result.success(canHideRecents())
                    "setHideRecents" -> {
                        setHideRecents(call.arguments as? Boolean ?: true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun open(action: String): Boolean = open(Intent(action))

    private fun open(intent: Intent): Boolean =
        try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }

    private fun versionName(): String? =
        try {
            packageManager.getPackageInfo(packageName, 0).versionName
        } catch (_: Exception) {
            null
        }

    private fun versionCode(): Long? =
        try {
            val info = packageManager.getPackageInfo(packageName, 0)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
        } catch (_: Exception) {
            null
        }

    // One channel for each switch of I11 (docs/spec/notifiche.md): the ids
    // are the ones the notify function sends. Creating them again only
    // updates the names. The ones of what is still being built come from
    // setNotificationChannel.
    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        getSystemService(NotificationManager::class.java).createNotificationChannels(
            listOf(
                "movements" to "Nuovi movimenti",
                "shared" to "Spese condivise",
                "month" to "Riassunto del mese",
                "spending" to "Categoria sopra il solito",
                "settlements" to "Conguagli e saldo iniziale",
                "banks" to "Banche",
                "household" to "Casa e membri",
                "categories" to "Categorie e tag",
                "updates" to "Aggiornamenti dell'app",
            ).map { (id, name) ->
                NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT)
            },
        )
    }

    private fun setNotificationChannel(id: String, name: String, on: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (on) {
            manager.createNotificationChannel(
                NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT),
            )
        } else {
            manager.deleteNotificationChannel(id)
        }
    }

    private fun openNotificationSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent =
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            if (open(intent)) return
        }
        open(Settings.ACTION_SETTINGS)
    }

    // setRecentsScreenshotEnabled covers the thumbnail without blocking the
    // screenshots, unlike FLAG_SECURE: only from Android 13.
    private fun canHideRecents(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

    private fun setHideRecents(hide: Boolean) {
        if (canHideRecents()) setRecentsScreenshotEnabled(!hide)
    }

    private companion object {
        const val SETTINGS_CHANNEL = "io.github.davekingdoms.homemade/settings"
    }
}
