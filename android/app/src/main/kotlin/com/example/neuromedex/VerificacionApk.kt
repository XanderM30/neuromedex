package com.example.neuromedex

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.system.Os
import android.system.OsConstants

import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

import java.io.File
import java.security.MessageDigest

internal object VerificacionApk {

    private const val CANAL =
        "neuromedx/verificacion_apk"

    private const val PAQUETE =
        "com.example.neuromedex"

    private const val CERTIFICADO =
        "d94cc28d0c0d811e83ba428a9fa103bd3" +
        "da99ecf516a513db4ad4251d7a16f7a"

    private const val MAXIMO_VERSION = 2100000000L

    private const val MAXIMO_TAMANO = 536870912L

    private val nombreDirectorio =
        Regex("neuromedx_apk_[A-Za-z0-9_-]+")

    internal class Fallo(
        val codigo: String
    ) : Exception()

    private fun rechazar(codigo: String): Nothing {
        throw Fallo(codigo)
    }

    fun registrar(
        contexto: Context,
        motor: FlutterEngine
    ) {
        val aplicacion = contexto.applicationContext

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

            if (llamada.method != "verificar") {
                resultado.notImplemented()
            } else {
                try {
                    resultado.success(
                        verificar(
                            aplicacion,
                            llamada.arguments
                        )
                    )
                } catch (error: Fallo) {
                    resultado.error(
                        error.codigo,
                        "El APK no supero la verificacion.",
                        null
                    )
                } catch (_: Exception) {
                    resultado.error(
                        "VERIFICACION_NO_DISPONIBLE",
                        "No fue posible verificar el APK.",
                        null
                    )
                }
            }
        }
    }

    private fun entero(valor: Any?): Long? {
        return when (valor) {
            is Int -> valor.toLong()
            is Long -> valor
            else -> null
        }
    }

    private fun archivoPermitido(
        contexto: Context,
        ruta: String,
        tamano: Long
    ): File {

        if (
            ruta.length !in 2..4096 ||
            !ruta.startsWith("/") ||
            ruta.contains('\u0000')
        ) {
            rechazar("RUTA_NO_PERMITIDA")
        }

        val raiz =
            contexto.cacheDir.canonicalFile

        val archivo = File(ruta)

        val directorio =
            archivo.parentFile
                ?: rechazar("RUTA_NO_PERMITIDA")

        if (
            !archivo.isAbsolute ||
            archivo.name != "descarga.part" ||
            !nombreDirectorio.matches(directorio.name) ||
            directorio.parentFile != raiz ||
            archivo.canonicalFile != archivo.absoluteFile ||
            directorio.canonicalFile != directorio.absoluteFile
        ) {
            rechazar("RUTA_NO_PERMITIDA")
        }

        val estadoRaiz = Os.lstat(raiz.path)

        val estadoDirectorio =
            Os.lstat(directorio.path)

        val estadoArchivo =
            Os.lstat(archivo.path)

        if (
            !OsConstants.S_ISDIR(estadoRaiz.st_mode) ||
            !OsConstants.S_ISDIR(estadoDirectorio.st_mode) ||
            !OsConstants.S_ISREG(estadoArchivo.st_mode)
        ) {
            rechazar("RUTA_NO_PERMITIDA")
        }

        if (
            estadoArchivo.st_size != tamano ||
            archivo.length() != tamano
        ) {
            rechazar("TAMANO_INCORRECTO")
        }

        return archivo
    }

    @Suppress("DEPRECATION")
    private fun banderasFirma(): Int {
        return if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        ) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
    }

    @Suppress("DEPRECATION")
    private fun codigoVersion(
        informacion: PackageInfo
    ): Long {
        return if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        ) {
            informacion.longVersionCode
        } else {
            informacion.versionCode.toLong()
        }
    }

    @Suppress("DEPRECATION")
    private fun certificado(
        informacion: PackageInfo
    ): String {

        val firmas = if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
        ) {
            val datos =
                informacion.signingInfo
                    ?: rechazar("FIRMA_NO_DISPONIBLE")

            if (datos.hasMultipleSigners()) {
                rechazar("FIRMA_MULTIPLE")
            }

            datos.apkContentsSigners
        } else {
            informacion.signatures
        }

        if (firmas == null || firmas.size != 1) {
            rechazar("FIRMA_NO_DISPONIBLE")
        }

        val bytes = MessageDigest
            .getInstance("SHA-256")
            .digest(firmas[0].toByteArray())

        val hexadecimal = "0123456789abcdef"

        return buildString(64) {
            for (byte in bytes) {
                val valor = byte.toInt() and 0xff

                append(hexadecimal[valor ushr 4])
                append(hexadecimal[valor and 0x0f])
            }
        }
    }

    @Suppress("DEPRECATION")
    internal fun verificarInstalada(
        contexto: Context
    ): Long {

        if (contexto.packageName != PAQUETE) {
            rechazar("PAQUETE_INSTALADO_INCORRECTO")
        }

        val informacion = contexto.packageManager
            .getPackageInfo(
                contexto.packageName,
                banderasFirma()
            )

        if (informacion.packageName != PAQUETE) {
            rechazar("PAQUETE_INSTALADO_INCORRECTO")
        }

        if (certificado(informacion) != CERTIFICADO) {
            rechazar("CERTIFICADO_INSTALADO_INCORRECTO")
        }

        val version = codigoVersion(informacion)

        if (version !in 1L..MAXIMO_VERSION) {
            rechazar("VERSION_INSTALADA_INVALIDA")
        }

        return version
    }

    @Suppress("DEPRECATION")
    internal fun verificar(
        contexto: Context,
        argumentos: Any?
    ): Map<String, Any> {

        val datos = argumentos as? Map<*, *>
            ?: rechazar("ARGUMENTOS_INVALIDOS")

        if (
            datos.keys != setOf(
                "ruta",
                "version_codigo",
                "tamano_bytes"
            )
        ) {
            rechazar("ARGUMENTOS_INVALIDOS")
        }

        val ruta = datos["ruta"] as? String
            ?: rechazar("ARGUMENTOS_INVALIDOS")

        val versionEsperada =
            entero(datos["version_codigo"])
                ?: rechazar("ARGUMENTOS_INVALIDOS")

        val tamanoEsperado =
            entero(datos["tamano_bytes"])
                ?: rechazar("ARGUMENTOS_INVALIDOS")

        if (
            versionEsperada !in 1L..MAXIMO_VERSION ||
            tamanoEsperado !in 1L..MAXIMO_TAMANO
        ) {
            rechazar("ARGUMENTOS_INVALIDOS")
        }

        if (contexto.packageName != PAQUETE) {
            rechazar("PAQUETE_INSTALADO_INCORRECTO")
        }

        val archivo = archivoPermitido(
            contexto,
            ruta,
            tamanoEsperado
        )

        val estadoInicial = Os.lstat(archivo.path)

        val gestor = contexto.packageManager

        val candidato = gestor.getPackageArchiveInfo(
            archivo.path,
            banderasFirma()
        ) ?: rechazar("APK_INVALIDO")

        if (candidato.packageName != PAQUETE) {
            rechazar("PAQUETE_INCORRECTO")
        }

        val firmaCandidato = certificado(candidato)

        if (firmaCandidato != CERTIFICADO) {
            rechazar("CERTIFICADO_INCORRECTO")
        }

        val versionCandidato =
            codigoVersion(candidato)

        if (versionCandidato != versionEsperada) {
            rechazar("VERSION_INCORRECTA")
        }

        val instalada = gestor.getPackageInfo(
            contexto.packageName,
            banderasFirma()
        )

        if (instalada.packageName != PAQUETE) {
            rechazar("PAQUETE_INSTALADO_INCORRECTO")
        }

        if (certificado(instalada) != CERTIFICADO) {
            rechazar("CERTIFICADO_INSTALADO_INCORRECTO")
        }

        val versionInstalada =
            codigoVersion(instalada)

        if (
            versionInstalada !in 1L..MAXIMO_VERSION ||
            versionCandidato <= versionInstalada
        ) {
            rechazar("VERSION_NO_SUPERIOR")
        }

        archivoPermitido(
            contexto,
            ruta,
            tamanoEsperado
        )

        val estadoFinal = Os.lstat(archivo.path)

        if (
            estadoInicial.st_dev != estadoFinal.st_dev ||
            estadoInicial.st_ino != estadoFinal.st_ino ||
            estadoInicial.st_size != estadoFinal.st_size ||
            estadoInicial.st_mtime != estadoFinal.st_mtime ||
            estadoInicial.st_ctime != estadoFinal.st_ctime
        ) {
            rechazar("ARCHIVO_MODIFICADO")
        }

        return mapOf(
            "paquete" to candidato.packageName,
            "certificado_sha256" to firmaCandidato,
            "version_codigo" to versionCandidato,
            "version_instalada" to versionInstalada,
            "tamano_bytes" to tamanoEsperado
        )
    }
}
