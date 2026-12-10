package com.example.neuromedex

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ResultReceiver

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val canal =
        "neuromedx/monitoreo_segundo_plano"

    private val manejador = Handler(Looper.getMainLooper())

    private var visible = false

    override fun onResume() {
        super.onResume()
        visible = true
    }

    override fun onPause() {
        visible = false
        super.onPause()
    }

    override fun onDestroy() {
        stopService(
            Intent(
                this,
                MonitoreoPulseraService::class.java
            )
        )

        super.onDestroy()
    }

    override fun configureFlutterEngine(
        flutterEngine: FlutterEngine
    ) {
        super.configureFlutterEngine(flutterEngine)

        AlmacenamientoActualizaciones.registrar(this, flutterEngine)
        VerificacionApk.registrar(this, flutterEngine)
        InstalacionApk.registrar(this, flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            canal
        ).setMethodCallHandler { llamada, resultado ->

            when (llamada.method) {
                "iniciar" -> iniciarServicio(resultado)

                "detener" -> {
                    stopService(
                        Intent(
                            this,
                            MonitoreoPulseraService::class.java
                        )
                    )

                    resultado.success(null)
                }

                "estado" -> {
                    resultado.success(
                        MonitoreoPulseraService.activo
                    )
                }

                else -> resultado.notImplemented()
            }
        }
    }

    private fun iniciarServicio(
        resultado: MethodChannel.Result
    ) {
        if (!visible) {
            resultado.error(
                "APP_NO_VISIBLE",
                "Abre NeuroMedX para iniciar el monitoreo.",
                null
            )
            return
        }

        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            resultado.error(
                "PERMISO_BLUETOOTH",
                "Se requiere permiso Bluetooth.",
                null
            )
            return
        }

        var respondido = false

        val tiempoLimite = Runnable {
            if (!respondido) {
                respondido = true

                stopService(
                    Intent(
                        this,
                        MonitoreoPulseraService::class.java
                    )
                )

                resultado.error(
                    "TIEMPO_AGOTADO",
                    "No se pudo confirmar el servicio.",
                    null
                )
            }
        }

        val receptor = object : ResultReceiver(manejador) {
            override fun onReceiveResult(
                codigo: Int,
                datos: Bundle?
            ) {
                if (respondido) return

                respondido = true

                manejador.removeCallbacks(tiempoLimite)

                if (codigo == 1) {
                    resultado.success(true)
                } else {
                    resultado.error(
                        "SERVICIO_NO_INICIADO",
                        "No fue posible iniciar el monitoreo.",
                        datos?.getString("error")
                    )
                }
            }
        }

        val solicitud = Intent(
            this,
            MonitoreoPulseraService::class.java
        ).apply {
            putExtra(
                MonitoreoPulseraService.EXTRA_RESULTADO,
                receptor
            )
        }

        try {
            manejador.postDelayed(
                tiempoLimite,
                10000L
            )

            if (
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
            ) {
                startForegroundService(solicitud)
            } else {
                startService(solicitud)
            }

        } catch (error: Exception) {
            if (!respondido) {
                respondido = true

                manejador.removeCallbacks(tiempoLimite)

                resultado.error(
                    "ERROR_FOREGROUND_SERVICE",
                    "No fue posible iniciar el servicio.",
                    error.javaClass.simpleName
                )
            }
        }
    }
}
