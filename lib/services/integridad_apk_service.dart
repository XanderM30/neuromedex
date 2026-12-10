import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/actualizacion_aplicacion.dart';

enum TipoErrorIntegridadApk {
  sha256Invalido,
  tamanoInvalido,
  archivoInexistente,
  archivoNoPermitido,
  longitudIncorrecta,
  huellaIncorrecta,
  lectura,
  archivoModificado,
  cancelada,
}

class IntegridadApkException implements Exception {
  final TipoErrorIntegridadApk tipo;

  const IntegridadApkException(this.tipo);

  @override
  String toString() =>
      'No fue posible verificar la integridad de la actualizacion.';
}

class ResultadoIntegridadApk {
  final String ruta;
  final int tamanoBytes;
  final String sha256Calculado;

  const ResultadoIntegridadApk._({
    required this.ruta,
    required this.tamanoBytes,
    required this.sha256Calculado,
  });
}

class IntegridadApkService {
  static final _formatoSha256 = RegExp(r'[0-9a-f]{64}');

  static bool _sha256Valido(String valor) {
    if (valor.length != 64) {
      return false;
    }

    final coincidencia = _formatoSha256.matchAsPrefix(valor);

    return coincidencia != null && coincidencia.end == valor.length;
  }

  Future<void> _comprobarArchivo(String ruta) async {
    final padre = File(ruta).parent;

    final tipoPadre = await FileSystemEntity.type(
      padre.path,
      followLinks: false,
    );

    if (tipoPadre == FileSystemEntityType.notFound) {
      throw const IntegridadApkException(
        TipoErrorIntegridadApk.archivoInexistente,
      );
    }

    if (tipoPadre != FileSystemEntityType.directory) {
      throw const IntegridadApkException(
        TipoErrorIntegridadApk.archivoNoPermitido,
      );
    }

    final tipo = await FileSystemEntity.type(ruta, followLinks: false);

    if (tipo == FileSystemEntityType.notFound) {
      throw const IntegridadApkException(
        TipoErrorIntegridadApk.archivoInexistente,
      );
    }

    if (tipo != FileSystemEntityType.file) {
      throw const IntegridadApkException(
        TipoErrorIntegridadApk.archivoNoPermitido,
      );
    }
  }

  void _comprobarCancelacion(bool Function()? cancelada) {
    if (cancelada?.call() ?? false) {
      throw const IntegridadApkException(TipoErrorIntegridadApk.cancelada);
    }
  }

  Stream<List<int>> _leerBloques(
    File archivo,
    int tamanoEsperado,
    bool Function()? cancelada,
  ) async* {
    var recibidos = 0;

    _comprobarCancelacion(cancelada);

    await for (final bloque in archivo.openRead()) {
      _comprobarCancelacion(cancelada);
      if (bloque.length > tamanoEsperado - recibidos) {
        throw const IntegridadApkException(
          TipoErrorIntegridadApk.longitudIncorrecta,
        );
      }

      recibidos += bloque.length;

      yield bloque;

      _comprobarCancelacion(cancelada);
    }

    _comprobarCancelacion(cancelada);

    if (recibidos != tamanoEsperado) {
      throw const IntegridadApkException(
        TipoErrorIntegridadApk.longitudIncorrecta,
      );
    }
  }

  Future<ResultadoIntegridadApk> verificar({
    required String ruta,
    required int tamanoEsperado,
    required String sha256Esperado,
    bool Function()? cancelada,
  }) async {
    if (!_sha256Valido(sha256Esperado)) {
      throw const IntegridadApkException(TipoErrorIntegridadApk.sha256Invalido);
    }

    if (tamanoEsperado < 1 || tamanoEsperado > maximoTamanoApk) {
      throw const IntegridadApkException(TipoErrorIntegridadApk.tamanoInvalido);
    }

    try {
      _comprobarCancelacion(cancelada);

      await _comprobarArchivo(ruta);

      final archivo = File(ruta);

      final antes = await archivo.stat();

      _comprobarCancelacion(cancelada);

      if (antes.size != tamanoEsperado) {
        throw const IntegridadApkException(
          TipoErrorIntegridadApk.longitudIncorrecta,
        );
      }

      final digest = await sha256
          .bind(_leerBloques(archivo, tamanoEsperado, cancelada))
          .first;

      _comprobarCancelacion(cancelada);

      final calculado = digest.toString();

      await _comprobarArchivo(ruta);

      final despues = await archivo.stat();

      _comprobarCancelacion(cancelada);

      if (despues.size != antes.size ||
          despues.modified != antes.modified ||
          despues.changed != antes.changed) {
        throw const IntegridadApkException(
          TipoErrorIntegridadApk.archivoModificado,
        );
      }

      if (calculado != sha256Esperado) {
        throw const IntegridadApkException(
          TipoErrorIntegridadApk.huellaIncorrecta,
        );
      }

      return ResultadoIntegridadApk._(
        ruta: ruta,
        tamanoBytes: despues.size,
        sha256Calculado: calculado,
      );
    } on IntegridadApkException {
      rethrow;
    } on FileSystemException {
      throw const IntegridadApkException(TipoErrorIntegridadApk.lectura);
    }
  }
}
