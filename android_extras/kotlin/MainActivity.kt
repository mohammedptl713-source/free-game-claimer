package __PACKAGE__

import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.lootdrop/widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "updateWidget") {
                    try {
                        val title = call.argument<String>("title") ?: "LootDrop"
                        val subtitle = call.argument<String>("subtitle") ?: "Tap to check free games"
                        getSharedPreferences(LootDropWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                            .edit()
                            .putString("title", title)
                            .putString("subtitle", subtitle)
                            .apply()
                        LootDropWidgetProvider.updateAll(this)
                        result.success(true)
                    } catch (_: Throwable) {
                        result.success(false)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }
}
