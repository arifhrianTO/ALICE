package com.example.alice_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val DEVICE_CHANNEL = "alice/device"
        private const val NOTIFICATION_CHANNEL_ID = "alice_notifications"
        private const val NOTIFICATION_CHANNEL_NAME = "Notifikasi ALICE"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Pastikan channel notifikasi sudah ada sebelum FCM mengirim pesan.
        ensureNotificationChannel()

        // Saluran "alice/device": dipakai DeviceReporter untuk membaca
        // suhu baterai, dan WeatherReadinessService untuk membaca status
        // notifikasi. Channel notifikasi dibuat di sini juga supaya FCM
        // punya tujuan yang jelas.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "batteryTemperature" -> {
                        val intent = registerReceiver(
                            null,
                            IntentFilter(Intent.ACTION_BATTERY_CHANGED)
                        )
                        val tenths = intent?.getIntExtra(
                            BatteryManager.EXTRA_TEMPERATURE,
                            Int.MIN_VALUE
                        ) ?: Int.MIN_VALUE

                        if (tenths == Int.MIN_VALUE) {
                            result.success(null)
                        } else {
                            result.success(tenths / 10.0)
                        }
                    }
                    "ensureNotificationChannel" -> {
                        ensureNotificationChannel()
                        result.success(true)
                    }
                    "notificationState" -> {
                        result.success(notificationState())
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Membuat satu channel untuk semua notifikasi ALICE.
    ///
    /// Android 8+ mewajibkan setiap notifikasi punya channel. Dengan satu
    /// channel, pengguna hanya perlu mengatur satu saklar "Notifikasi ALICE".
    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Peringatan cuaca dan informasi dari ALICE"
            enableVibration(true)
            setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
    }

    /// Status notifikasi yang dipakai WeatherReadinessService.
    ///
    /// enabled       : izin notifikasi aplikasi (Android 13+ / pengaturan HP)
    /// channelActive : channel "Notifikasi ALICE" tidak dimatikan
    private fun notificationState(): Map<String, Boolean> {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val enabled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            manager.areNotificationsEnabled()
        } else {
            // Sebelum Android 7 tidak ada API pemeriksaan; anggap aktif.
            true
        }

        val channelActive = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            // Sebelum Android 8 tidak ada channel.
            true
        } else {
            val channel = manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID)
            channel != null && channel.importance != NotificationManager.IMPORTANCE_NONE
        }

        return mapOf(
            "enabled" to enabled,
            "channelActive" to channelActive,
        )
    }
}
