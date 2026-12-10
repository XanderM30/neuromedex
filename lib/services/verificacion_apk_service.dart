import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/actualizacion_aplicacion.dart';

enum TipoErrorVerificacionApk {
  plataformaNoCompatible,
  argumentosInvalidos,
  rutaNoPermitida,
  tamanoIncorrecto,
  apkInvalido,
  paqueteIncorrecto,
  certificadoIncorrecto,
  firmaNoDisponible,
  firmaMultiple,
  versionIncorrecta,
  versionNoSuperior,
  paqueteInstaladoIncorrecto,
  certificadoInstaladoIncorrecto,
  archivoModificado,
  respuestaInvalida,
  noDisponible,
}

class VerificacionApkException implements Exception {
  final TipoErrorVerificacionApk tipo;

  const VerificacionApkException(this.tipo);

  @override
  String toString() => 'El APK no supero la verificacion de identidad.';
}

class IdentidadApkVerificada {
  final String paquete;
  final String certificadoSha256;
  final int versionCodigo;
  final int versionInstalada;
  final int tamanoBytes;

  const IdentidadApkVerificada._({
    required this.paquete,
    required this.certificadoSha256,
    required this.versionCodigo,
    required this.versionInstalada,
    required this.tamanoBytes,
  });
}

class VerificacionApkService {
  static const tiempoMaximo = Duration(seconds: 120);

  static const _canal = MethodChannel('neuromedx/verificacion_apk');

  final bool Function() _esAndroid;

  final Future<Object?> Function(Map<String, Object>) _verificar;

  VerificacionApkService({
    bool Function()? esAndroid,
    Future<Object?> Function(Map<String, Object>)? verificarNativo,
  }) : _esAndroid = esAndroid ?? _plataformaAndroid,
       _verificar = verificarNativo ?? _invocarNativo;

  static bool _plataformaAndroid() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Object?> _invocarNativo(Map<String, Object> argumentos) =>
      _canal.invokeMethod<Object?>('verificar', argumentos);

  static Never _rechazar(TipoErrorVerificacionApk tipo) {
    throw VerificacionApkException(tipo);
  }

  static TipoErrorVerificacionApk _clasificar(String codigo) =>
      switch (codigo) {
        'ARGUMENTOS_INVALIDOS' => TipoErrorVerificacionApk.argumentosInvalidos,
        'RUTA_NO_PERMITIDA' => TipoErrorVerificacionApk.rutaNoPermitida,
        'TAMANO_INCORRECTO' => TipoErrorVerificacionApk.tamanoIncorrecto,
        'APK_INVALIDO' => TipoErrorVerificacionApk.apkInvalido,
        'PAQUETE_INCORRECTO' => TipoErrorVerificacionApk.paqueteIncorrecto,
        'CERTIFICADO_INCORRECTO' =>
          TipoErrorVerificacionApk.certificadoIncorrecto,
        'FIRMA_NO_DISPONIBLE' => TipoErrorVerificacionApk.firmaNoDisponible,
        'FIRMA_MULTIPLE' => TipoErrorVerificacionApk.firmaMultiple,
        'VERSION_INCORRECTA' => TipoErrorVerificacionApk.versionIncorrecta,
        'VERSION_NO_SUPERIOR' => TipoErrorVerificacionApk.versionNoSuperior,
        'PAQUETE_INSTALADO_INCORRECTO' =>
          TipoErrorVerificacionApk.paqueteInstaladoIncorrecto,
        'CERTIFICADO_INSTALADO_INCORRECTO' =>
          TipoErrorVerificacionApk.certificadoInstaladoIncorrecto,
        'ARCHIVO_MODIFICADO' => TipoErrorVerificacionApk.archivoModificado,
        _ => TipoErrorVerificacionApk.noDisponible,
      };

  Future<IdentidadApkVerificada> verificar({
    required String ruta,
    required int versionEsperada,
    required int tamanoEsperado,
  }) async {
    if (!_esAndroid()) {
      _rechazar(TipoErrorVerificacionApk.plataformaNoCompatible);
    }

    if (versionEsperada < 1 ||
        versionEsperada > maximoCodigoVersion ||
        tamanoEsperado < 1 ||
        tamanoEsperado > maximoTamanoApk) {
      _rechazar(TipoErrorVerificacionApk.argumentosInvalidos);
    }

    final segmentos = ruta.split('/');

    if (!ruta.startsWith('/') ||
        ruta.length < 2 ||
        ruta.length > 4096 ||
        ruta.contains('\u0000') ||
        ruta.contains('\\') ||
        segmentos.length < 4 ||
        segmentos.skip(1).any((s) => s.isEmpty || s == '.' || s == '..') ||
        segmentos.last != 'descarga.part') {
      _rechazar(TipoErrorVerificacionApk.rutaNoPermitida);
    }

    final directorio = segmentos[segmentos.length - 2];

    final coincidencia = RegExp(
      r'neuromedx_apk_[A-Za-z0-9_-]+',
    ).matchAsPrefix(directorio);

    if (coincidencia == null || coincidencia.end != directorio.length) {
      _rechazar(TipoErrorVerificacionApk.rutaNoPermitida);
    }

    final Object? respuesta;

    try {
      respuesta = await _verificar({
        'ruta': ruta,
        'version_codigo': versionEsperada,
        'tamano_bytes': tamanoEsperado,
      }).timeout(tiempoMaximo);
    } on PlatformException catch (error) {
      _rechazar(_clasificar(error.code));
    } catch (_) {
      _rechazar(TipoErrorVerificacionApk.noDisponible);
    }

    const campos = {
      'paquete',
      'certificado_sha256',
      'version_codigo',
      'version_instalada',
      'tamano_bytes',
    };

    if (respuesta is! Map ||
        respuesta.length != campos.length ||
        !campos.every(respuesta.containsKey)) {
      _rechazar(TipoErrorVerificacionApk.respuestaInvalida);
    }

    final paquete = respuesta['paquete'];
    final certificado = respuesta['certificado_sha256'];
    final codigo = respuesta['version_codigo'];
    final instalada = respuesta['version_instalada'];
    final tamano = respuesta['tamano_bytes'];

    if (paquete is! String ||
        certificado is! String ||
        codigo is! int ||
        instalada is! int ||
        tamano is! int) {
      _rechazar(TipoErrorVerificacionApk.respuestaInvalida);
    }

    if (paquete != paqueteAndroidOficial) {
      _rechazar(TipoErrorVerificacionApk.paqueteIncorrecto);
    }

    if (certificado != certificadoAndroidOficial) {
      _rechazar(TipoErrorVerificacionApk.certificadoIncorrecto);
    }

    if (codigo != versionEsperada) {
      _rechazar(TipoErrorVerificacionApk.versionIncorrecta);
    }

    if (instalada < 1 || instalada > maximoCodigoVersion) {
      _rechazar(TipoErrorVerificacionApk.respuestaInvalida);
    }

    if (codigo <= instalada) {
      _rechazar(TipoErrorVerificacionApk.versionNoSuperior);
    }

    if (tamano != tamanoEsperado) {
      _rechazar(TipoErrorVerificacionApk.tamanoIncorrecto);
    }

    return IdentidadApkVerificada._(
      paquete: paquete,
      certificadoSha256: certificado,
      versionCodigo: codigo,
      versionInstalada: instalada,
      tamanoBytes: tamano,
    );
  }
}
