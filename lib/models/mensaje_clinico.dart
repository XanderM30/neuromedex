class DatosMensajeria {
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
    r'[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static String id(dynamic valor) {
    if (valor is! String || !_uuid.hasMatch(valor)) {
      throw const FormatException('Identificador no valido.');
    }
    return valor;
  }

  static String cadena(dynamic valor) {
    if (valor is! String || valor.trim().isEmpty) {
      throw const FormatException('Texto no valido.');
    }
    return valor;
  }

  static int entero(dynamic valor) {
    if (valor is! int || valor < 0) {
      throw const FormatException('Valor numerico no valido.');
    }
    return valor;
  }

  static DateTime fecha(dynamic valor) {
    if (valor is! String ||
        !RegExp(r'(?:Z|[+-]\d{2}:\d{2})$').hasMatch(valor)) {
      throw const FormatException('Fecha no valida.');
    }

    final resultado = DateTime.tryParse(valor);

    if (resultado == null) {
      throw const FormatException('Fecha no valida.');
    }

    return resultado.toUtc();
  }

  static DateTime? fechaOpcional(dynamic valor) {
    return valor == null ? null : fecha(valor);
  }

  static Map<String, dynamic> objeto(dynamic valor) {
    if (valor is! Map<String, dynamic>) {
      throw const FormatException('Objeto no valido.');
    }
    return valor;
  }

  static List<dynamic> lista(dynamic valor) {
    if (valor is! List) {
      throw const FormatException('Listado no valido.');
    }
    return valor;
  }

  static String contenido(dynamic valor) {
    final texto = cadena(valor);

    if (texto.runes.length > 4000 ||
        texto.runes.any((c) => c < 32 && !const [9, 10, 13].contains(c))) {
      throw const FormatException('Contenido no valido.');
    }

    return texto;
  }
}

class ConversacionClinica {
  const ConversacionClinica({
    required this.relacionId,
    required this.participanteId,
    required this.nombre,
    required this.apellido,
    required this.noLeidos,
    required this.ultimaActividad,
  });

  final String relacionId;
  final String participanteId;
  final String nombre;
  final String apellido;
  final int noLeidos;
  final DateTime? ultimaActividad;

  String get nombreCompleto => '$nombre $apellido'.trim();

  factory ConversacionClinica.fromJson(Map<String, dynamic> json) {
    return ConversacionClinica(
      relacionId: DatosMensajeria.id(json['relacion_id']),
      participanteId: DatosMensajeria.id(json['participante_id']),
      nombre: DatosMensajeria.cadena(json['nombre']),
      apellido: DatosMensajeria.cadena(json['apellido']),
      noLeidos: DatosMensajeria.entero(json['no_leidos']),
      ultimaActividad: DatosMensajeria.fechaOpcional(json['ultima_actividad']),
    );
  }
}

class ListadoConversaciones {
  const ListadoConversaciones({
    required this.usuarioId,
    required this.conversaciones,
    required this.total,
  });

  final String usuarioId;
  final List<ConversacionClinica> conversaciones;
  final int total;

  factory ListadoConversaciones.fromJson(Map<String, dynamic> json) {
    final usuarioId = DatosMensajeria.id(json['usuario_id']);
    final total = DatosMensajeria.entero(json['total']);

    final conversaciones = DatosMensajeria.lista(json['conversaciones'])
        .map(
          (item) => ConversacionClinica.fromJson(DatosMensajeria.objeto(item)),
        )
        .toList();

    if (total != conversaciones.length ||
        total > 100 ||
        conversaciones.map((c) => c.relacionId).toSet().length != total ||
        conversaciones.any((c) => c.participanteId == usuarioId)) {
      throw const FormatException('Listado de conversaciones inconsistente.');
    }

    return ListadoConversaciones(
      usuarioId: usuarioId,
      conversaciones: List.unmodifiable(conversaciones),
      total: total,
    );
  }
}

class MensajeClinico {
  const MensajeClinico({
    required this.id,
    required this.relacionId,
    required this.remitenteId,
    required this.contenido,
    required this.fechaEnvio,
    required this.fechaLectura,
    required this.estado,
  });

  final String id;
  final String relacionId;
  final String remitenteId;
  final String contenido;
  final DateTime fechaEnvio;
  final DateTime? fechaLectura;
  final String estado;

  bool get leido => fechaLectura != null;

  bool esPropio(String usuarioId) => remitenteId == usuarioId;

  factory MensajeClinico.fromJson(Map<String, dynamic> json) {
    final estado = DatosMensajeria.cadena(json['estado']);
    final envio = DatosMensajeria.fecha(json['fecha_envio']);
    final lectura = DatosMensajeria.fechaOpcional(json['fecha_lectura']);

    if (!const ['enviado', 'leido'].contains(estado) ||
        (estado == 'leido') != (lectura != null) ||
        (lectura != null && lectura.isBefore(envio))) {
      throw const FormatException('Estado del mensaje inconsistente.');
    }

    return MensajeClinico(
      id: DatosMensajeria.id(json['id']),
      relacionId: DatosMensajeria.id(json['relacion_id']),
      remitenteId: DatosMensajeria.id(json['remitente_id']),
      contenido: DatosMensajeria.contenido(json['contenido']),
      fechaEnvio: envio,
      fechaLectura: lectura,
      estado: estado,
    );
  }
}

class PaginaMensajes {
  const PaginaMensajes({
    required this.relacionId,
    required this.usuarioId,
    required this.mensajes,
    required this.noLeidos,
    required this.total,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
  });

  final String relacionId;
  final String usuarioId;
  final List<MensajeClinico> mensajes;
  final int noLeidos;
  final int total;
  final int pagina;
  final int porPagina;
  final int totalPaginas;

  bool get hayMas => pagina < totalPaginas;

  factory PaginaMensajes.fromJson(Map<String, dynamic> json) {
    final relacionId = DatosMensajeria.id(json['relacion_id']);
    final usuarioId = DatosMensajeria.id(json['usuario_id']);
    final pagina = DatosMensajeria.entero(json['pagina']);
    final porPagina = DatosMensajeria.entero(json['por_pagina']);
    final total = DatosMensajeria.entero(json['total']);
    final totalPaginas = DatosMensajeria.entero(json['total_paginas']);
    final noLeidos = DatosMensajeria.entero(json['no_leidos']);

    final mensajes = DatosMensajeria.lista(json['mensajes'])
        .map((item) => MensajeClinico.fromJson(DatosMensajeria.objeto(item)))
        .toList();

    if (pagina < 1 ||
        pagina > 10000 ||
        porPagina < 1 ||
        porPagina > 100 ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina ||
        noLeidos > total ||
        mensajes.length > porPagina ||
        mensajes.length > total ||
        mensajes.map((m) => m.id).toSet().length != mensajes.length ||
        mensajes.any((m) => m.relacionId != relacionId)) {
      throw const FormatException('Historial de mensajes inconsistente.');
    }

    return PaginaMensajes(
      relacionId: relacionId,
      usuarioId: usuarioId,
      mensajes: List.unmodifiable(mensajes),
      noLeidos: noLeidos,
      total: total,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
    );
  }
}

class ResultadoEnvioMensaje {
  const ResultadoEnvioMensaje({required this.mensaje, required this.creado});

  final MensajeClinico mensaje;
  final bool creado;

  factory ResultadoEnvioMensaje.fromJson(Map<String, dynamic> json) {
    final creado = json['creado'];

    if (creado is! bool) {
      throw const FormatException('Confirmacion de envio no valida.');
    }

    return ResultadoEnvioMensaje(
      mensaje: MensajeClinico.fromJson(DatosMensajeria.objeto(json['mensaje'])),
      creado: creado,
    );
  }
}
