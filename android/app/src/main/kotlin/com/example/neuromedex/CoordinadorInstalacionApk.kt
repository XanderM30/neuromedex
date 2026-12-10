package com.example.neuromedex

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

import java.util.UUID

internal object CoordinadorInstalacionApk {

    private val bloqueo = Any()

    internal fun <T> sincronizar(
        operacion: () -> T
    ): T = synchronized(bloqueo) {
        operacion()
    }

    private val estadosActivos = setOf(
        "PREPARANDO",
        "ENVIADA",
        "PENDIENTE_CONFIRMACION",
        "CONFIRMACION_NO_DISPONIBLE",
        "RESULTADO_INCIERTO"
    )

    internal class Fallo(
        val codigo: String
    ) : Exception(codigo)

    fun instalar(
        contexto: Context,
        ruta: String,
        version: Long,
        tamano: Long,
        sha256: String
    ): Map<String, Any> = synchronized(bloqueo) {

        val aplicacion = contexto.applicationContext

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            throw Fallo("ANDROID_NO_COMPATIBLE")
        }

        if (!aplicacion.packageManager.canRequestPackageInstalls()) {
            throw Fallo("PERMISO_NO_AUTORIZADO")
        }

        val preferencias = aplicacion.getSharedPreferences(
            EstadoInstalacionApk.PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        val estadoAnterior = preferencias.getString(
            EstadoInstalacionApk.CLAVE_ESTADO,
            ""
        )

        if (estadoAnterior in estadosActivos) {
            throw Fallo("INSTALACION_EN_CURSO")
        }

        val gestor = aplicacion.packageManager.packageInstaller

        // Evitar iniciar otra operacion si existe una sesion previa.
        if (gestor.mySessions.isNotEmpty()) {
            throw Fallo("SESIONES_PENDIENTES")
        }

        val token = UUID.randomUUID().toString()

        val registrado = preferencias.edit()
            .putInt(
                EstadoInstalacionApk.CLAVE_SESION,
                -1
            )
            .putString(
                EstadoInstalacionApk.CLAVE_ESTADO,
                "PREPARANDO"
            )
            .putLong(
                EstadoInstalacionApk.CLAVE_VERSION,
                version
            )
            .putString(
                EstadoInstalacionApk.CLAVE_TOKEN,
                token
            )
            .remove(
                EstadoInstalacionApk.CLAVE_CODIGO
            )
            .putLong(
                EstadoInstalacionApk.CLAVE_FECHA,
                System.currentTimeMillis()
            )
            .commit()

        if (!registrado) {
            throw Fallo("ESTADO_NO_PERSISTIDO")
        }

        var idSesion = -1

        var callback: PendingIntent? = null

        var commitIniciado = false

        try {

            idSesion = SesionInstalacionApk.preparar(
                aplicacion,
                ruta,
                version,
                tamano,
                sha256
            )

            val intent = Intent(
                aplicacion,
                ReceptorInstalacionApk::class.java
            ).apply {

                action = EstadoInstalacionApk.ACCION

                putExtra(
                    EstadoInstalacionApk.CLAVE_TOKEN,
                    token
                )
            }

            var banderas = PendingIntent.FLAG_UPDATE_CURRENT

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                banderas = banderas or PendingIntent.FLAG_MUTABLE
            }

            val pendiente = PendingIntent.getBroadcast(
                aplicacion,
                idSesion,
                intent,
                banderas
            )

            callback = pendiente

            val guardado = EstadoInstalacionApk.guardar(
                aplicacion,
                idSesion,
                "ENVIADA",
                -1
            )

            if (!guardado) {
                throw Fallo("ESTADO_NO_PERSISTIDO")
            }

            gestor.openSession(idSesion).use { sesion ->

                commitIniciado = true

                sesion.commit(
                    pendiente.intentSender
                )
            }

            return@synchronized mapOf(
                "sesion_id" to idSesion,
                "version_codigo" to version,
                "estado" to "SOLICITUD_ENVIADA"
            )

        } catch (error: Exception) {

            if (!commitIniciado) {

                var abandonada = true

                if (idSesion >= 0) {
                    try {
                        gestor.abandonSession(idSesion)
                    } catch (_: Exception) {
                        abandonada = false
                    }
                }

                callback?.cancel()

                EstadoInstalacionApk.guardar(
                    aplicacion,
                    idSesion,
                    if (abandonada) {
                        "PREPARACION_FALLIDA"
                    } else {
                        "RESULTADO_INCIERTO"
                    },
                    -1
                )

            } else {

                // No asumir que commit fallo definitivamente.
                // Android podria haber recibido la solicitud.

                throw Fallo("RESULTADO_INCIERTO")
            }

            throw error
        }
    }

    fun cancelarInstalacion(
        contexto: Context
    ): Map<String, Any> = synchronized(bloqueo) {

        val aplicacion = contexto.applicationContext

        val preferencias = aplicacion.getSharedPreferences(
            EstadoInstalacionApk.PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        val estado = preferencias.getString(
            EstadoInstalacionApk.CLAVE_ESTADO,
            "SIN_OPERACION"
        )

        if (estado !in estadosActivos) {
            throw Fallo("CANCELACION_NO_DISPONIBLE")
        }

        val idSesion = preferencias.getInt(
            EstadoInstalacionApk.CLAVE_SESION,
            -1
        )

        val token = preferencias.getString(
            EstadoInstalacionApk.CLAVE_TOKEN,
            null
        )

        if (idSesion < 0 || token.isNullOrBlank()) {
            throw Fallo("SESION_INVALIDA")
        }

        val gestor = aplicacion.packageManager.packageInstaller

        val sesion = gestor.mySessions.firstOrNull {
            it.sessionId == idSesion &&
                it.appPackageName == aplicacion.packageName
        }

        if (sesion == null) {
            return@synchronized RecuperacionInstalacionApk
                .recuperar(aplicacion)
        }

        try {

            gestor.abandonSession(idSesion)

        } catch (_: Exception) {

            throw Fallo("CANCELACION_NO_CONFIRMADA")
        }

        ConfirmacionInstalacionApk.limpiar(
            idSesion,
            token
        )

        // No declarar una cancelacion definitiva.
        // Android puede haber completado la instalacion.
        val guardado = EstadoInstalacionApk.guardar(
            aplicacion,
            idSesion,
            "RESULTADO_INCIERTO",
            -1
        )

        if (!guardado) {
            throw Fallo("ESTADO_NO_PERSISTIDO")
        }

        return@synchronized RecuperacionInstalacionApk
            .recuperar(aplicacion)
    }

    fun recuperarEstado(
        contexto: Context
    ): Map<String, Any> = synchronized(bloqueo) {

        RecuperacionInstalacionApk.recuperar(
            contexto.applicationContext
        )
    }

    fun consultarEstado(
        contexto: Context
    ): Map<String, Any> = synchronized(bloqueo) {

        val preferencias = contexto.getSharedPreferences(
            EstadoInstalacionApk.PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        return@synchronized mapOf(
            "sesion_id" to preferencias.getInt(
                EstadoInstalacionApk.CLAVE_SESION,
                -1
            ),
            "estado" to (
                preferencias.getString(
                    EstadoInstalacionApk.CLAVE_ESTADO,
                    "SIN_OPERACION"
                ) ?: "SIN_OPERACION"
            ),
            "version_codigo" to preferencias.getLong(
                EstadoInstalacionApk.CLAVE_VERSION,
                0L
            ),
            "codigo_android" to preferencias.getInt(
                EstadoInstalacionApk.CLAVE_CODIGO,
                -1
            ),
            "fecha" to preferencias.getLong(
                EstadoInstalacionApk.CLAVE_FECHA,
                0L
            )
        )
    }
}