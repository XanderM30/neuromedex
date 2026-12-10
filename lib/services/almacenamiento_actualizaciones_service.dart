import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/actualizacion_aplicacion.dart';

enum TipoErrorAlmacenamiento {
  plataformaNoCompatible,
  tamanoInvalido,
  informacionNoDisponible,
  espacioInsuficiente,
}

class AlmacenamientoActualizacionesException implements Exception {
  final TipoErrorAlmacenamiento tipo;

  const AlmacenamientoActualizacionesException(this.tipo);

  @override
  String toString() =>
      'No fue posible preparar el almacenamiento de actualizaciones.';
}

class AlmacenamientoActualizaciones {
  final String directorio;
  final int bytesDisponibles;

  const AlmacenamientoActualizaciones._({
    required this.directorio,
    required this.bytesDisponibles,
  });
}

class AlmacenamientoActualizacionesService {
  static const reservaBytes = 64 * 1024 * 1024;

  static const tiempoMaximo = Duration(seconds: 5);

  static const _canal = MethodChannel(
    'neuromedx/almacenamiento_actualizaciones',
  );

  final bool Function() _esAndroid;
  final Future<Object?> Function() _consultar;

  AlmacenamientoActualizacionesService({
    bool Function()? esAndroid,
    Future<Object?> Function()? consultar,
  }) : _esAndroid = esAndroid ?? _plataformaAndroid,
       _consultar = consultar ?? _consultarNativo;

  static bool _plataformaAndroid() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Object?> _consultarNativo() =>
      _canal.invokeMethod<Object?>('consultar');

  Future<AlmacenamientoActualizaciones> preparar({
    required int tamanoBytes,
  }) async {
    if (!_esAndroid()) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.plataformaNoCompatible,
      );
    }

    if (tamanoBytes < 1 || tamanoBytes > maximoTamanoApk) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.tamanoInvalido,
      );
    }

    final almacenamiento = await consultarParaLimpieza();

    if (almacenamiento.bytesDisponibles < tamanoBytes + reservaBytes) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.espacioInsuficiente,
      );
    }

    return almacenamiento;
  }

  Future<AlmacenamientoActualizaciones> consultarParaLimpieza() async {
    if (!_esAndroid()) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.plataformaNoCompatible,
      );
    }

    final Object? datos;

    try {
      datos = await _consultar().timeout(tiempoMaximo);
    } on Exception {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.informacionNoDisponible,
      );
    }

    if (datos is! Map ||
        datos.length != 2 ||
        !datos.containsKey('directorio') ||
        !datos.containsKey('bytes_disponibles')) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.informacionNoDisponible,
      );
    }

    final directorio = datos['directorio'];
    final disponibles = datos['bytes_disponibles'];

    if (directorio is! String ||
        !directorio.startsWith('/') ||
        directorio.length < 2 ||
        directorio.length > 4096 ||
        directorio.contains('\u0000') ||
        disponibles is! int ||
        disponibles < 0) {
      throw const AlmacenamientoActualizacionesException(
        TipoErrorAlmacenamiento.informacionNoDisponible,
      );
    }

    return AlmacenamientoActualizaciones._(
      directorio: directorio,
      bytesDisponibles: disponibles,
    );
  }
}
