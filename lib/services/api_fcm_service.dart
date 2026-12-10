import 'instalacion_fcm_service.dart';
import 'sesion_paciente_service.dart';

class EstadoInstalacionFcm {
  const EstadoInstalacionFcm({
    required this.instalacionId,
    required this.versionVinculacion,
    required this.estado,
    required this.vigente,
  });

  final String instalacionId;
  final String versionVinculacion;
  final String estado;
  final bool vigente;

  bool get activa => estado == 'activa' && vigente;

  factory EstadoInstalacionFcm.fromJson(
    Map<String, dynamic> json,
    String instalacionEsperada,
  ) {
    final id = json['instalacion_id'];
    final version = json['version_vinculacion'];
    final estado = json['estado'];
    final vigente = json['vigente'];

    if (id is! String ||
        id != instalacionEsperada ||
        !InstalacionFcmService.esValido(id) ||
        version is! String ||
        !InstalacionFcmService.esValido(version) ||
        estado is! String ||
        !const {'activa', 'revocada'}.contains(estado) ||
        vigente is! bool ||
        (estado == 'revocada' && vigente)) {
      throw const FormatException('Respuesta FCM no valida.');
    }

    return EstadoInstalacionFcm(
      instalacionId: id,
      versionVinculacion: version,
      estado: estado,
      vigente: vigente,
    );
  }
}

class ApiFcmService {
  ApiFcmService._();

  static final instancia = ApiFcmService._();

  final _sesion = SesionPacienteService();

  static const _prefijo = '/notificaciones/fcm';

  static const versionConsentimiento = '1.0';

  void _validarUuid(String valor) {
    if (!InstalacionFcmService.esValido(valor)) {
      throw const FormatException('Identificador FCM no valido.');
    }
  }

  void _validarToken(String token) {
    if (token.isEmpty ||
        token.length > 2048 ||
        !token.codeUnits.every((codigo) => codigo >= 33 && codigo <= 126)) {
      throw const FormatException('Token FCM no valido.');
    }
  }

  Future<EstadoInstalacionFcm> registrar({
    required String uidEsperado,
    required String instalacionId,
    required String token,
    required bool consentimiento,
  }) async {
    _validarUuid(instalacionId);
    _validarToken(token);

    if (!consentimiento) {
      throw StateError('Las notificaciones no fueron autorizadas.');
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_prefijo/registrar',
      uidEsperado: uidEsperado,
      cuerpo: {
        'instalacion_id': instalacionId,
        'token_fcm': token,
        'plataforma': 'android',
        'consentimiento': true,
        'version_consentimiento': versionConsentimiento,
      },
    );

    final estado = EstadoInstalacionFcm.fromJson(respuesta, instalacionId);

    if (!estado.activa) {
      throw StateError('Registro FCM no confirmado.');
    }

    return estado;
  }

  Future<EstadoInstalacionFcm> renovar({
    required String uidEsperado,
    required String instalacionId,
    required String versionVinculacion,
    required String token,
  }) async {
    _validarUuid(instalacionId);
    _validarUuid(versionVinculacion);
    _validarToken(token);

    final respuesta = await _sesion.solicitar(
      metodo: 'PUT',
      ruta: '$_prefijo/renovar',
      uidEsperado: uidEsperado,
      cuerpo: {
        'instalacion_id': instalacionId,
        'version_vinculacion': versionVinculacion,
        'token_fcm': token,
      },
    );

    final estado = EstadoInstalacionFcm.fromJson(respuesta, instalacionId);

    if (!estado.activa) {
      throw StateError('Renovacion FCM no confirmada.');
    }

    return estado;
  }

  Future<EstadoInstalacionFcm> consultarEstado({
    required String uidEsperado,
    required String instalacionId,
  }) async {
    _validarUuid(instalacionId);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: '$_prefijo/estado',
      uidEsperado: uidEsperado,
      parametros: {'instalacion_id': instalacionId},
    );

    return EstadoInstalacionFcm.fromJson(respuesta, instalacionId);
  }

  Future<EstadoInstalacionFcm> desvincular({
    required String uidEsperado,
    required String instalacionId,
    required String versionVinculacion,
  }) async {
    _validarUuid(instalacionId);
    _validarUuid(versionVinculacion);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_prefijo/desvincular',
      uidEsperado: uidEsperado,
      cuerpo: {
        'instalacion_id': instalacionId,
        'version_vinculacion': versionVinculacion,
      },
    );

    final estado = EstadoInstalacionFcm.fromJson(respuesta, instalacionId);

    if (estado.estado != 'revocada' || estado.vigente) {
      throw StateError('Desvinculacion FCM no confirmada.');
    }

    return estado;
  }
}
