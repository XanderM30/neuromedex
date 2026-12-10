package com.example.neuromedex

import android.content.Context

internal object RecuperacionInstalacionApk {

    private val estadosActivos = setOf(
        "PREPARANDO",
        "ENVIADA",
        "PENDIENTE_CONFIRMACION",
        "CONFIRMACION_NO_DISPONIBLE",
        "RESULTADO_INCIERTO"
    )

    fun recuperar(
        contexto: Context
    ): Map<String, Any> {

        val preferencias = contexto.getSharedPreferences(
            EstadoInstalacionApk.PREFERENCIAS,
            Context.MODE_PRIVATE
        )

        val estado = preferencias.getString(
            EstadoInstalacionApk.CLAVE_ESTADO,
            "SIN_OPERACION"
        ) ?: "SIN_OPERACION"

        val idSesion = preferencias.getInt(
            EstadoInstalacionApk.CLAVE_SESION,
            -1
        )

        val versionEsperada = preferencias.getLong(
            EstadoInstalacionApk.CLAVE_VERSION,
            0L
        )

        val instalada = VerificacionApk.verificarInstalada(contexto)

        val gestor = contexto.packageManager.packageInstaller

        var sesionesRecuperadas = 0

        // PREPARANDO se persiste antes de crear la sesion.
        // ENVIADA se persiste antes de ejecutar commit().
        // Por ello no se abandonan sesiones ya enviadas.

        if (estado == "PREPARANDO") {

            val pendientes = gestor.mySessions

            for (sesion in pendientes) {

                if (
                    sesion.appPackageName != contexto.packageName
                ) {
                    continue
                }

                try {

                    gestor.abandonSession(
                        sesion.sessionId
                    )

                    sesionesRecuperadas++

                } catch (_: Exception) {
                    // Mantener el bloqueo si Android
                    // conserva una sesion pendiente.
                }
            }
        }

        val sesiones = gestor.mySessions

        val sesionExiste = sesiones.any {
            it.sessionId == idSesion
        }

        var estadoFinal = estado

        if (estado in estadosActivos ||
            estado == "INSTALACION_EXITOSA"
        ) {

            if (
                versionEsperada > 0L &&
                instalada == versionEsperada &&
                sesiones.isEmpty()
            ) {

                estadoFinal = "VERSION_INSTALADA_CONFIRMADA"

            } else if (
                versionEsperada > 0L &&
                instalada > versionEsperada &&
                sesiones.isEmpty()
            ) {

                estadoFinal = "VERSION_POSTERIOR_INSTALADA"

            } else if (
                estado == "PREPARANDO" &&
                sesiones.isEmpty()
            ) {

                estadoFinal = "PREPARACION_INTERRUMPIDA"

            } else if (
                estado in estadosActivos &&
                !sesionExiste &&
                sesiones.isEmpty()
            ) {

                estadoFinal = "RESULTADO_NO_CONFIRMADO"

            } else if (
                estado == "INSTALACION_EXITOSA" &&
                instalada != versionEsperada &&
                sesiones.isEmpty()
            ) {

                estadoFinal = "RESULTADO_NO_CONFIRMADO"
            }
        }

        if (estadoFinal != estado) {

            val guardado = EstadoInstalacionApk.guardar(
                contexto,
                idSesion,
                estadoFinal,
                preferencias.getInt(
                    EstadoInstalacionApk.CLAVE_CODIGO,
                    -1
                )
            )

            if (!guardado) {
                throw IllegalStateException(
                    "ESTADO_NO_PERSISTIDO"
                )
            }
        }

        return mapOf(
            "estado_anterior" to estado,
            "estado" to estadoFinal,
            "sesion_id" to idSesion,
            "sesion_existe" to sesionExiste,
            "sesiones_pendientes" to sesiones.size,
            "sesiones_recuperadas" to sesionesRecuperadas,
            "version_esperada" to versionEsperada,
            "version_instalada" to instalada,
            "puede_reintentar" to (
                estadoFinal !in estadosActivos &&
                sesiones.isEmpty()
            )
        )
    }
}