import 'dart:convert';

import 'videollamada.dart';

enum TipoSenalWebRTC {
  oferta,
  respuesta,
  candidatoIce;

  String get valorApi => switch (this) {
    oferta => 'oferta',
    respuesta => 'respuesta',
    candidatoIce => 'candidato_ice',
  };

  static TipoSenalWebRTC desdeApi(dynamic valor) {
    return switch (valor) {
      'oferta' => oferta,
      'respuesta' => respuesta,
      'candidato_ice' => candidatoIce,
      _ => throw const FormatException('Tipo de senal WebRTC desconocido.'),
    };
  }
}

class ContenidoSenalWebRTC {
  final TipoSenalWebRTC tipo;
  final Map<String, dynamic> contenido;

  ContenidoSenalWebRTC._(this.tipo, Map<String, dynamic> contenido)
    : contenido = Map.unmodifiable(contenido);

  static String _cadena(dynamic valor, int minimo, int maximo) {
    if (valor is! String ||
        valor.runes.length < minimo ||
        valor.runes.length > maximo) {
      throw const FormatException('Contenido WebRTC no valido.');
    }

    return valor;
  }

  static String? _opcional(dynamic valor, int maximo) =>
      valor == null ? null : _cadena(valor, 0, maximo);

  factory ContenidoSenalWebRTC.desdeContenido(
    TipoSenalWebRTC tipo,
    Map<String, dynamic> contenido,
  ) {
    late Map<String, dynamic> validado;

    if (tipo == TipoSenalWebRTC.candidatoIce) {
      const permitidos = {
        'candidate',
        'sdpMid',
        'sdpMLineIndex',
        'usernameFragment',
      };

      if (contenido.keys.any((clave) => !permitidos.contains(clave))) {
        throw const FormatException('Campo ICE desconocido.');
      }

      final indice = contenido['sdpMLineIndex'];

      validado = {
        'candidate': _cadena(contenido['candidate'], 1, 4096),
        'sdpMid': _opcional(contenido['sdpMid'], 256),
        'sdpMLineIndex': indice == null
            ? null
            : DatosVideollamada.entero(indice, 0, 255),
        'usernameFragment': _opcional(contenido['usernameFragment'], 256),
      };
    } else {
      if (contenido.length != 1 || !contenido.containsKey('sdp')) {
        throw const FormatException('Descripcion SDP no valida.');
      }

      validado = {'sdp': _cadena(contenido['sdp'], 1, 60000)};
    }

    if (utf8.encode(jsonEncode(validado)).length > 64000) {
      throw const FormatException('Senal demasiado grande.');
    }

    return ContenidoSenalWebRTC._(tipo, validado);
  }

  factory ContenidoSenalWebRTC.oferta(String sdp) =>
      ContenidoSenalWebRTC.desdeContenido(TipoSenalWebRTC.oferta, {'sdp': sdp});

  factory ContenidoSenalWebRTC.respuesta(String sdp) =>
      ContenidoSenalWebRTC.desdeContenido(TipoSenalWebRTC.respuesta, {
        'sdp': sdp,
      });

  factory ContenidoSenalWebRTC.candidatoIce({
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
    String? usernameFragment,
  }) => ContenidoSenalWebRTC.desdeContenido(TipoSenalWebRTC.candidatoIce, {
    'candidate': candidate,
    'sdpMid': sdpMid,
    'sdpMLineIndex': sdpMLineIndex,
    'usernameFragment': usernameFragment,
  });

  Map<String, dynamic> toJson() => {
    'tipo': tipo.valorApi,
    'contenido': contenido,
  };
}

class SenalWebRTC {
  static const maximoCursor = 9007199254740991;

  final int id;
  final String videollamadaId;
  final String remitenteId;
  final TipoSenalWebRTC tipo;

  final DateTime fechaCreacion;
  final DateTime fechaExpiracion;

  final ContenidoSenalWebRTC? contenido;

  const SenalWebRTC({
    required this.id,
    required this.videollamadaId,
    required this.remitenteId,
    required this.tipo,
    required this.fechaCreacion,
    required this.fechaExpiracion,
    required this.contenido,
  });

  factory SenalWebRTC.fromJson(
    Map<String, dynamic> json, {
    bool exigirContenido = true,
  }) {
    final tipo = TipoSenalWebRTC.desdeApi(json['tipo']);

    final creacion = DatosVideollamada.fecha(json['fecha_creacion']);

    final expiracion = DatosVideollamada.fecha(json['fecha_expiracion']);

    if (expiracion.isBefore(creacion)) {
      throw const FormatException('Expiracion de senal incorrecta.');
    }

    final datos = json['contenido'];

    if (exigirContenido && datos == null) {
      throw const FormatException('Contenido de senal ausente.');
    }

    return SenalWebRTC(
      id: DatosVideollamada.entero(json['id'], 1, maximoCursor),
      videollamadaId: DatosVideollamada.uuid(json['videollamada_id']),
      remitenteId: DatosVideollamada.uuid(json['remitente_id']),
      tipo: tipo,
      fechaCreacion: creacion,
      fechaExpiracion: expiracion,
      contenido: datos == null
          ? null
          : ContenidoSenalWebRTC.desdeContenido(
              tipo,
              DatosVideollamada.objeto(datos),
            ),
    );
  }
}

class PaginaSenalesWebRTC {
  final String videollamadaId;
  final String usuarioId;
  final List<SenalWebRTC> senales;
  final int cursor;
  final bool hayMas;

  const PaginaSenalesWebRTC({
    required this.videollamadaId,
    required this.usuarioId,
    required this.senales,
    required this.cursor,
    required this.hayMas,
  });

  factory PaginaSenalesWebRTC.fromJson(
    Map<String, dynamic> json, {
    required int despuesDe,
    required int limite,
    required String remitenteEsperado,
  }) {
    DatosVideollamada.entero(despuesDe, 0, SenalWebRTC.maximoCursor);

    DatosVideollamada.entero(limite, 1, 100);

    DatosVideollamada.uuid(remitenteEsperado);

    final llamadaId = DatosVideollamada.uuid(json['videollamada_id']);

    final usuarioId = DatosVideollamada.uuid(json['usuario_id']);

    if (usuarioId == remitenteEsperado) {
      throw const FormatException('Remitente remoto incorrecto.');
    }

    final elementos = DatosVideollamada.lista(json['senales'], limite);

    final senales = <SenalWebRTC>[];
    var ultimoId = despuesDe;

    for (final elemento in elementos) {
      final senal = SenalWebRTC.fromJson(DatosVideollamada.objeto(elemento));

      if (senal.videollamadaId != llamadaId ||
          senal.remitenteId != remitenteEsperado ||
          senal.id <= ultimoId) {
        throw const FormatException('Secuencia de senalizacion inconsistente.');
      }

      ultimoId = senal.id;
      senales.add(senal);
    }

    final cursor = DatosVideollamada.entero(
      json['cursor'],
      0,
      SenalWebRTC.maximoCursor,
    );

    final hayMas = DatosVideollamada.booleano(json['hay_mas']);

    if (cursor != ultimoId || (hayMas && senales.length != limite)) {
      throw const FormatException('Cursor de senal incorrecto.');
    }

    return PaginaSenalesWebRTC(
      videollamadaId: llamadaId,
      usuarioId: usuarioId,
      senales: List.unmodifiable(senales),
      cursor: cursor,
      hayMas: hayMas,
    );
  }
}
