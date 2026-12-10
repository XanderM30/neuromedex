package com.example.neuromedex

import android.content.Context
import android.content.pm.PackageInstaller
import android.os.Build
import android.system.Os
import android.system.OsConstants

import java.io.FileInputStream
import java.security.MessageDigest

internal object SesionInstalacionApk {

    private const val PAQUETE =
        "com.example.neuromedex"

    private const val NOMBRE_APK = "base.apk"

    private const val MAXIMO_TAMANO = 536870912L

    private const val MAXIMO_VERSION = 2100000000L

    private const val BUFFER = 65536

    private val formatoSha256 =
        Regex("[a-fA-F0-9]{64}")

    internal class Fallo(
        val codigo: String
    ) : Exception(codigo)

    private fun rechazar(codigo: String): Nothing {
        throw Fallo(codigo)
    }

    private fun hexadecimal(bytes: ByteArray): String {
        val caracteres = "0123456789abcdef"

        return buildString(bytes.size * 2) {
            for (byte in bytes) {
                val valor = byte.toInt() and 0xff

                append(caracteres[valor ushr 4])
                append(caracteres[valor and 0x0f])
            }
        }
    }

    fun preparar(
        contexto: Context,
        ruta: String,
        version: Long,
        tamano: Long,
        sha256: String
    ): Int {

        if (
            version !in 1L..MAXIMO_VERSION ||
            tamano !in 1L..MAXIMO_TAMANO ||
            !formatoSha256.matches(sha256)
        ) {
            rechazar("ARGUMENTOS_INVALIDOS")
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            rechazar("ANDROID_NO_COMPATIBLE")
        }

        if (!contexto.packageManager.canRequestPackageInstalls()) {
            rechazar("PERMISO_NO_AUTORIZADO")
        }

        val espacioDisponible =
            android.os.StatFs(
                contexto.cacheDir.absolutePath
            ).availableBytes

        val margen = 32L * 1024L * 1024L

        val espacioRequerido = tamano * 2L + margen

        if (espacioDisponible < espacioRequerido) {
            rechazar("ESPACIO_INSUFICIENTE")
        }

        return CopiaSeguraApk.ejecutar(
            contexto,
            ruta,
            version,
            tamano,
            sha256
        ) { copia ->

            prepararCopiaVerificada(
                contexto,
                copia.absolutePath,
                version,
                tamano,
                sha256
            )
        }
    }

    private fun prepararCopiaVerificada(
        contexto: Context,
        ruta: String,
        version: Long,
        tamano: Long,
        sha256: String
    ): Int {

        if (
            version !in 1L..MAXIMO_VERSION ||
            tamano !in 1L..MAXIMO_TAMANO ||
            !formatoSha256.matches(sha256)
        ) {
            rechazar("ARGUMENTOS_INVALIDOS")
        }

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            rechazar("ANDROID_NO_COMPATIBLE")
        }

        if (!contexto.packageManager.canRequestPackageInstalls()) {
            rechazar("PERMISO_NO_AUTORIZADO")
        }

        val esperado = sha256.lowercase()

        val argumentos = mapOf(
            "ruta" to ruta,
            "version_codigo" to version,
            "tamano_bytes" to tamano
        )

        // Reutilizar todas las validaciones de identidad.
        VerificacionApk.verificar(
            contexto,
            argumentos
        )

        val gestor = contexto.packageManager.packageInstaller

        val parametros = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL
        )

        parametros.setAppPackageName(PAQUETE)
        parametros.setSize(tamano)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            parametros.setRequireUserAction(
                PackageInstaller.SessionParams.USER_ACTION_REQUIRED
            )
        }

        val idSesion = gestor.createSession(parametros)

        var preparada = false

        try {
            gestor.openSession(idSesion).use { sesion ->

                val digest = MessageDigest.getInstance("SHA-256")

                var total = 0L

                val descriptor = Os.open(
                    ruta,
                    OsConstants.O_RDONLY or
                        OsConstants.O_NOFOLLOW or
                        OsConstants.O_CLOEXEC,
                    0
                )

                FileInputStream(descriptor).use { entrada ->

                    val estado = Os.fstat(descriptor)

                    if (
                        !OsConstants.S_ISREG(estado.st_mode) ||
                        estado.st_size != tamano
                    ) {
                        rechazar("ARCHIVO_INVALIDO")
                    }

                    sesion.openWrite(
                        NOMBRE_APK,
                        0L,
                        tamano
                    ).use { salida ->

                        val buffer = ByteArray(BUFFER)

                        while (true) {
                            val cantidad = entrada.read(buffer)

                            if (cantidad == -1) break

                            total += cantidad.toLong()

                            if (total > tamano) {
                                rechazar("TAMANO_INCORRECTO")
                            }

                            digest.update(buffer, 0, cantidad)

                            salida.write(buffer, 0, cantidad)
                        }

                        if (total != tamano) {
                            rechazar("TAMANO_INCORRECTO")
                        }

                        if (
                            hexadecimal(digest.digest()) != esperado
                        ) {
                            rechazar("SHA256_INCORRECTO")
                        }

                        sesion.fsync(salida)
                    }
                }

                // Comprobar los bytes almacenados en la sesion.
                val digestSesion =
                    MessageDigest.getInstance("SHA-256")

                var totalSesion = 0L

                sesion.openRead(NOMBRE_APK).use { entrada ->

                    val buffer = ByteArray(BUFFER)

                    while (true) {
                        val cantidad = entrada.read(buffer)

                        if (cantidad == -1) break

                        totalSesion += cantidad.toLong()

                        if (totalSesion > tamano) {
                            rechazar("TAMANO_SESION_INCORRECTO")
                        }

                        digestSesion.update(
                            buffer,
                            0,
                            cantidad
                        )
                    }
                }

                if (totalSesion != tamano) {
                    rechazar("TAMANO_SESION_INCORRECTO")
                }

                if (
                    hexadecimal(digestSesion.digest()) != esperado
                ) {
                    rechazar("SHA256_SESION_INCORRECTO")
                }

                // Revalidar la identidad antes de entregar la sesion.
                VerificacionApk.verificar(
                    contexto,
                    argumentos
                )
            }

            preparada = true

            return idSesion

        } finally {

            if (!preparada) {
                try {
                    gestor.abandonSession(idSesion)
                } catch (_: Exception) {
                    // La recuperacion posterior debe revisar
                    // las sesiones pendientes.
                }
            }
        }
    }
}