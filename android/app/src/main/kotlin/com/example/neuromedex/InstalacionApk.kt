package com.example.neuromedex

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

internal object InstalacionApk {

    private const val CANAL =
        "neuromedx/instalacion_apk"

    private val formatoSha256 =
        Regex("[a-fA-F0-9]{64}")

    private const val MAXIMO_VERSION = 2100000000L

    private const val MAXIMO_TAMANO = 536870912L

    private fun entero(valor: Any?): Long? {
        return when (valor) {
            is Int -> valor.toLong()
            is Long -> valor
            else -> null
        }
    }

    fun registrar(
        actividad: Activity,
        motor: FlutterEngine
    ) {

        val aplicacion = actividad.applicationContext

        val mensajero =
            motor.dartExecutor.binaryMessenger

        val cola =
            mensajero.makeBackgroundTaskQueue()

        MethodChannel(
            mensajero,
            CANAL,
            StandardMethodCodec.INSTANCE,
            cola
        ).setMethodCallHandler { llamada, resultado ->

            try {

                when (llamada.method) {

                    "consultarPermiso" -> {

                        if (llamada.arguments != null) {
                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )
                        } else {
                            resultado.success(
                                permisoAutorizado(actividad)
                            )
                        }
                    }

                    "solicitarPermiso" -> {

                        if (llamada.arguments != null) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )

                        } else {

                            actividad.runOnUiThread {

                                try {

                                    if (
                                        actividad.isFinishing ||
                                        actividad.isDestroyed
                                    ) {

                                        resultado.error(
                                            "ACTIVIDAD_NO_DISPONIBLE",
                                            "Actividad no disponible.",
                                            null
                                        )

                                    } else if (
                                        Build.VERSION.SDK_INT <
                                            Build.VERSION_CODES.O
                                    ) {

                                        resultado.error(
                                            "ANDROID_NO_COMPATIBLE",
                                            "Version no compatible.",
                                            null
                                        )

                                    } else if (
                                        permisoAutorizado(actividad)
                                    ) {

                                        resultado.success("AUTORIZADO")

                                    } else {

                                        val intent = Intent(
                                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            Uri.parse(
                                                "package:${actividad.packageName}"
                                            )
                                        )

                                        actividad.startActivity(intent)

                                        resultado.success(
                                            "CONFIGURACION_ABIERTA"
                                        )
                                    }

                                } catch (_: Exception) {

                                    resultado.error(
                                        "CONFIGURACION_NO_DISPONIBLE",
                                        "No fue posible abrir la configuracion.",
                                        null
                                    )
                                }
                            }
                        }
                    }

                    "instalar" -> {

                        val datos =
                            llamada.arguments as? Map<*, *>

                        if (
                            datos == null ||
                            datos.keys != setOf(
                                "ruta",
                                "version_codigo",
                                "tamano_bytes",
                                "sha256"
                            )
                        ) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "Argumentos de instalacion invalidos.",
                                null
                            )

                            return@setMethodCallHandler
                        }

                        val ruta = datos["ruta"] as? String

                        val version =
                            entero(datos["version_codigo"])

                        val tamano =
                            entero(datos["tamano_bytes"])

                        val sha256 =
                            datos["sha256"] as? String

                        if (
                            ruta == null ||
                            ruta.length !in 2..4096 ||
                            !ruta.startsWith("/") ||
                            ruta.contains('\u0000') ||
                            version == null ||
                            version !in 1L..MAXIMO_VERSION ||
                            tamano == null ||
                            tamano !in 1L..MAXIMO_TAMANO ||
                            sha256 == null ||
                            !formatoSha256.matches(sha256)
                        ) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "Parametros de instalacion invalidos.",
                                null
                            )

                            return@setMethodCallHandler
                        }

                        resultado.success(
                            CoordinadorInstalacionApk.instalar(
                                aplicacion,
                                ruta,
                                version,
                                tamano,
                                sha256
                            )
                        )
                    }

                    "confirmarInstalacion" -> {

                        if (llamada.arguments != null) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )

                        } else {

                            actividad.runOnUiThread {

                                try {

                                    val preferencias =
                                        aplicacion.getSharedPreferences(
                                            EstadoInstalacionApk.PREFERENCIAS,
                                            android.content.Context.MODE_PRIVATE
                                        )

                                    val datos = preferencias.all

                                    val estado =
                                        datos[EstadoInstalacionApk.CLAVE_ESTADO]
                                            as? String

                                    val sesion =
                                        datos[EstadoInstalacionApk.CLAVE_SESION]
                                            as? Int

                                    val token =
                                        datos[EstadoInstalacionApk.CLAVE_TOKEN]
                                            as? String

                                    if (
                                        estado != "PENDIENTE_CONFIRMACION" &&
                                        estado != "CONFIRMACION_NO_DISPONIBLE"
                                    ) {

                                        resultado.error(
                                            "CONFIRMACION_NO_PENDIENTE",
                                            "No existe confirmacion pendiente.",
                                            null
                                        )

                                    } else if (
                                        sesion == null ||
                                        sesion < 0 ||
                                        token.isNullOrBlank()
                                    ) {

                                        resultado.error(
                                            "SESION_INVALIDA",
                                            "Sesion no disponible.",
                                            null
                                        )

                                    } else if (
                                        !permisoAutorizado(actividad)
                                    ) {

                                        resultado.error(
                                            "PERMISO_NO_AUTORIZADO",
                                            "Permiso no autorizado.",
                                            null
                                        )

                                    } else {

                                        val sesionExiste =
                                            aplicacion.packageManager
                                                .packageInstaller
                                                .mySessions
                                                .any {
                                                    it.sessionId == sesion &&
                                                    it.appPackageName ==
                                                        aplicacion.packageName
                                                }

                                        if (!sesionExiste) {

                                            resultado.error(
                                                "SESION_NO_DISPONIBLE",
                                                "Sesion no disponible.",
                                                null
                                            )

                                        } else {

                                            val respuesta =
                                                ConfirmacionInstalacionApk.abrir(
                                                    actividad,
                                                    sesion,
                                                    token
                                                )

                                            if (
                                                respuesta ==
                                                    "CONFIRMACION_SOLICITADA"
                                            ) {

                                                resultado.success(respuesta)

                                            } else {

                                                resultado.error(
                                                    respuesta,
                                                    "No fue posible abrir la confirmacion.",
                                                    null
                                                )
                                            }
                                        }
                                    }

                                } catch (_: Exception) {

                                    resultado.error(
                                        "CONFIRMACION_NO_DISPONIBLE",
                                        "No fue posible abrir la confirmacion.",
                                        null
                                    )
                                }
                            }
                        }
                    }

                    "cancelarInstalacion" -> {

                        if (llamada.arguments != null) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )

                        } else {

                            resultado.success(
                                CoordinadorInstalacionApk
                                    .cancelarInstalacion(aplicacion)
                            )
                        }
                    }

                    "recuperarEstado" -> {

                        if (llamada.arguments != null) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )

                        } else {

                            resultado.success(
                                CoordinadorInstalacionApk
                                    .recuperarEstado(aplicacion)
                            )
                        }
                    }

                    "consultarEstado" -> {

                        if (llamada.arguments != null) {

                            resultado.error(
                                "ARGUMENTOS_INVALIDOS",
                                "No se admiten argumentos.",
                                null
                            )

                        } else {

                            resultado.success(
                                CoordinadorInstalacionApk
                                    .consultarEstado(aplicacion)
                            )
                        }
                    }

                    else -> resultado.notImplemented()
                }

            } catch (error: VerificacionApk.Fallo) {

                resultado.error(
                    error.codigo,
                    "El APK no supero la verificacion.",
                    null
                )

            } catch (error: CopiaSeguraApk.Fallo) {

                resultado.error(
                    error.codigo,
                    "La copia segura fue rechazada.",
                    null
                )

            } catch (error: SesionInstalacionApk.Fallo) {

                resultado.error(
                    error.codigo,
                    "No fue posible preparar la sesion.",
                    null
                )

            } catch (error: CoordinadorInstalacionApk.Fallo) {

                resultado.error(
                    error.codigo,
                    "No fue posible completar la solicitud.",
                    null
                )

            } catch (_: Exception) {

                resultado.error(
                    "INSTALACION_NO_DISPONIBLE",
                    "No fue posible gestionar la instalacion.",
                    null
                )
            }
        }
    }

    private fun permisoAutorizado(
        actividad: Activity
    ): Boolean {

        return if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
        ) {
            actividad.packageManager
                .canRequestPackageInstalls()
        } else {
            false
        }
    }
}