import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/actualizacion_aplicacion.dart';

class InstalacionApkException implements Exception {
  final String codigo;

  const InstalacionApkException(this.codigo);

  @override
  String toString() => 'No fue posible completar la instalacion.';
}

class EstadoInstalacionApk {
  final String estado;
  final int sesionId;
  final int versionCodigo;
  final bool puedeReintentar;

  const EstadoInstalacionApk({
    required this.estado,
    required this.sesionId,
    required this.versionCodigo,
    required this.puedeReintentar,
  });

  static const estadosActivos = {
    'PREPARANDO',
    'ENVIADA',
    'SOLICITUD_ENVIADA',
    'PENDIENTE_CONFIRMACION',
    'CONFIRMACION_NO_DISPONIBLE',
    'RESULTADO_INCIERTO',
  };

  bool get activa => estadosActivos.contains(estado);

  bool get confirmada =>
      estado == 'VERSION_INSTALADA_CONFIRMADA' ||
      estado == 'VERSION_POSTERIOR_INSTALADA';
}

class InstalacionApkService {
  static const _canal = MethodChannel('neuromedx/instalacion_apk');

  final bool Function() _esAndroid;

  final Future<Object?> Function(String metodo, Object? argumentos) _invocar;

  InstalacionApkService({
    bool Function()? esAndroid,
    Future<Object?> Function(String, Object?)? invocarNativo,
  }) : _esAndroid = esAndroid ?? _plataformaAndroid,
       _invocar = invocarNativo ?? _invocarNativo;

  static bool _plataformaAndroid() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Object?> _invocarNativo(String metodo, Object? argumentos) =>
      _canal.invokeMethod<Object?>(metodo, argumentos);

  Future<Object?> _ejecutar(String metodo, [Object? argumentos]) async {
    if (!_esAndroid()) {
      throw const InstalacionApkException('PLATAFORMA_NO_COMPATIBLE');
    }

    try {
      return await _invocar(metodo, argumentos);
    } on PlatformException catch (error) {
      throw InstalacionApkException(error.code);
    } catch (_) {
      throw const InstalacionApkException('INSTALACION_NO_DISPONIBLE');
    }
  }

  Future<bool> consultarPermiso() async {
    final respuesta = await _ejecutar('consultarPermiso');

    if (respuesta is! bool) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    return respuesta;
  }

  Future<String> solicitarPermiso() async {
    final respuesta = await _ejecutar('solicitarPermiso');

    if (respuesta != 'AUTORIZADO' && respuesta != 'CONFIGURACION_ABIERTA') {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    return respuesta as String;
  }

  Future<EstadoInstalacionApk> instalar({
    required String ruta,
    required int versionCodigo,
    required int tamanoBytes,
    required String sha256,
  }) async {
    if (!ruta.startsWith('/') ||
        ruta.length > 4096 ||
        ruta.contains('\u0000') ||
        ruta.contains('\\') ||
        versionCodigo < 1 ||
        versionCodigo > maximoCodigoVersion ||
        tamanoBytes < 1 ||
        tamanoBytes > maximoTamanoApk ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(sha256) ||
        sha256.length != 64) {
      throw const InstalacionApkException('ARGUMENTOS_INVALIDOS');
    }

    final respuesta = await _ejecutar('instalar', {
      'ruta': ruta,
      'version_codigo': versionCodigo,
      'tamano_bytes': tamanoBytes,
      'sha256': sha256,
    });

    if (respuesta is! Map ||
        respuesta.length != 3 ||
        respuesta['estado'] != 'SOLICITUD_ENVIADA' ||
        respuesta['version_codigo'] != versionCodigo ||
        respuesta['sesion_id'] is! int ||
        (respuesta['sesion_id'] as int) < 0) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    return EstadoInstalacionApk(
      estado: 'SOLICITUD_ENVIADA',
      sesionId: respuesta['sesion_id'] as int,
      versionCodigo: versionCodigo,
      puedeReintentar: false,
    );
  }

  Future<void> cancelarInstalacion() async {
    final respuesta = await _ejecutar('cancelarInstalacion');

    if (respuesta is! Map ||
        respuesta['estado'] is! String ||
        respuesta['sesion_id'] is! int ||
        respuesta['version_esperada'] is! int ||
        respuesta['puede_reintentar'] is! bool) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }
  }

  Future<void> confirmarInstalacion() async {
    final respuesta = await _ejecutar('confirmarInstalacion');

    if (respuesta != 'CONFIRMACION_SOLICITADA') {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }
  }

  Future<EstadoInstalacionApk> recuperarEstado() async {
    final respuesta = await _ejecutar('recuperarEstado');

    if (respuesta is! Map) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    final estado = respuesta['estado'];
    final sesion = respuesta['sesion_id'];
    final version = respuesta['version_esperada'];
    final reintentar = respuesta['puede_reintentar'];

    if (estado is! String ||
        estado.isEmpty ||
        sesion is! int ||
        sesion < -1 ||
        version is! int ||
        version < 0 ||
        version > maximoCodigoVersion ||
        reintentar is! bool) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    return EstadoInstalacionApk(
      estado: estado,
      sesionId: sesion,
      versionCodigo: version,
      puedeReintentar: reintentar,
    );
  }

  Future<EstadoInstalacionApk> consultarEstado() async {
    final respuesta = await _ejecutar('consultarEstado');

    if (respuesta is! Map ||
        respuesta['estado'] is! String ||
        respuesta['sesion_id'] is! int ||
        respuesta['version_codigo'] is! int) {
      throw const InstalacionApkException('RESPUESTA_INVALIDA');
    }

    return EstadoInstalacionApk(
      estado: respuesta['estado'] as String,
      sesionId: respuesta['sesion_id'] as int,
      versionCodigo: respuesta['version_codigo'] as int,
      puedeReintentar: false,
    );
  }
}
