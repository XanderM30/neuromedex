import 'dart:math';

import '../models/mensaje_clinico.dart';
import 'sesion_paciente_service.dart';

class MensajesService {
  MensajesService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/mensajes/conversaciones';
  static const maximoContenido = 4000;
  static const maximoConfirmaciones = 100;

  static String generarIdMensaje() {
    final random = Random.secure();

    final bytes = List<int>.generate(16, (_) => random.nextInt(256));

    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  static String validarContenido(String contenido) {
    final texto = contenido.trim();

    if (texto.isEmpty || texto.runes.length > maximoContenido) {
      throw ArgumentError('Escribe entre 1 y 4000 caracteres.');
    }

    if (texto.runes.any((c) => c < 32 && !const [9, 10, 13].contains(c))) {
      throw ArgumentError('El mensaje contiene caracteres no permitidos.');
    }

    return texto;
  }

  Future<String> obtenerUsuarioId({required String uidEsperado}) async {
    _sesion.verificarSesion(uidEsperado);

    final perfil = await _sesion.obtenerPerfil();

    _sesion.verificarSesion(uidEsperado);

    return DatosMensajeria.id(perfil['id']);
  }

  Future<ListadoConversaciones> listar({
    required String uidEsperado,
    required String usuarioIdEsperado,
  }) async {
    DatosMensajeria.id(usuarioIdEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _ruta,
      uidEsperado: uidEsperado,
    );

    final resultado = ListadoConversaciones.fromJson(respuesta);

    if (resultado.usuarioId != usuarioIdEsperado) {
      throw const FormatException('La cuenta recibida no coincide.');
    }

    return resultado;
  }

  Future<PaginaMensajes> historial({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ConversacionClinica conversacion,
    int pagina = 1,
    int porPagina = 50,
  }) async {
    final relacionId = DatosMensajeria.id(conversacion.relacionId);

    DatosMensajeria.id(usuarioIdEsperado);
    DatosMensajeria.id(conversacion.participanteId);

    if (pagina < 1 ||
        pagina > 10000 ||
        porPagina < 1 ||
        porPagina > 100 ||
        conversacion.participanteId == usuarioIdEsperado) {
      throw ArgumentError('Solicitud de historial no valida.');
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: '$_ruta/$relacionId',
      uidEsperado: uidEsperado,
      parametros: {
        'pagina': pagina.toString(),
        'por_pagina': porPagina.toString(),
      },
    );

    final resultado = PaginaMensajes.fromJson(respuesta);

    if (resultado.relacionId != relacionId ||
        resultado.usuarioId != usuarioIdEsperado ||
        resultado.pagina != pagina ||
        resultado.porPagina != porPagina ||
        resultado.mensajes.any(
          (m) =>
              m.remitenteId != usuarioIdEsperado &&
              m.remitenteId != conversacion.participanteId,
        )) {
      throw const FormatException('El historial recibido no coincide.');
    }

    return resultado;
  }

  Future<ResultadoEnvioMensaje> enviar({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required String relacionId,
    required String mensajeId,
    required String contenido,
  }) async {
    DatosMensajeria.id(usuarioIdEsperado);
    DatosMensajeria.id(relacionId);
    DatosMensajeria.id(mensajeId);

    final texto = validarContenido(contenido);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_ruta/$relacionId',
      uidEsperado: uidEsperado,
      cuerpo: {'id': mensajeId, 'contenido': texto},
      codigosExitosos: const [200, 201],
    );

    final resultado = ResultadoEnvioMensaje.fromJson(respuesta);
    final mensaje = resultado.mensaje;

    if (mensaje.id != mensajeId ||
        mensaje.relacionId != relacionId ||
        mensaje.remitenteId != usuarioIdEsperado ||
        mensaje.contenido != texto) {
      throw const FormatException('No fue posible confirmar el envio.');
    }

    return resultado;
  }

  Future<int> confirmarLectura({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ConversacionClinica conversacion,
    required List<MensajeClinico> mensajes,
  }) async {
    final relacionId = DatosMensajeria.id(conversacion.relacionId);

    DatosMensajeria.id(usuarioIdEsperado);
    DatosMensajeria.id(conversacion.participanteId);

    if (usuarioIdEsperado == conversacion.participanteId ||
        mensajes.any(
          (m) =>
              m.relacionId != relacionId ||
              (m.remitenteId != usuarioIdEsperado &&
                  m.remitenteId != conversacion.participanteId),
        )) {
      throw ArgumentError('Conversacion no valida.');
    }

    final ids = mensajes
        .where((m) => m.remitenteId == conversacion.participanteId && !m.leido)
        .map((m) => DatosMensajeria.id(m.id))
        .toSet()
        .toList();

    if (ids.isEmpty) return 0;

    if (ids.length > maximoConfirmaciones) {
      throw ArgumentError('Demasiados mensajes para confirmar.');
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_ruta/$relacionId/lectura',
      uidEsperado: uidEsperado,
      cuerpo: {'mensajes': ids},
    );

    final actualizados = DatosMensajeria.entero(respuesta['actualizados']);

    final confirmados = DatosMensajeria.lista(respuesta['mensajes']);

    if (DatosMensajeria.id(respuesta['relacion_id']) != relacionId ||
        actualizados > ids.length ||
        actualizados != confirmados.length) {
      throw const FormatException('Confirmacion de lectura inconsistente.');
    }

    final recibidos = <String>{};

    for (final item in confirmados) {
      final datos = DatosMensajeria.objeto(item);
      final id = DatosMensajeria.id(datos['id']);

      if (!ids.contains(id) ||
          !recibidos.add(id) ||
          datos['estado'] != 'leido') {
        throw const FormatException('Lectura no valida.');
      }

      DatosMensajeria.fecha(datos['fecha_lectura']);
    }

    return actualizados;
  }
}
