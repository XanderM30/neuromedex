import 'dart:typed_data';

import '../models/reporte_medico.dart';
import '../models/vinculacion_medica.dart';
import 'api_service.dart';
import 'sesion_paciente_service.dart';

class ReportesService {
  ReportesService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/pacientes/reportes';

  static const limiteReporte = 5 * 1024 * 1024;

  Future<PaginaReportes> listar({
    required String uidEsperado,
    String? pacienteIdEsperado,
    int pagina = 1,
    int porPagina = 20,
  }) async {
    if (pagina < 1 || pagina > 10000 || porPagina < 1 || porPagina > 100) {
      throw ArgumentError('Paginaci\u00f3n no v\u00e1lida.');
    }

    if (pacienteIdEsperado != null) {
      VinculacionMedica.validarId(pacienteIdEsperado);
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _ruta,
      uidEsperado: uidEsperado,
      parametros: {
        'pagina': pagina.toString(),
        'por_pagina': porPagina.toString(),
      },
    );

    _sesion.verificarSesion(uidEsperado);

    final resultado = PaginaReportes.fromJson(respuesta);

    if (resultado.pagina != pagina || resultado.porPagina != porPagina) {
      throw const FormatException(
        'La p\u00e1gina recibida no coincide con la solicitada.',
      );
    }

    if (pacienteIdEsperado != null &&
        resultado.pacienteId != pacienteIdEsperado) {
      throw const FormatException(
        'Los reportes no corresponden al paciente actual.',
      );
    }

    return resultado;
  }

  static void validarPdf(Uint8List bytes) {
    if (bytes.length < 10 ||
        bytes.length > limiteReporte ||
        !ApiService.esPdf(bytes)) {
      throw const FormatException(
        'El reporte recibido no es un PDF v\u00e1lido.',
      );
    }

    var finalPdf = bytes.length;

    while (finalPdf > 0 &&
        const [9, 10, 11, 12, 13, 32].contains(bytes[finalPdf - 1])) {
      finalPdf--;
    }

    if (finalPdf < 5 ||
        String.fromCharCodes(bytes.sublist(finalPdf - 5, finalPdf)) !=
            '%%EOF') {
      throw const FormatException('El reporte PDF est\u00e1 incompleto.');
    }
  }

  Future<Uint8List> descargar({
    required String uidEsperado,
    required String pacienteIdEsperado,
    required ReporteMedico reporte,
  }) async {
    VinculacionMedica.validarId(reporte.id);
    VinculacionMedica.validarId(pacienteIdEsperado);

    if (!reporte.disponible || reporte.pacienteId != pacienteIdEsperado) {
      throw ArgumentError('Reporte no disponible para esta cuenta.');
    }

    final token = await _sesion.obtenerToken(uidEsperado: uidEsperado);

    _sesion.verificarSesion(uidEsperado);

    final bytes = await ApiService.solicitarPdf(
      ruta: '$_ruta/${reporte.id}/descargar',
      idToken: token,
    );

    _sesion.verificarSesion(uidEsperado);

    validarPdf(bytes);

    if (bytes.length != reporte.tamanoBytes) {
      throw const FormatException(
        'El tama\u00f1o del reporte recibido no coincide.',
      );
    }

    return bytes;
  }
}
