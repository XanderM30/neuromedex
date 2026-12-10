package com.example.neuromedex

import android.content.Context
import android.system.Os
import android.system.OsConstants

import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.file.Files
import java.security.MessageDigest

internal object CopiaSeguraApk {

    private const val BUFFER = 65536

    private const val MAXIMO_TAMANO = 536870912L

    private val formatoSha256 =
        Regex("[a-fA-F0-9]{64}")

    internal class Fallo(
        val codigo: String
    ) : Exception(codigo)

    fun <T> ejecutar(
        contexto: Context,
        ruta: String,
        version: Long,
        tamano: Long,
        sha256: String,
        operacion: (File) -> T
    ): T {

        if (
            tamano !in 1L..MAXIMO_TAMANO ||
            !formatoSha256.matches(sha256)
        ) {
            throw Fallo("ARGUMENTOS_INVALIDOS")
        }

        VerificacionApk.verificar(
            contexto,
            mapOf(
                "ruta" to ruta,
                "version_codigo" to version,
                "tamano_bytes" to tamano
            )
        )

        val raiz = contexto.cacheDir.canonicalFile

        val directorio = Files.createTempDirectory(
            raiz.toPath(),
            "neuromedx_apk_instalacion_"
        ).toFile()

        val copia = File(
            directorio,
            "descarga.part"
        )

        try {

            Os.chmod(directorio.path, 448)

            val digest =
                MessageDigest.getInstance("SHA-256")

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
                    throw Fallo("ARCHIVO_INVALIDO")
                }

                if (!copia.createNewFile()) {
                    throw Fallo("COPIA_NO_DISPONIBLE")
                }

                Os.chmod(copia.path, 384)

                FileOutputStream(copia).use { salida ->

                    val buffer = ByteArray(BUFFER)

                    while (true) {

                        val cantidad = entrada.read(buffer)

                        if (cantidad == -1) break

                        total += cantidad.toLong()

                        if (total > tamano) {
                            throw Fallo("TAMANO_INCORRECTO")
                        }

                        digest.update(buffer, 0, cantidad)

                        salida.write(buffer, 0, cantidad)
                    }

                    salida.fd.sync()
                }
            }

            if (total != tamano) {
                throw Fallo("TAMANO_INCORRECTO")
            }

            val calculado = digest.digest().joinToString("") {
                "%02x".format(it.toInt() and 0xff)
            }

            if (!calculado.equals(sha256, ignoreCase = true)) {
                throw Fallo("SHA256_INCORRECTO")
            }

            // Permiso de solo lectura para el propietario.
            Os.chmod(copia.path, 256)

            // Verificar la identidad de la copia que sera instalada.
            VerificacionApk.verificar(
                contexto,
                mapOf(
                    "ruta" to copia.absolutePath,
                    "version_codigo" to version,
                    "tamano_bytes" to tamano
                )
            )

            return operacion(copia)

        } finally {

            copia.delete()

            directorio.delete()
        }
    }
}