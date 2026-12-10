import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/actualizacion_aplicacion.dart';

enum TipoErrorVersionInstalada {
  plataformaNoCompatible,
  paqueteIncorrecto,
  versionInvalida,
  codigoInvalido,
  canalInvalido,
  informacionNoDisponible,
}

class VersionInstaladaException implements Exception {
  final TipoErrorVersionInstalada tipo;

  const VersionInstaladaException(this.tipo);

  @override
  String toString() {
    return 'No fue posible identificar la version instalada.';
  }
}

class VersionInstalada {
  final String nombreAplicacion;
  final String identificadorPaquete;
  final String versionNombre;
  final int versionCodigo;
  final String canal;

  const VersionInstalada._({
    required this.nombreAplicacion,
    required this.identificadorPaquete,
    required this.versionNombre,
    required this.versionCodigo,
    required this.canal,
  });

  String get versionCompleta => '$versionNombre+$versionCodigo';
}

class VersionInstaladaService {
  static const tiempoMaximo = Duration(seconds: 5);
  static const canalConfigurado = String.fromEnvironment(
    'NEUROMEDX_CANAL',
    defaultValue: 'beta',
  );

  final Future<PackageInfo> Function() _obtenerInformacion;
  final bool Function() _esAndroid;
  final String _canal;

  VersionInstaladaService({
    Future<PackageInfo> Function()? obtenerInformacion,
    bool Function()? esAndroid,
    String canal = canalConfigurado,
  }) : _obtenerInformacion = obtenerInformacion ?? PackageInfo.fromPlatform,
       _esAndroid = esAndroid ?? _plataformaCompatible,
       _canal = canal;

  static bool _plataformaCompatible() {
    return !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  }

  Future<VersionInstalada> obtener() async {
    if (!_esAndroid()) {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.plataformaNoCompatible,
      );
    }

    if (_canal != 'beta' && _canal != 'estable') {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.canalInvalido,
      );
    }

    final PackageInfo informacion;

    try {
      informacion = await _obtenerInformacion().timeout(tiempoMaximo);
    } on Exception {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.informacionNoDisponible,
      );
    }

    if (informacion.packageName != paqueteAndroidOficial) {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.paqueteIncorrecto,
      );
    }

    final nombreVersion = informacion.version;

    final coincidencia = RegExp(
      r'[0-9]+\.[0-9]+\.[0-9]+',
    ).matchAsPrefix(nombreVersion);

    if (nombreVersion.length > 32 ||
        coincidencia == null ||
        coincidencia.end != nombreVersion.length) {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.versionInvalida,
      );
    }

    final codigoTexto = informacion.buildNumber;

    final coincidenciaCodigo = RegExp(
      r'[1-9][0-9]{0,9}',
    ).matchAsPrefix(codigoTexto);

    final codigo = int.tryParse(codigoTexto);

    if (coincidenciaCodigo == null ||
        coincidenciaCodigo.end != codigoTexto.length ||
        codigo == null ||
        codigo < 1 ||
        codigo > maximoCodigoVersion) {
      throw const VersionInstaladaException(
        TipoErrorVersionInstalada.codigoInvalido,
      );
    }

    return VersionInstalada._(
      nombreAplicacion: informacion.appName,
      identificadorPaquete: informacion.packageName,
      versionNombre: nombreVersion,
      versionCodigo: codigo,
      canal: _canal,
    );
  }
}
