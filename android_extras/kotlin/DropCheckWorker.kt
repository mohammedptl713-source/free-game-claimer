package __PACKAGE__

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

class DropCheckWorker(
    appContext: Context,
    workerParams: WorkerParameters
) : Worker(appContext, workerParams) {

    override fun doWork(): Result {
        return try {
            val conn = URL("https://store-site-backend-static.ak.epicgames.com/freeGamesPromotions?locale=en-US&country=IN&allowCountries=IN")
                .openConnection() as HttpURLConnection
            conn.connectTimeout = 10000
            conn.readTimeout = 10000
            if (conn.responseCode != 200) return Result.retry()

            val body = conn.inputStream.bufferedReader().use { it.readText() }
            val elements = JSONObject(body)
                .getJSONObject("data")
                .getJSONObject("Catalog")
                .getJSONObject("searchStore")
                .getJSONArray("elements")

            val prefs = applicationContext.getSharedPreferences("lootdrop_bg_prefs", Context.MODE_PRIVATE)
            val seen = prefs.getStringSet("seen_ids", emptySet())?.toMutableSet() ?: mutableSetOf()
            val newTitles = mutableListOf<String>()

            for (i in 0 until elements.length()) {
                val item = elements.getJSONObject(i)
                val promos = item.optJSONObject("promotions")?.optJSONArray("promotionalOffers") ?: continue
                if (promos.length() == 0) continue
                val offers = promos.getJSONObject(0).optJSONArray("promotionalOffers") ?: continue
                var isFree = false
                for (j in 0 until offers.length()) {
                    val disc = offers.getJSONObject(j)
                        .optJSONObject("discountSetting")
                        ?.optInt("discountPercentage", 100) ?: 100
                    if (disc == 0) {
                        isFree = true
                        break
                    }
                }
                if (isFree) {
                    val id = item.optString("id", "")
                    val title = item.optString("title", "")
                    if (id.isNotEmpty() && title.isNotEmpty() && seen.add(id)) {
                        newTitles.add(title)
                    }
                }
            }

            if (newTitles.isNotEmpty()) {
                prefs.edit().putStringSet("seen_ids", seen).apply()
                sendNotification(
                    "New Free Game Drop!",
                    newTitles.joinToString(" • ")
                )
            }
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }

    private fun sendNotification(title: String, message: String) {
        val channelId = "free_games_channel"
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Free Game Alerts",
                NotificationManager.IMPORTANCE_HIGH
            )
            manager.createNotificationChannel(channel)
        }
        val intent = Intent(applicationContext, MainActivity::class.java)
        val pending = PendingIntent.getActivity(
            applicationContext,
            1003,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(applicationContext, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(message)
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        manager.notify(1003, notif)
    }
}
