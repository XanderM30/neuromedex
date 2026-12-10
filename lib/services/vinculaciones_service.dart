import '../models/vinculacion_medica.dart';
import 'sesion_paciente_service.dart';

class VinculacionesService {
  VinculacionesService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const versionConsentimiento = '1.2';

  Future<PaginaVinculaciones> _listar({
    required String ruta,
    required String estado,
    required String uidEsperado,
    required int pagina,
    required int porPagina,
  }) async {
    if (pagina < 1 || pagina > 10000 || porPagina < 1 || porPagina > 100) {
      throw ArgumentError('Paginación no válida.');
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: ruta,
      uidEsperado: uidEsperado,
      parametros: {
        'pagina': pagina.toString(),
        'por_pagina': porPagina.toString(),
      },
    );

    final resultado = PaginaVinculaciones.fromJson(respuesta);

    if (resultado.pagina != pagina ||
        resultado.porPagina != porPagina ||
        resultado.relaciones.any((r) => r.estado != estado)) {
      throw const FormatException('Respuesta de vinculaciones incorrecta.');
    }

    return resultado;
  }

  Future<PaginaVinculaciones> obtenerSolicitudes({
    required String uidEsperado,
    int pagina = 1,
    int porPagina = 20,
  }) {
    return _listar(
      ruta: '/pacientes/solicitudes',
      estado: 'pendiente',
      uidEsperado: uidEsperado,
      pagina: pagina,
      porPagina: porPagina,
    );
  }

  Future<PaginaVinculaciones> obtenerMedicos({
    required String uidEsperado,
    int pagina = 1,
    int porPagina = 20,
  }) {
    return _listar(
      ruta: '/pacientes/medicos',
      estado: 'activa',
      uidEsperado: uidEsperado,
      pagina: pagina,
      porPagina: porPagina,
    );
  }

  Map<String, dynamic> _consentimiento(
    PermisosClinicos permisos,
    bool aceptado,
  ) {
    if (!aceptado) {
      throw ArgumentError('Se requiere consentimiento explícito.');
    }

    return {
      'consentimiento_aceptado': true,
      'version_consentimiento': versionConsentimiento,
      'permisos': permisos.toJson(),
    };
  }

  Future<void> _cambiar({
    required String metodo,
    required String ruta,
    required String relacionId,
    required String estadoEsperado,
    required String uidEsperado,
    Map<String, dynamic>? cuerpo,
  }) async {
    final respuesta = await _sesion.solicitar(
      metodo: metodo,
      ruta: ruta,
      uidEsperado: uidEsperado,
      cuerpo: cuerpo,
    );

    if (respuesta['id'] != relacionId ||
        respuesta['estado'] != estadoEsperado) {
      throw const FormatException(
        'No fue posible confirmar el cambio. Actualiza el listado.',
      );
    }
  }

  Future<void> aceptar({
    required String uidEsperado,
    required String relacionId,
    required PermisosClinicos permisos,
    required bool consentimientoAceptado,
  }) {
    final id = VinculacionMedica.validarId(relacionId);

    return _cambiar(
      metodo: 'POST',
      ruta: '/pacientes/solicitudes/$id/aceptar',
      relacionId: id,
      estadoEsperado: 'activa',
      uidEsperado: uidEsperado,
      cuerpo: _consentimiento(permisos, consentimientoAceptado),
    );
  }

  Future<void> rechazar({
    required String uidEsperado,
    required String relacionId,
  }) {
    final id = VinculacionMedica.validarId(relacionId);

    return _cambiar(
      metodo: 'POST',
      ruta: '/pacientes/solicitudes/$id/rechazar',
      relacionId: id,
      estadoEsperado: 'rechazada',
      uidEsperado: uidEsperado,
    );
  }

  Future<void> actualizarPermisos({
    required String uidEsperado,
    required String relacionId,
    required PermisosClinicos permisos,
    required bool consentimientoAceptado,
  }) {
    final id = VinculacionMedica.validarId(relacionId);

    return _cambiar(
      metodo: 'PATCH',
      ruta: '/pacientes/medicos/$id/permisos',
      relacionId: id,
      estadoEsperado: 'activa',
      uidEsperado: uidEsperado,
      cuerpo: _consentimiento(permisos, consentimientoAceptado),
    );
  }

  Future<void> revocar({
    required String uidEsperado,
    required String relacionId,
    String? motivo,
  }) {
    final id = VinculacionMedica.validarId(relacionId);
    final texto = motivo?.trim() ?? '';

    if (texto.length > 500) {
      throw ArgumentError('El motivo supera los 500 caracteres.');
    }

    return _cambiar(
      metodo: 'POST',
      ruta: '/pacientes/medicos/$id/revocar',
      relacionId: id,
      estadoEsperado: 'revocada',
      uidEsperado: uidEsperado,
      cuerpo: {if (texto.isNotEmpty) 'motivo': texto},
    );
  }
}
