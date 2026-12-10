class DatosNotificacion {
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

  static int entero(dynamic valor) {
    if (valor is! int || valor < 0) {
      throw const FormatException('Cantidad no valida.');
    }

    return valor;
  }

  static bool booleano(dynamic valor) {
    if (valor is! bool) {
      throw const FormatException('Estado no valido.');
    }

    return valor;
  }

  static String texto(dynamic valor, int maximo) {
    if (valor is! String ||
        valor.trim().isEmpty ||
        valor.runes.length > maximo) {
      throw const FormatException('Texto no valido.');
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
}

class Notificacion {
  const Notificacion({
    required this.id,
    required this.usuarioId,
    required this.tipo,
    required this.titulo,
    required this.mensaje,
    required this.referenciaId,
    required this.leida,
    required this.fechaCreacion,
  });

  static const tipos = <String, String>{
    'solicitud_medico': 'Solicitud de vinculaci\u00f3n',
    'solicitud_aceptada': 'Solicitud aceptada',
    'solicitud_rechazada': 'Solicitud rechazada',
    'consentimiento_revocado': 'Consentimiento revocado',
    'mensaje_nuevo': 'Nuevo mensaje',
    'videollamada': 'Videollamada',
    'nueva_medicion': 'Nueva medici\u00f3n',
    'alerta_salud': 'Alerta de salud',
    'reporte_generado': 'Reporte generado',
    'resultado_ia': 'Resultado de IA',
    'dispositivo': 'Dispositivo',
  };

  final String id;
  final String usuarioId;
  final String tipo;
  final String titulo;
  final String mensaje;
  final String? referenciaId;
  final bool leida;
  final DateTime fechaCreacion;

  String get tipoVisible => tipos[tipo] ?? 'Notificaci\u00f3n';

  bool get esAlerta => tipo == 'alerta_salud';

  factory Notificacion.fromJson(Map<String, dynamic> json) {
    final tipo = DatosNotificacion.texto(json['tipo'], 100);

    if (!tipos.containsKey(tipo)) {
      throw const FormatException('Tipo de notificacion no reconocido.');
    }

    return Notificacion(
      id: DatosNotificacion.id(json['id']),
      usuarioId: DatosNotificacion.id(json['usuario_id']),
      tipo: tipo,
      titulo: DatosNotificacion.texto(json['titulo'], 150),
      mensaje: DatosNotificacion.texto(json['mensaje'], 1000),
      referenciaId: json['referencia_id'] == null
          ? null
          : DatosNotificacion.id(json['referencia_id']),
      leida: DatosNotificacion.booleano(json['leida']),
      fechaCreacion: DatosNotificacion.fecha(json['fecha_creacion']),
    );
  }

  Notificacion marcarLeida() {
    return Notificacion(
      id: id,
      usuarioId: usuarioId,
      tipo: tipo,
      titulo: titulo,
      mensaje: mensaje,
      referenciaId: referenciaId,
      leida: true,
      fechaCreacion: fechaCreacion,
    );
  }
}

class PaginaNotificaciones {
  const PaginaNotificaciones({
    required this.usuarioId,
    required this.notificaciones,
    required this.total,
    required this.noLeidas,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
    required this.soloNoLeidas,
  });

  final String usuarioId;
  final List<Notificacion> notificaciones;
  final int total;
  final int noLeidas;
  final int pagina;
  final int porPagina;
  final int totalPaginas;
  final bool soloNoLeidas;

  bool get hayMas => pagina < totalPaginas;

  factory PaginaNotificaciones.fromJson(Map<String, dynamic> json) {
    final usuarioId = DatosNotificacion.id(json['usuario_id']);

    final total = DatosNotificacion.entero(json['total']);

    final noLeidas = DatosNotificacion.entero(json['no_leidas']);

    final pagina = DatosNotificacion.entero(json['pagina']);

    final porPagina = DatosNotificacion.entero(json['por_pagina']);

    final totalPaginas = DatosNotificacion.entero(json['total_paginas']);

    final soloNoLeidas = DatosNotificacion.booleano(json['solo_no_leidas']);

    final notificaciones = DatosNotificacion.lista(json['notificaciones'])
        .map((item) => Notificacion.fromJson(DatosNotificacion.objeto(item)))
        .toList();

    if (pagina < 1 ||
        pagina > 10000 ||
        porPagina < 1 ||
        porPagina > 100 ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina ||
        (!soloNoLeidas && noLeidas > total) ||
        (soloNoLeidas && noLeidas != total) ||
        notificaciones.length > porPagina ||
        notificaciones.length > total ||
        notificaciones.map((n) => n.id).toSet().length !=
            notificaciones.length ||
        notificaciones.any((n) => n.usuarioId != usuarioId) ||
        (soloNoLeidas && notificaciones.any((n) => n.leida))) {
      throw const FormatException('Listado de notificaciones inconsistente.');
    }

    return PaginaNotificaciones(
      usuarioId: usuarioId,
      notificaciones: List.unmodifiable(notificaciones),
      total: total,
      noLeidas: noLeidas,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
      soloNoLeidas: soloNoLeidas,
    );
  }
}

class ContadorNotificaciones {
  const ContadorNotificaciones({
    required this.usuarioId,
    required this.noLeidas,
  });

  final String usuarioId;
  final int noLeidas;

  factory ContadorNotificaciones.fromJson(Map<String, dynamic> json) {
    return ContadorNotificaciones(
      usuarioId: DatosNotificacion.id(json['usuario_id']),
      noLeidas: DatosNotificacion.entero(json['no_leidas']),
    );
  }
}

class ResultadoLecturaNotificacion {
  const ResultadoLecturaNotificacion({
    required this.id,
    required this.usuarioId,
    required this.leida,
    required this.actualizada,
  });

  final String id;
  final String usuarioId;
  final bool leida;
  final bool actualizada;

  factory ResultadoLecturaNotificacion.fromJson(Map<String, dynamic> json) {
    final leida = DatosNotificacion.booleano(json['leida']);

    if (!leida) {
      throw const FormatException('No se confirmo la lectura.');
    }

    return ResultadoLecturaNotificacion(
      id: DatosNotificacion.id(json['id']),
      usuarioId: DatosNotificacion.id(json['usuario_id']),
      leida: leida,
      actualizada: DatosNotificacion.booleano(json['actualizada']),
    );
  }
}

class ResultadoLecturaGeneral {
  const ResultadoLecturaGeneral({
    required this.usuarioId,
    required this.actualizadas,
  });

  final String usuarioId;
  final int actualizadas;

  factory ResultadoLecturaGeneral.fromJson(Map<String, dynamic> json) {
    return ResultadoLecturaGeneral(
      usuarioId: DatosNotificacion.id(json['usuario_id']),
      actualizadas: DatosNotificacion.entero(json['actualizadas']),
    );
  }
}
