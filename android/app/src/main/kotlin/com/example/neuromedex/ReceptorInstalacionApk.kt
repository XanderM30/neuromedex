package com.example.neuromedex

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

internal object EstadoInstalacionApk {

    const val ACCION =
        "com.example.neuromedex.RESULTADO_INSTALACION_APK"

    const val PREFERENCIAS =
        "neuromedx_instalacion_apk"

    const val CLAVE_SESION = "sesion_id"

    const val CLAVE_ESTADO = "estado"

    const val CLAVE_VERSION = "version_codigo"

    const val CLAVE_CODIGO = "codigo_android"

    const val CLAVE_FECHA = "fecha"

    const val CLAVE_TOKEN = "token_operacion"

    fun guardar(
        contexto: Context,
        sesion: Int,
        estado: String,
        codigo: Int
    ): Boolean {

        val preferencias = contexto.getSharedPreferences(
            PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        return preferencias.edit()
            .putInt(CLAVE_SESION, sesion)
            .putString(CLAVE_ESTADO, estado)
            .putInt(CLAVE_CODIGO, codigo)
            .putLong(
                CLAVE_FECHA,
                System.currentTimeMillis()
            )
            .commit()
    }
}

class ReceptorInstalacionApk : BroadcastReceiver() {

    override fun onReceive(
        contexto: Context,
        intent: Intent
    ) {

        if (intent.action != EstadoInstalacionApk.ACCION) {
            return
        }

        val pendiente = goAsync()

        val aplicacion = contexto.applicationContext

        val respuesta = Intent(intent)

        try {

            Thread {

                try {

                    CoordinadorInstalacionApk.sincronizar {

                        procesarResultado(
                            aplicacion,
                            respuesta
                        )
                    }

                } catch (error: Exception) {

                    android.util.Log.e(
                        "NeuroMedXInstalacion",
                        "Error al procesar resultado",
                        error
                    )

                } finally {

                    pendiente.finish()
                }

            }.start()

        } catch (error: Exception) {

            pendiente.finish()

            android.util.Log.e(
                "NeuroMedXInstalacion",
                "Error al iniciar procesamiento",
                error
            )
        }
    }

    private fun procesarResultado(
        contexto: Context,
        intent: Intent
    ) {

        if (
            intent.action != EstadoInstalacionApk.ACCION
        ) {
            return
        }

        val sesion = intent.getIntExtra(
            PackageInstaller.EXTRA_SESSION_ID,
            -1
        )

        if (sesion < 0) return

        val preferencias = contexto.getSharedPreferences(
            EstadoInstalacionApk.PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        val sesionEsperada = preferencias.getInt(
            EstadoInstalacionApk.CLAVE_SESION,
            -1
        )

        if (sesion != sesionEsperada) return

        val tokenEsperado = preferencias.getString(
            EstadoInstalacionApk.CLAVE_TOKEN,
            null
        ) ?: return

        val tokenRecibido = intent.getStringExtra(
            EstadoInstalacionApk.CLAVE_TOKEN
        )

        if (tokenRecibido != tokenEsperado) return

        if (!intent.hasExtra(PackageInstaller.EXTRA_STATUS)) {
            return
        }

        val estadoAnterior = preferencias.getString(
            EstadoInstalacionApk.CLAVE_ESTADO,
            ""
        )

        val codigo = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE
        )

        val estadosEnCurso = setOf(
            "ENVIADA",
            "PENDIENTE_CONFIRMACION",
            "CONFIRMACION_NO_DISPONIBLE",
            "RESULTADO_INCIERTO"
        )

        val resultadoTardio =
            estadoAnterior == "RESULTADO_NO_CONFIRMADO" &&
            codigo != PackageInstaller.STATUS_PENDING_USER_ACTION

        if (
            estadoAnterior !in estadosEnCurso &&
            !resultadoTardio
        ) {
            return
        }

        val estado = when (codigo) {

            PackageInstaller.STATUS_PENDING_USER_ACTION ->
                "PENDIENTE_CONFIRMACION"

            PackageInstaller.STATUS_SUCCESS ->
                "INSTALACION_EXITOSA"

            PackageInstaller.STATUS_FAILURE_ABORTED ->
                "INSTALACION_CANCELADA"

            PackageInstaller.STATUS_FAILURE_BLOCKED ->
                "INSTALACION_BLOQUEADA"

            PackageInstaller.STATUS_FAILURE_CONFLICT ->
                "CONFLICTO_INSTALACION"

            PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                "APK_INCOMPATIBLE"

            PackageInstaller.STATUS_FAILURE_INVALID ->
                "APK_INVALIDO"

            PackageInstaller.STATUS_FAILURE_STORAGE ->
                "ESPACIO_INSUFICIENTE"

            else ->
                "INSTALACION_FALLIDA"
        }

        val guardado = EstadoInstalacionApk.guardar(
            contexto,
            sesion,
            estado,
            codigo
        )

        if (!guardado) return

        if (
            codigo != PackageInstaller.STATUS_PENDING_USER_ACTION
        ) {
            ConfirmacionInstalacionApk.limpiar(
                sesion,
                tokenEsperado
            )
        }

        if (
            codigo ==
                PackageInstaller.STATUS_PENDING_USER_ACTION
        ) {

            @Suppress("DEPRECATION")
            val confirmacion = if (
                Build.VERSION.SDK_INT >=
                    Build.VERSION_CODES.TIRAMISU
            ) {
                intent.getParcelableExtra(
                    Intent.EXTRA_INTENT,
                    Intent::class.java
                )
            } else {
                intent.getParcelableExtra<Intent>(
                    Intent.EXTRA_INTENT
                )
            }

            if (confirmacion == null) {

                EstadoInstalacionApk.guardar(
                    contexto,
                    sesion,
                    "CONFIRMACION_NO_DISPONIBLE",
                    codigo
                )

                return
            }

            ConfirmacionInstalacionApk.registrar(
                sesion,
                tokenEsperado,
                confirmacion
            )
        }
    }
}