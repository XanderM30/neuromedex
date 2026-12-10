import 'dart:typed_data';

import '../models/documento_medico.dart';
import '../models/vinculacion_medica.dart';
import 'api_service.dart';
import 'sesion_paciente_service.dart';

class DocumentosService {
  DocumentosService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/pacientes/documentos';

  static const limiteDocumento = 5 * 1024 * 1024;
  static const cuotaPaciente = 100 * 1024 * 1024;
  static const maximoDocumentos = 50;

  Future<PaginaDocumentos> listar({
    required String uidEsperado,
    int pagina = 1,
    int porPagina = 20,
  }) async {
    if (pagina < 1 || pagina > 10000 || porPagina < 1 || porPagina > 100) {
      throw ArgumentError('Paginación no válida.');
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

    final resultado = PaginaDocumentos.fromJson(respuesta);

    if (resultado.pagina != pagina || resultado.porPagina != porPagina) {
      throw const FormatException(
        'La página recibida no coincide con la solicitada.',
      );
    }

    return resultado;
  }

  static void validarArchivo({
    required String nombre,
    required String categoria,
    required Uint8List bytes,
  }) {
    final archivo = nombre.trim();

    if (archivo.runes.length < 5 ||
        archivo.runes.length > 150 ||
        archivo.startsWith('.') ||
        !archivo.toLowerCase().endsWith('.pdf') ||
        RegExp(r'[/\\:*?"<>|\x00-\x1F\x7F-\x9F]').hasMatch(archivo)) {
      throw ArgumentError('El nombre del archivo no está permitido.');
    }

    if (!DocumentoMedico.categorias.containsKey(categoria)) {
      throw ArgumentError('Categoría no válida.');
    }

    if (bytes.length < 10 ||
        bytes.length > limiteDocumento ||
        !ApiService.esPdf(bytes)) {
      throw ArgumentError('Selecciona un PDF válido de hasta 5 MiB.');
    }

    final cabecera = String.fromCharCodes(bytes.take(10));

    if (!RegExp(r'^%PDF-(?:1\.[0-7]|2\.0)(?:\r\n|\r|\n)').hasMatch(cabecera)) {
      throw ArgumentError('La cabecera del PDF no es válida.');
    }

    var finalPdf = bytes.length;

    while (finalPdf > 0 &&
        const [9, 10, 11, 12, 13, 32].contains(bytes[finalPdf - 1])) {
      finalPdf--;
    }

    if (finalPdf < 5 ||
        String.fromCharCodes(bytes.sublist(finalPdf - 5, finalPdf)) !=
            '%%EOF') {
      throw ArgumentError('El archivo PDF está incompleto.');
    }
  }

  Future<DocumentoMedico> subir({
    required String uidEsperado,
    required String pacienteIdEsperado,
    required String nombre,
    required String categoria,
    required Uint8List bytes,
  }) async {
    VinculacionMedica.validarId(pacienteIdEsperado);

    validarArchivo(nombre: nombre, categoria: categoria, bytes: bytes);

    final token = await _sesion.obtenerToken(uidEsperado: uidEsperado);

    _sesion.verificarSesion(uidEsperado);

    final respuesta = await ApiService.subirPdf(
      idToken: token,
      nombre: nombre.trim(),
      categoria: categoria,
      bytes: bytes,
    );

    _sesion.verificarSesion(uidEsperado);

    final datos = respuesta['documento'];

    if (respuesta['estado'] != 'correcto' || datos is! Map<String, dynamic>) {
      throw const FormatException(
        'No fue posible confirmar la carga. '
        'Actualiza el listado antes de repetirla.',
      );
    }

    final documento = DocumentoMedico.fromJson(datos);

    if (documento.pacienteId != pacienteIdEsperado ||
        !documento.esPdf ||
        documento.categoria != categoria ||
        documento.tamanoBytes != bytes.length) {
      throw const FormatException(
        'La confirmación del documento es inconsistente. '
        'Actualiza el listado antes de repetir la carga.',
      );
    }

    return documento;
  }

  Future<Uint8List> descargar({
    required String uidEsperado,
    required String pacienteIdEsperado,
    required DocumentoMedico documento,
  }) async {
    VinculacionMedica.validarId(documento.id);
    VinculacionMedica.validarId(pacienteIdEsperado);

    if (!documento.esPdf || documento.pacienteId != pacienteIdEsperado) {
      throw ArgumentError('Documento no disponible para esta cuenta.');
    }

    final token = await _sesion.obtenerToken(uidEsperado: uidEsperado);

    _sesion.verificarSesion(uidEsperado);

    final bytes = await ApiService.solicitarPdf(
      ruta: '$_ruta/${documento.id}/descargar',
      idToken: token,
    );

    _sesion.verificarSesion(uidEsperado);

    if (documento.tamanoBytes != null &&
        documento.tamanoBytes != bytes.length) {
      throw const FormatException(
        'El tamaño del documento recibido no coincide.',
      );
    }

    return bytes;
  }
}
