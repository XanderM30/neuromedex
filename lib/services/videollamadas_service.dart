import '../models/videollamada.dart';
import '../models/senal_webrtc.dart';
import 'sesion_paciente_service.dart';

class VideollamadasService {
  VideollamadasService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/videollamadas';

  String obtenerUid() => _sesion.obtenerUid();

  void verificarSesion(String uidEsperado) =>
      _sesion.verificarSesion(uidEsperado);

  Future<String> obtenerUsuarioId({required String uidEsperado}) async {
    verificarSesion(uidEsperado);

    final perfil = await _sesion.obtenerPerfil();

    verificarSesion(uidEsperado);

    return DatosVideollamada.uuid(perfil['id']);
  }

  void _verificarUsuario(String recibido, String esperado) {
    DatosVideollamada.uuid(esperado);

    if (recibido != esperado) {
      throw const FormatException(
        'La respuesta no pertenece a la cuenta actual.',
      );
    }
  }

  String _rutaRelacion(String relacionId) {
    final id = DatosVideollamada.uuid(relacionId);

    return '$_ruta/relaciones/$id';
  }

  String _rutaLlamada(String relacionId, String videollamadaId) {
    final id = DatosVideollamada.uuid(videollamadaId);

    return '${_rutaRelacion(relacionId)}/$id';
  }

  String _rutaSenales(String relacionId, String videollamadaId) {
    final relacion = DatosVideollamada.uuid(relacionId);
    final llamada = DatosVideollamada.uuid(videollamadaId);

    return '$_ruta/senalizacion/$relacion/$llamada';
  }

  void _verificarContacto(ContactoVideollamada contacto, String usuarioId) {
    DatosVideollamada.uuid(usuarioId);
    DatosVideollamada.uuid(contacto.relacionId);
    DatosVideollamada.uuid(contacto.participanteId);

    if (contacto.participanteId == usuarioId) {
      throw ArgumentError('Contacto de videollamada incorrecto.');
    }
  }

  Videollamada _verificarLlamada(
    Map<String, dynamic> respuesta, {
    required ContactoVideollamada contacto,
    required String usuarioId,
    String? videollamadaId,
    EstadoVideollamada? estadoEsperado,
    String? iniciadorEsperado,
  }) {
    _verificarContacto(contacto, usuarioId);

    final llamada = Videollamada.fromJson(respuesta);

    if (llamada.relacionId != contacto.relacionId ||
        (videollamadaId != null && llamada.id != videollamadaId) ||
        (llamada.iniciadaPor != usuarioId &&
            llamada.iniciadaPor != contacto.participanteId) ||
        (estadoEsperado != null && llamada.estado != estadoEsperado) ||
        (iniciadorEsperado != null &&
            llamada.iniciadaPor != iniciadorEsperado)) {
      throw const FormatException(
        'La respuesta de videollamada es inconsistente.',
      );
    }

    return llamada;
  }

  Future<ContactosVideollamadas> obtenerContactos({
    required String uidEsperado,
    required String usuarioIdEsperado,
  }) async {
    DatosVideollamada.uuid(usuarioIdEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: '$_ruta/contactos',
      uidEsperado: uidEsperado,
    );

    final resultado = ContactosVideollamadas.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    return resultado;
  }

  Future<VideollamadasActivas> obtenerActivas({
    required String uidEsperado,
    required String usuarioIdEsperado,
  }) async {
    DatosVideollamada.uuid(usuarioIdEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: '$_ruta/activas',
      uidEsperado: uidEsperado,
    );

    final resultado = VideollamadasActivas.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    return resultado;
  }

  Future<PaginaVideollamadas> obtenerHistorial({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
    int pagina = 1,
    int porPagina = 20,
  }) async {
    _verificarContacto(contacto, usuarioIdEsperado);

    DatosVideollamada.entero(pagina, 1, 10000);
    DatosVideollamada.entero(porPagina, 1, 100);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _rutaRelacion(contacto.relacionId),
      uidEsperado: uidEsperado,
      parametros: {
        'pagina': pagina.toString(),
        'por_pagina': porPagina.toString(),
      },
    );

    final resultado = PaginaVideollamadas.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    if (resultado.relacionId != contacto.relacionId ||
        resultado.pagina != pagina ||
        resultado.porPagina != porPagina ||
        resultado.videollamadas.any(
          (llamada) =>
              llamada.iniciadaPor != usuarioIdEsperado &&
              llamada.iniciadaPor != contacto.participanteId,
        )) {
      throw const FormatException('El historial recibido es inconsistente.');
    }

    return resultado;
  }

  Future<Videollamada> consultar({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
    required String videollamadaId,
  }) async {
    _verificarContacto(contacto, usuarioIdEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _rutaLlamada(contacto.relacionId, videollamadaId),
      uidEsperado: uidEsperado,
    );

    return _verificarLlamada(
      respuesta,
      contacto: contacto,
      usuarioId: usuarioIdEsperado,
      videollamadaId: videollamadaId,
    );
  }

  Future<Videollamada> iniciar({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
  }) async {
    _verificarContacto(contacto, usuarioIdEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: _rutaRelacion(contacto.relacionId),
      uidEsperado: uidEsperado,
      codigosExitosos: const [201],
    );

    return _verificarLlamada(
      respuesta,
      contacto: contacto,
      usuarioId: usuarioIdEsperado,
      estadoEsperado: EstadoVideollamada.pendiente,
      iniciadorEsperado: usuarioIdEsperado,
    );
  }

  Future<Videollamada> cambiarEstado({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
    required Videollamada llamada,
    required AccionVideollamada accion,
  }) async {
    _verificarContacto(contacto, usuarioIdEsperado);

    if (llamada.relacionId != contacto.relacionId ||
        (llamada.iniciadaPor != usuarioIdEsperado &&
            llamada.iniciadaPor != contacto.participanteId)) {
      throw ArgumentError('La llamada no corresponde al contacto.');
    }

    final iniciador = llamada.esIniciador(usuarioIdEsperado);

    final pendiente = llamada.estado == EstadoVideollamada.pendiente;

    final permitido = switch (accion) {
      AccionVideollamada.aceptar => pendiente && !iniciador,
      AccionVideollamada.rechazar => pendiente && !iniciador,
      AccionVideollamada.cancelar => pendiente && iniciador,
      AccionVideollamada.finalizar => llamada.enCurso,
    };

    if (!permitido) {
      throw StateError('La accion no corresponde al estado de la llamada.');
    }

    final estadoEsperado = switch (accion) {
      AccionVideollamada.aceptar => EstadoVideollamada.enCurso,
      AccionVideollamada.rechazar => EstadoVideollamada.cancelada,
      AccionVideollamada.cancelar => EstadoVideollamada.cancelada,
      AccionVideollamada.finalizar => EstadoVideollamada.finalizada,
    };

    final ruta = _rutaLlamada(contacto.relacionId, llamada.id);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$ruta/${accion.name}',
      uidEsperado: uidEsperado,
    );

    return _verificarLlamada(
      respuesta,
      contacto: contacto,
      usuarioId: usuarioIdEsperado,
      videollamadaId: llamada.id,
      estadoEsperado: estadoEsperado,
      iniciadorEsperado: llamada.iniciadaPor,
    );
  }

  void _verificarSesionLlamada({
    required ContactoVideollamada contacto,
    required Videollamada llamada,
    required String usuarioId,
  }) {
    _verificarContacto(contacto, usuarioId);

    DatosVideollamada.uuid(llamada.id);

    if (!llamada.enCurso ||
        llamada.relacionId != contacto.relacionId ||
        (llamada.iniciadaPor != usuarioId &&
            llamada.iniciadaPor != contacto.participanteId)) {
      throw StateError('La videollamada no se encuentra activa.');
    }
  }

  Future<SenalWebRTC> enviarSenal({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
    required Videollamada llamada,
    required ContenidoSenalWebRTC senal,
  }) async {
    _verificarSesionLlamada(
      contacto: contacto,
      llamada: llamada,
      usuarioId: usuarioIdEsperado,
    );

    final iniciador = llamada.esIniciador(usuarioIdEsperado);

    if ((senal.tipo == TipoSenalWebRTC.oferta && !iniciador) ||
        (senal.tipo == TipoSenalWebRTC.respuesta && iniciador)) {
      throw StateError('El participante no puede enviar esta senal.');
    }

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: _rutaSenales(contacto.relacionId, llamada.id),
      uidEsperado: uidEsperado,
      cuerpo: senal.toJson(),
      codigosExitosos: const [201],
      timeout: const Duration(seconds: 15),
    );

    final resultado = SenalWebRTC.fromJson(respuesta, exigirContenido: false);

    if (resultado.videollamadaId != llamada.id ||
        resultado.remitenteId != usuarioIdEsperado ||
        resultado.tipo != senal.tipo) {
      throw const FormatException(
        'No fue posible confirmar el envio de la senal.',
      );
    }

    return resultado;
  }

  Future<PaginaSenalesWebRTC> recibirSenales({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required ContactoVideollamada contacto,
    required Videollamada llamada,
    int despuesDe = 0,
    int limite = 50,
  }) async {
    _verificarSesionLlamada(
      contacto: contacto,
      llamada: llamada,
      usuarioId: usuarioIdEsperado,
    );

    DatosVideollamada.entero(despuesDe, 0, SenalWebRTC.maximoCursor);

    DatosVideollamada.entero(limite, 1, 100);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _rutaSenales(contacto.relacionId, llamada.id),
      uidEsperado: uidEsperado,
      parametros: {
        'despues_de': despuesDe.toString(),
        'limite': limite.toString(),
      },
      timeout: const Duration(seconds: 10),
    );

    final resultado = PaginaSenalesWebRTC.fromJson(
      respuesta,
      despuesDe: despuesDe,
      limite: limite,
      remitenteEsperado: contacto.participanteId,
    );

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    if (resultado.videollamadaId != llamada.id) {
      throw const FormatException(
        'Las senales no pertenecen a esta videollamada.',
      );
    }

    final iniciador = llamada.esIniciador(usuarioIdEsperado);

    for (final senal in resultado.senales) {
      if ((iniciador && senal.tipo == TipoSenalWebRTC.oferta) ||
          (!iniciador && senal.tipo == TipoSenalWebRTC.respuesta)) {
        throw const FormatException(
          'Senal incompatible con el participante remoto.',
        );
      }
    }

    return resultado;
  }
}
