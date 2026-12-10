import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiHttpException implements Exception {
  final int codigo;
  final String mensaje;

  const ApiHttpException(this.codigo, this.mensaje);

  bool get noAutenticado => codigo == 401;

  bool get noAutorizado => codigo == 403;

  bool get temporal =>
      codigo == 408 || codigo == 429 || (codigo >= 500 && codigo <= 599);

  @override
  String toString() => 'Exception: $mensaje';
}

class ApiService {
  static const String baseUrl = 'https://api.neuromedx.site';

  static const bool iaSintomasHabilitada = false;

  // ============================================================
  // ENCABEZADOS DE AUTENTICACION
  // ============================================================

  static Map<String, String> _headers(String idToken) {
    if (idToken.trim().isEmpty) {
      throw Exception('Tu sesión no es válida. Inicia sesión nuevamente.');
    }

    return {'Authorization': 'Bearer $idToken', 'Accept': 'application/json'};
  }

  // ============================================================
  // SOLICITUDES HTTP
  // ============================================================

  static Future<http.Response> _solicitar({
    required String metodo,
    required String ruta,
    required String idToken,
    Map<String, dynamic>? cuerpo,
    required Duration timeout,
  }) async {
    final url = Uri.parse('$baseUrl$ruta');
    final headers = _headers(idToken);

    final cliente = http.Client();

    try {
      final solicitud = http.Request(metodo, url)
        ..headers.addAll(headers)
        ..followRedirects = false;

      if (cuerpo != null) {
        solicitud.headers['Content-Type'] = 'application/json; charset=utf-8';
        solicitud.bodyBytes = utf8.encode(jsonEncode(cuerpo));
      }

      final respuesta = await cliente
          .send(solicitud)
          .then(http.Response.fromStream)
          .timeout(timeout);

      return respuesta;
    } on TimeoutException {
      throw Exception(
        'El servidor tardó demasiado en responder. '
        'Inténtalo nuevamente.',
      );
    } on http.ClientException {
      throw Exception(
        'No fue posible conectar con NeuroMedX. '
        'Comprueba tu conexión a Internet.',
      );
    } finally {
      cliente.close();
    }
  }

  // ============================================================
  // PROCESAR RESPUESTAS JSON
  // ============================================================

  static Map<String, dynamic> _procesarRespuesta(
    http.Response respuesta, {
    required List<int> codigosExitosos,
  }) {
    final codigo = respuesta.statusCode;

    if (codigosExitosos.contains(codigo)) {
      try {
        final datos = jsonDecode(utf8.decode(respuesta.bodyBytes));

        if (datos is Map<String, dynamic>) {
          return datos;
        }
      } on FormatException {
        throw Exception('El servidor devolvió una respuesta incorrecta.');
      }

      throw Exception('El formato de respuesta del servidor no es válido.');
    }

    switch (codigo) {
      case 400:
        throw ApiHttpException(
          codigo,
          'La solicitud contiene información incorrecta.',
        );

      case 401:
        throw ApiHttpException(
          codigo,
          'Tu sesión ha expirado. Inicia sesión nuevamente.',
        );

      case 403:
        throw ApiHttpException(
          codigo,
          'El acceso a este servicio no está autorizado.',
        );

      case 404:
        throw ApiHttpException(
          codigo,
          'El servicio solicitado no está disponible.',
        );

      case 409:
        throw ApiHttpException(
          codigo,
          'La operación no puede completarse en el estado actual.',
        );

      case 413:
        throw ApiHttpException(
          codigo,
          'La información enviada supera el tamaño permitido.',
        );

      case 415:
        throw ApiHttpException(
          codigo,
          'El formato de la solicitud no está permitido.',
        );

      case 422:
        throw ApiHttpException(
          codigo,
          'Comprueba que los datos introducidos sean válidos.',
        );

      case 429:
        throw ApiHttpException(
          codigo,
          'Has realizado demasiadas solicitudes. '
          'Espera unos segundos antes de volver a intentarlo.',
        );

      case 500:
      case 502:
      case 503:
      case 520:
      case 521:
      case 522:
      case 523:
      case 525:
      case 526:
      case 530:
        throw ApiHttpException(
          codigo,
          'NeuroMedX no está disponible temporalmente. '
          'Inténtalo más tarde.',
        );

      case 408:
      case 504:
      case 524:
        throw ApiHttpException(
          codigo,
          'El servidor tardó demasiado en responder.',
        );

      default:
        throw ApiHttpException(
          codigo,
          'No fue posible completar la solicitud. '
          'Código: $codigo',
        );
    }
  }

  // ============================================================
  // CONSULTAR PERFIL DEL USUARIO
  // ============================================================

  static Future<Map<String, dynamic>> solicitarClinica({
    required String metodo,
    required String ruta,
    required String idToken,
    Map<String, dynamic>? cuerpo,
    Map<String, String>? parametros,
    List<int> codigosExitosos = const [200],
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (!const {'GET', 'POST', 'PUT', 'PATCH'}.contains(metodo)) {
      throw ArgumentError('Metodo HTTP no permitido.');
    }

    if (!RegExp(r'^/[a-z0-9_-]+(?:/[a-z0-9_-]+)*$').hasMatch(ruta)) {
      throw ArgumentError('Ruta de API no valida.');
    }

    if (metodo == 'GET' && cuerpo != null) {
      throw ArgumentError('GET no admite cuerpo.');
    }

    final uri = Uri(path: ruta, queryParameters: parametros);

    final respuesta = await _solicitar(
      metodo: metodo,
      ruta: uri.toString(),
      idToken: idToken,
      cuerpo: cuerpo,
      timeout: timeout,
    );

    return _procesarRespuesta(respuesta, codigosExitosos: codigosExitosos);
  }

  static const int limitePdf = 5 * 1024 * 1024;

  static bool esPdf(Uint8List bytes) {
    return bytes.length >= 8 &&
        bytes.length <= limitePdf &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D;
  }

  static Future<http.Response> _transferirPdf({
    required http.Request solicitud,
    required int limiteRespuesta,
  }) async {
    final cliente = http.Client();

    try {
      return await (() async {
        final respuesta = await cliente.send(solicitud);

        final longitud = respuesta.contentLength;

        if (longitud != null && longitud > limiteRespuesta) {
          throw Exception('La respuesta supera el tamaño permitido.');
        }

        final acumulador = BytesBuilder(copy: false);

        await for (final bloque in respuesta.stream) {
          if (acumulador.length + bloque.length > limiteRespuesta) {
            throw Exception('La respuesta supera el tamaño permitido.');
          }

          acumulador.add(bloque);
        }

        return http.Response.bytes(
          acumulador.takeBytes(),
          respuesta.statusCode,
          headers: respuesta.headers,
        );
      })().timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw Exception(
        'La transferencia tardó demasiado. '
        'Comprueba tu conexión.',
      );
    } on http.ClientException {
      throw Exception('No fue posible completar la transferencia.');
    } finally {
      cliente.close();
    }
  }

  static Future<Uint8List> solicitarPdf({
    required String ruta,
    required String idToken,
  }) async {
    final patron = RegExp(
      r'^/pacientes/(?:documentos|reportes)/[0-9a-f]{8}-[0-9a-f]{4}-'
      r'[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/descargar$',
    );

    if (!patron.hasMatch(ruta)) {
      throw ArgumentError('Ruta de descarga no permitida.');
    }

    final solicitud = http.Request('GET', Uri.parse('$baseUrl$ruta'))
      ..headers.addAll(_headers(idToken))
      ..headers['Accept'] = 'application/pdf'
      ..followRedirects = false;

    final respuesta = await _transferirPdf(
      solicitud: solicitud,
      limiteRespuesta: limitePdf,
    );

    if (respuesta.statusCode != 200) {
      _procesarRespuesta(respuesta, codigosExitosos: const [200]);

      throw Exception('Descarga no disponible.');
    }

    final tipo = respuesta.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();

    if (tipo != 'application/pdf' || !esPdf(respuesta.bodyBytes)) {
      throw const FormatException('El servidor no devolvió un PDF válido.');
    }

    return respuesta.bodyBytes;
  }

  static Future<Map<String, dynamic>> subirPdf({
    required String idToken,
    required String nombre,
    required String categoria,
    required Uint8List bytes,
  }) async {
    if (!esPdf(bytes)) {
      throw ArgumentError('Selecciona un PDF de hasta 5 MiB.');
    }

    if (!const {
      'receta',
      'estudio_clinico',
      'documento',
      'otro',
    }.contains(categoria)) {
      throw ArgumentError('Categoría no válida.');
    }

    final archivo = nombre.trim();

    if (archivo.runes.length < 5 ||
        archivo.runes.length > 150 ||
        !archivo.toLowerCase().endsWith('.pdf') ||
        RegExp(r'[/\\:\x00-\x1F\x7F]').hasMatch(archivo)) {
      throw ArgumentError('Nombre de archivo no válido.');
    }

    final uri = Uri.parse(
      '$baseUrl/pacientes/documentos',
    ).replace(queryParameters: {'nombre': archivo, 'categoria': categoria});

    final solicitud = http.Request('POST', uri)
      ..headers.addAll(_headers(idToken))
      ..headers['Content-Type'] = 'application/pdf'
      ..followRedirects = false
      ..bodyBytes = bytes;

    final respuesta = await _transferirPdf(
      solicitud: solicitud,
      limiteRespuesta: 2 * 1024 * 1024,
    );

    return _procesarRespuesta(respuesta, codigosExitosos: const [201]);
  }

  static Future<Map<String, dynamic>> obtenerMiPerfil(String idToken) async {
    final respuesta = await _solicitar(
      metodo: 'GET',
      ruta: '/usuarios/me',
      idToken: idToken,
      timeout: const Duration(seconds: 15),
    );

    return _procesarRespuesta(respuesta, codigosExitosos: const [200]);
  }

  // ============================================================
  // REGISTRAR PACIENTE EN POSTGRESQL
  // ============================================================

  static Future<Map<String, dynamic>> registrarPaciente({
    required String idToken,
    required String nombre,
    required String apellido,
  }) async {
    final respuesta = await _solicitar(
      metodo: 'POST',
      ruta: '/usuarios/registro-paciente',
      idToken: idToken,
      cuerpo: {'nombre': nombre.trim(), 'apellido': apellido.trim()},
      timeout: const Duration(seconds: 30),
    );

    return _procesarRespuesta(respuesta, codigosExitosos: const [200, 201]);
  }

  // ============================================================
  // DETECCION DE MEDICAMENTOS CON BETO
  // ============================================================

  static Future<Map<String, dynamic>> detectarMedicamentos({
    required String idToken,
    required String texto,
    double umbralConfianza = 0.50,
  }) async {
    final respuesta = await _solicitar(
      metodo: 'POST',
      ruta: '/ia/medicamentos/detectar',
      idToken: idToken,
      cuerpo: {'texto': texto.trim(), 'umbral_confianza': umbralConfianza},
      timeout: const Duration(seconds: 90),
    );

    return _procesarRespuesta(respuesta, codigosExitosos: const [200]);
  }

  // ============================================================
  // ANALISIS DE SINTOMAS MEDIANTE FASTAPI
  // ============================================================

  static Future<Map<String, dynamic>> analizarSintomas({
    required String idToken,
    required String texto,
  }) async {
    if (!iaSintomasHabilitada) {
      throw Exception(
        'La función de análisis de síntomas se encuentra '
        'temporalmente deshabilitada.',
      );
    }

    final respuesta = await _solicitar(
      metodo: 'POST',
      ruta: '/ia/sintomas/analizar',
      idToken: idToken,
      cuerpo: {'texto': texto.trim()},
      timeout: const Duration(seconds: 90),
    );

    return _procesarRespuesta(respuesta, codigosExitosos: const [200]);
  }
}
