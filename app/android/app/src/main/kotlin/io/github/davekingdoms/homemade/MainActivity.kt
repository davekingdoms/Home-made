package io.github.davekingdoms.homemade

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

    private fun open(action: String): Boolean =
        try {
            startActivity(Intent(action))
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
