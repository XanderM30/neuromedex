import 'dart:io';

import 'descarga_apk_service.dart';

class LimpiezaApkException implements Exception {
  const LimpiezaApkException();

  @override
  String toString() => 'No fue posible limpiar los archivos de actualizacion.';
}

class LimpiezaApkService {
  static const antiguedadMinima = Duration(hours: 24);

  final DateTime Function() _ahora;

  LimpiezaApkService({DateTime Function()? ahora})
    : _ahora = ahora ?? DateTime.now;

  static final _nombrePermitido = RegExp(r'neuromedx_apk_[A-Za-z0-9_-]+');

  bool _nombreValido(Directory directorio) {
    final segmentos = directorio.uri.pathSegments
        .where((segmento) => segmento.isNotEmpty)
        .toList();

    if (segmentos.isEmpty) {
      return false;
    }

    final nombre = segmentos.last;
    final coincidencia = _nombrePermitido.matchAsPrefix(nombre);

    return coincidencia != null && coincidencia.end == nombre.length;
  }

  Future<bool> _directorioPermitido(
    Directory directorio,
    Directory raiz,
  ) async {
    if (!_nombreValido(directorio)) {
      return false;
    }

    if (await FileSystemEntity.type(raiz.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }

    if (await FileSystemEntity.type(directorio.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }

    final padreReal = await directorio.parent.resolveSymbolicLinks();

    final raizReal = await raiz.resolveSymbolicLinks();

    return padreReal == raizReal;
  }

  Future<bool> _eliminar(
    Directory directorio,
    Directory raiz, {
    DateTime? limite,
  }) async {
    if (!await _directorioPermitido(directorio, raiz)) {
      return false;
    }

    if (limite != null) {
      final estado = await directorio.stat();

      if (estado.modified.isAfter(limite) || estado.changed.isAfter(limite)) {
        return false;
      }
    }

    final rutaPermitida =
        '${directorio.path}${Platform.pathSeparator}'
        '${DescargaApkService.nombreTemporal}';

    final elementos = await directorio.list(followLinks: false).toList();

    for (final elemento in elementos) {
      if (elemento.path != rutaPermitida) {
        return false;
      }

      if (await FileSystemEntity.type(elemento.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return false;
      }

      if (limite != null) {
        final estado = await elemento.stat();

        if (estado.modified.isAfter(limite) || estado.changed.isAfter(limite)) {
          return false;
        }
      }
    }

    for (final elemento in elementos) {
      await File(elemento.path).delete();
    }

    // Nunca se utiliza eliminacion recursiva.
    await directorio.delete();

    return true;
  }

  Future<void> eliminarArchivo(
    ArchivoApkTemporal archivo, {
    required Directory raiz,
  }) async {
    try {
      final directorio = Directory(archivo.directorio);

      final rutaEsperada =
          '${directorio.path}${Platform.pathSeparator}'
          '${DescargaApkService.nombreTemporal}';

      if (archivo.ruta != rutaEsperada) {
        throw const LimpiezaApkException();
      }

      await eliminarTemporal(directorio, raiz: raiz);
    } on FileSystemException {
      throw const LimpiezaApkException();
    }
  }

  Future<void> eliminarTemporal(
    Directory directorio, {
    required Directory raiz,
  }) async {
    try {
      if (await FileSystemEntity.type(raiz.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const LimpiezaApkException();
      }

      // Validar la identidad y ubicacion incluso cuando Android
      // ya haya eliminado el directorio temporal.
      if (!_nombreValido(directorio)) {
        throw const LimpiezaApkException();
      }

      final padreReal = await directorio.parent.resolveSymbolicLinks();

      final raizReal = await raiz.resolveSymbolicLinks();

      if (padreReal != raizReal) {
        throw const LimpiezaApkException();
      }

      final tipo = await FileSystemEntity.type(
        directorio.path,
        followLinks: false,
      );

      // El objetivo de limpieza ya se ha cumplido.
      if (tipo == FileSystemEntityType.notFound) {
        return;
      }

      // Nunca aceptar archivos o enlaces en lugar del directorio.
      if (tipo != FileSystemEntityType.directory) {
        throw const LimpiezaApkException();
      }

      final eliminado = await _eliminar(directorio, raiz);

      if (!eliminado) {
        throw const LimpiezaApkException();
      }
    } on FileSystemException {
      throw const LimpiezaApkException();
    }
  }

  Future<int> recuperarHuerfanos({
    required Directory raiz,
    Set<String> directoriosProtegidos = const {},
  }) async {
    try {
      final tipoRaiz = await FileSystemEntity.type(
        raiz.path,
        followLinks: false,
      );

      if (tipoRaiz == FileSystemEntityType.notFound) {
        return 0;
      }

      if (tipoRaiz != FileSystemEntityType.directory) {
        throw const LimpiezaApkException();
      }

      final protegidos = <String>{};
      final raizReal = await raiz.resolveSymbolicLinks();

      for (final ruta in directoriosProtegidos) {
        final directorio = Directory(ruta);

        // Validar tambien las rutas que ya no existen.
        if (!_nombreValido(directorio)) {
          throw const LimpiezaApkException();
        }

        final padreReal = await directorio.parent.resolveSymbolicLinks();

        if (padreReal != raizReal) {
          throw const LimpiezaApkException();
        }

        final nombre = directorio.uri.pathSegments
            .where((segmento) => segmento.isNotEmpty)
            .last;

        final rutaProtegida = '$raizReal${Platform.pathSeparator}$nombre';

        // Mantener la proteccion aunque Android haya
        // eliminado temporalmente el directorio.
        protegidos.add(rutaProtegida);

        final tipo = await FileSystemEntity.type(ruta, followLinks: false);

        if (tipo == FileSystemEntityType.notFound) {
          continue;
        }

        if (tipo != FileSystemEntityType.directory) {
          throw const LimpiezaApkException();
        }

        protegidos.add(await directorio.resolveSymbolicLinks());
      }

      final limite = _ahora().subtract(antiguedadMinima);

      var eliminados = 0;

      await for (final elemento in raiz.list(followLinks: false)) {
        if (elemento is! Directory) {
          continue;
        }

        if (!_nombreValido(elemento)) {
          continue;
        }

        if (!await _directorioPermitido(elemento, raiz)) {
          continue;
        }

        final rutaReal = await elemento.resolveSymbolicLinks();

        if (protegidos.contains(rutaReal)) {
          continue;
        }

        if (await _eliminar(elemento, raiz, limite: limite)) {
          eliminados++;
        }
      }

      return eliminados;
    } on FileSystemException {
      throw const LimpiezaApkException();
    }
  }
}
