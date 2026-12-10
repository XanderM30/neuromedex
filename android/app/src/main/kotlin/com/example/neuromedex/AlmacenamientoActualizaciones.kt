package com.example.neuromedex

import android.content.Context
import android.os.StatFs
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object AlmacenamientoActualizaciones {

    private const val CANAL =
        "neuromedx/almacenamiento_actualizaciones"

    fun registrar(
        contexto: Context,
        motor: FlutterEngine
    ) {
        val aplicacion = contexto.applicationContext

        MethodChannel(
            motor.dartExecutor.binaryMessenger,
            CANAL
        ).setMethodCallHandler { llamada, resultado ->

            when (llamada.method) {

                "consultar" -> {
                    try {
                        val directorio =
                            aplicacion.cacheDir.canonicalFile

                        val estadisticas =
                            StatFs(directorio.absolutePath)

                        resultado.success(
                            mapOf(
                                "directorio" to directorio.absolutePath,
                                "bytes_disponibles" to
                                    estadisticas.availableBytes
                            )
                        )

                    } catch (error: Exception) {
                        resultado.error(
                            "ALMACENAMIENTO_NO_DISPONIBLE",
                            "No fue posible consultar el almacenamiento.",
                            null
                        )
                    }
                }

                else -> resultado.notImplemented()
            }
        }
    }
}