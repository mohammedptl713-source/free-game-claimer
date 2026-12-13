package __PACKAGE__

import android.content.Context
import android.os.Bundle
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        scheduleBackgroundDropCheck()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.lootdrop/widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "updateWidget") {
                    val title = call.argument<String>("title") ?: "LootDrop"
                    val subtitle = call.argument<String>("subtitle") ?: "Tap to check free games"
                    getSharedPreferences(LootDropWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
                        .edit()
                        .putString("title", title)
                        .putString("subtitle", subtitle)
                        .apply()
                    LootDropWidgetProvider.updateAll(this)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun scheduleBackgroundDropCheck() {
        val constraints = Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        val request = PeriodicWorkRequestBuilder<DropCheckWorker>(6, TimeUnit.HOURS)
            .setConstraints(constraints)
            .build()
        WorkManager.getInstance(this).enqueueUniquePeriodicWork(
            "lootdrop_periodic_drop_check",
            ExistingPeriodicWorkPolicy.KEEP,
            request
        )
    }
}
