package io.github.davekingdoms.homemade

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth needs a FragmentActivity to show the biometric prompt.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "openSecuritySettings") {
                    result.notImplemented()
                } else if (open(Settings.ACTION_SECURITY_SETTINGS) || open(Settings.ACTION_SETTINGS)) {
                    result.success(null)
                } else {
                    result.error("unavailable", null, null)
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

    private companion object {
        const val SETTINGS_CHANNEL = "io.github.davekingdoms.homemade/settings"
    }
}
