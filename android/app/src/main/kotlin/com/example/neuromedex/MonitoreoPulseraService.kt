package com.example.neuromedex

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.ResultReceiver

class MonitoreoPulseraService : Service() {

    companion object {
        const val CANAL = "neuromedx_monitoreo_ble"
        const val NOTIFICACION_ID = 8307
        const val EXTRA_RESULTADO = "resultado_inicio"

        @Volatile
        var activo: Boolean = false
            private set
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun crearNotificacion(): Notification {
        val gestor = getSystemService(
            NotificationManager::class.java
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canal = NotificationChannel(
                CANAL,
                "Monitoreo de pulsera",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description =
                    "Continuidad del monitoreo Bluetooth"
                setShowBadge(false)
                lockscreenVisibility =
                    Notification.VISIBILITY_PRIVATE
            }

            gestor.createNotificationChannel(canal)
        }

        val abrir = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
        }

        val pendiente = PendingIntent.getActivity(
            this,
            NOTIFICACION_ID,
            abrir,
            PendingIntent.FLAG_UPDATE_CURRENT or
                PendingIntent.FLAG_IMMUTABLE
        )

        val constructor =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CANAL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }

        return constructor
            .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("Monitoreo de pulsera")
            .setContentText(
                "Servicio Bluetooth de NeuroMedX Connect"
            )
            .setContentIntent(pendiente)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
    }

    @Suppress("DEPRECATION")
    override fun onStartCommand(
        intent: Intent?,
        flags: Int,
        startId: Int
    ): Int {

        val resultado = if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
        ) {
            intent?.getParcelableExtra(
                EXTRA_RESULTADO,
                ResultReceiver::class.java
            )
        } else {
            intent?.getParcelableExtra<ResultReceiver>(
                EXTRA_RESULTADO
            )
        }

        try {
            val notificacion = crearNotificacion()

            if (
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
            ) {
                startForeground(
                    NOTIFICACION_ID,
                    notificacion,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                )
            } else {
                startForeground(
                    NOTIFICACION_ID,
                    notificacion
                )
            }

            activo = true

            resultado?.send(1, Bundle())

        } catch (error: Exception) {
            activo = false

            resultado?.send(
                0,
                Bundle().apply {
                    putString(
                        "error",
                        error.javaClass.simpleName
                    )
                }
            )

            stopSelf(startId)
        }

        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        detener()
        super.onTaskRemoved(rootIntent)
    }

    @Suppress("DEPRECATION")
    private fun detener() {
        activo = false

        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        ) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            stopForeground(true)
        }

        stopSelf()
    }

    override fun onDestroy() {
        activo = false

        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        ) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }

        super.onDestroy()
    }
}
