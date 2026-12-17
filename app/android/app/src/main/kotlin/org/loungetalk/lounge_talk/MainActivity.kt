// SPDX-License-Identifier: AGPL-3.0-only
package org.loungetalk.lounge_talk

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "org.loungetalk/call")
            .setMethodCallHandler { call, result ->
                val service = Intent(this, CallService::class.java)
                when (call.method) {
                    "lanPermission" -> result.success(Build.VERSION.SDK_INT >= 37)
                    "stop" -> {
                        stopService(service)
                        result.success(null)
                    }
                    "start" -> {
                        service.putExtra("mic", call.arguments == true)
                        try {
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(service)
                            else startService(service)
                            result.success(null)
                        } catch (e: RuntimeException) {
                            // Android can disallow an upgrade while the app is backgrounded.
                            result.error("BACKGROUND", null, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

// Audio stays in Dart and liblounge_audio. The service only declares the call
// to Android and leaves a way back to it. No room or guest names are exposed.
class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        val channel = "voice"
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel,
                "LoungeTalk", NotificationManager.IMPORTANCE_LOW))
            Notification.Builder(this, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder.setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("LoungeTalk")
            .setCategory(Notification.CATEGORY_CALL)
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).build()
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val mic = if (intent?.getBooleanExtra("mic", false) == true)
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
                startForeground(1, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK or mic)
            } else {
                startForeground(1, notification)
            }
        } catch (e: SecurityException) {
            stopSelf()
        }
        return START_NOT_STICKY
    }
}
