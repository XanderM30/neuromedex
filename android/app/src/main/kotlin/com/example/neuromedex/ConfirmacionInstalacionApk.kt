package com.example.neuromedex

import android.app.Activity
import android.content.Intent
import android.os.Looper

internal object ConfirmacionInstalacionApk {

    private data class Solicitud(
        val sesion: Int,
        val token: String,
        val intent: Intent
    )

    private data class Identidad(
        val sesion: Int,
        val token: String
    )

    private var pendiente: Solicitud? = null

    private var abierta: Identidad? = null

    @Synchronized
    fun registrar(
        sesion: Int,
        token: String,
        intent: Intent
    ) {

        val identidad = Identidad(sesion, token)

        if (abierta == identidad) {
            return
        }

        pendiente = Solicitud(
            sesion,
            token,
            Intent(intent)
        )
    }

    @Synchronized
    fun limpiar(
        sesion: Int,
        token: String
    ) {

        val actual = pendiente

        if (
            actual != null &&
            actual.sesion == sesion &&
            actual.token == token
        ) {
            pendiente = null
        }

        if (abierta == Identidad(sesion, token)) {
            abierta = null
        }
    }

    @Synchronized
    fun abrir(
        actividad: Activity,
        sesion: Int,
        token: String
    ): String {

        if (
            Looper.myLooper() != Looper.getMainLooper()
        ) {
            return "HILO_NO_AUTORIZADO"
        }

        if (
            actividad.isFinishing ||
            actividad.isDestroyed ||
            !actividad.hasWindowFocus()
        ) {
            return "ACTIVIDAD_NO_DISPONIBLE"
        }

        val identidad = Identidad(sesion, token)

        if (abierta == identidad) {
            return "CONFIRMACION_YA_SOLICITADA"
        }

        val actual = pendiente
            ?: return "CONFIRMACION_NO_DISPONIBLE"

        if (
            actual.sesion != sesion ||
            actual.token != token
        ) {
            return "SESION_INVALIDA"
        }

        return try {

            actividad.startActivity(
                Intent(actual.intent)
            )

            abierta = identidad

            pendiente = null

            "CONFIRMACION_SOLICITADA"

        } catch (_: Exception) {

            "CONFIRMACION_NO_DISPONIBLE"
        }
    }
}