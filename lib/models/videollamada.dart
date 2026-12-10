import 'vinculacion_medica.dart';

class DatosVideollamada {
  static String uuid(dynamic valor) => VinculacionMedica.validarId(valor);

  static String texto(dynamic valor) {
    if (valor is! String || valor.trim().isEmpty) {
      throw const FormatException('Texto no valido.');
    }
    return valor;
  }

  static int entero(dynamic valor, int minimo, int maximo) {
    if (valor is! int || valor < minimo || valor > maximo) {
      throw const FormatException('Numero no valido.');
    }
    return valor;
  }

  static bool booleano(dynamic valor) {
    if (valor is! bool) {
      throw const FormatException('Valor booleano no valido.');
    }
    return valor;
  }

  static DateTime fecha(dynamic valor) {
    final resultado = DateTime.tryParse(texto(valor));

    if (resultado == null || !resultado.isUtc) {
      throw const FormatException('Fecha no valida.');
    }

    return resultado;
  }

  static DateTime? fechaOpcional(dynamic valor) =>
      valor == null ? null : fecha(valor);

  static Map<String, dynamic> objeto(dynamic valor) {
    if (valor is! Map<String, dynamic>) {
      throw const FormatException('Objeto no valido.');
    }
    return valor;
  }

  static List<dynamic> lista(dynamic valor, int maximo) {
    if (valor is! List || valor.length > maximo) {
      throw const FormatException('Listado no valido.');
    }
    return valor;
  }
}

enum EstadoVideollamada {
  pendiente,
  enCurso,
  finalizada,
  cancelada,
  sinRespuesta;

  static EstadoVideollamada desdeApi(dynamic valor) {
    return switch (valor) {
      'pendiente' => pendiente,
      'en_curso' => enCurso,
      'finalizada' => finalizada,
      'cancelada' => cancelada,
      'sin_respuesta' => sinRespuesta,
      _ => throw const FormatException('Estado de videollamada desconocido.'),
    };
  }

  String get etiqueta => switch (this) {
    pendiente => 'Esperando respuesta',
    enCurso => 'En curso',
    finalizada => 'Finalizada',
    cancelada => 'Cancelada o rechazada',
    sinRespuesta => 'Sin respuesta',
  };

  bool get activa => this == pendiente || this == enCurso;
}

enum AccionVideollamada { aceptar, rechazar, cancelar, finalizar }

class ContactoVideollamada {
  final String relacionId;
  final String participanteId;
  final String nombre;
  final String apellido;

  const ContactoVideollamada({
    required this.relacionId,
    required this.participanteId,
    required this.nombre,
    required this.apellido,
  });

  String get nombreCompleto => '$nombre $apellido'.trim();

  factory ContactoVideollamada.fromJson(Map<String, dynamic> json) {
    return ContactoVideollamada(
      relacionId: DatosVideollamada.uuid(json['relacion_id']),
      participanteId: DatosVideollamada.uuid(json['participante_id']),
      nombre: DatosVideollamada.texto(json['nombre']),
      apellido: DatosVideollamada.texto(json['apellido']),
    );
  }
}

class ContactosVideollamadas {
  final String usuarioId;
  final List<ContactoVideollamada> contactos;

  const ContactosVideollamadas({
    required this.usuarioId,
    required this.contactos,
  });

  int get total => contactos.length;

  factory ContactosVideollamadas.fromJson(Map<String, dynamic> json) {
    final usuarioId = DatosVideollamada.uuid(json['usuario_id']);

    final elementos = DatosVideollamada.lista(json['contactos'], 100);

    final contactos = <ContactoVideollamada>[];
    final relaciones = <String>{};

    for (final elemento in elementos) {
      final contacto = ContactoVideollamada.fromJson(
        DatosVideollamada.objeto(elemento),
      );

      if (contacto.participanteId == usuarioId ||
          !relaciones.add(contacto.relacionId)) {
        throw const FormatException('Contacto de videollamada inconsistente.');
      }

      contactos.add(contacto);
    }

    if (json['total'] != contactos.length) {
      throw const FormatException('Total de contactos incorrecto.');
    }

    return ContactosVideollamadas(
      usuarioId: usuarioId,
      contactos: List.unmodifiable(contactos),
    );
  }
}

class Videollamada {
  final String id;
  final String relacionId;
  final String iniciadaPor;
  final EstadoVideollamada estado;

  final DateTime fechaInicio;
  final DateTime fechaExpiracion;
  final DateTime? fechaAceptacion;
  final DateTime? fechaFin;

  const Videollamada({
    required this.id,
    required this.relacionId,
    required this.iniciadaPor,
    required this.estado,
    required this.fechaInicio,
    required this.fechaExpiracion,
    required this.fechaAceptacion,
    required this.fechaFin,
  });

  bool esIniciador(String usuarioId) => iniciadaPor == usuarioId;

  bool get activa => estado.activa;

  bool get enCurso => estado == EstadoVideollamada.enCurso;

  DateTime? get limiteSesion =>
      fechaAceptacion?.add(const Duration(minutes: 60));

  factory Videollamada.fromJson(Map<String, dynamic> json) {
    final estado = EstadoVideollamada.desdeApi(json['estado']);

    final inicio = DatosVideollamada.fecha(json['fecha_inicio']);
    final expiracion = DatosVideollamada.fecha(json['fecha_expiracion']);

    final aceptacion = DatosVideollamada.fechaOpcional(
      json['fecha_aceptacion'],
    );

    final fin = DatosVideollamada.fechaOpcional(json['fecha_fin']);

    if (expiracion.isBefore(inicio) ||
        (aceptacion != null && aceptacion.isBefore(inicio)) ||
        (fin != null && fin.isBefore(inicio)) ||
        (fin != null && aceptacion != null && fin.isBefore(aceptacion))) {
      throw const FormatException('Fechas de videollamada inconsistentes.');
    }

    if (estado == EstadoVideollamada.pendiente &&
        (aceptacion != null || fin != null)) {
      throw const FormatException('Llamada pendiente inconsistente.');
    }

    if (estado == EstadoVideollamada.enCurso &&
        (aceptacion == null || fin != null)) {
      throw const FormatException('Llamada activa inconsistente.');
    }

    if (!estado.activa && fin == null) {
      throw const FormatException('Fecha de cierre ausente.');
    }

    return Videollamada(
      id: DatosVideollamada.uuid(json['id']),
      relacionId: DatosVideollamada.uuid(json['relacion_id']),
      iniciadaPor: DatosVideollamada.uuid(json['iniciada_por']),
      estado: estado,
      fechaInicio: inicio,
      fechaExpiracion: expiracion,
      fechaAceptacion: aceptacion,
      fechaFin: fin,
    );
  }
}

class VideollamadaActiva {
  final Videollamada llamada;
  final ContactoVideollamada contacto;
  final bool entrante;

  const VideollamadaActiva({
    required this.llamada,
    required this.contacto,
    required this.entrante,
  });

  factory VideollamadaActiva.fromJson(
    Map<String, dynamic> json,
    String usuarioId,
  ) {
    final llamada = Videollamada.fromJson(json);

    final participante = DatosVideollamada.objeto(json['participante']);

    final contacto = ContactoVideollamada.fromJson({
      'relacion_id': llamada.relacionId,
      'participante_id': participante['id'],
      'nombre': participante['nombre'],
      'apellido': participante['apellido'],
    });

    final entrante = DatosVideollamada.booleano(json['entrante']);

    if (!llamada.activa ||
        contacto.participanteId == usuarioId ||
        entrante != (llamada.iniciadaPor != usuarioId) ||
        (entrante && llamada.iniciadaPor != contacto.participanteId)) {
      throw const FormatException('Videollamada activa inconsistente.');
    }

    return VideollamadaActiva(
      llamada: llamada,
      contacto: contacto,
      entrante: entrante,
    );
  }
}

class VideollamadasActivas {
  final String usuarioId;
  final List<VideollamadaActiva> videollamadas;

  const VideollamadasActivas({
    required this.usuarioId,
    required this.videollamadas,
  });

  int get total => videollamadas.length;

  factory VideollamadasActivas.fromJson(Map<String, dynamic> json) {
    final usuarioId = DatosVideollamada.uuid(json['usuario_id']);

    final elementos = DatosVideollamada.lista(json['videollamadas'], 100);

    final llamadas = <VideollamadaActiva>[];
    final ids = <String>{};

    for (final elemento in elementos) {
      final llamada = VideollamadaActiva.fromJson(
        DatosVideollamada.objeto(elemento),
        usuarioId,
      );

      if (!ids.add(llamada.llamada.id)) {
        throw const FormatException('Videollamada duplicada.');
      }

      llamadas.add(llamada);
    }

    if (json['total'] != llamadas.length) {
      throw const FormatException('Total de llamadas incorrecto.');
    }

    return VideollamadasActivas(
      usuarioId: usuarioId,
      videollamadas: List.unmodifiable(llamadas),
    );
  }
}

class PaginaVideollamadas {
  final String usuarioId;
  final String relacionId;
  final List<Videollamada> videollamadas;
  final int total;
  final int pagina;
  final int porPagina;
  final int totalPaginas;

  const PaginaVideollamadas({
    required this.usuarioId,
    required this.relacionId,
    required this.videollamadas,
    required this.total,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
  });

  bool get hayMas => pagina < totalPaginas && pagina < 10000;

  factory PaginaVideollamadas.fromJson(Map<String, dynamic> json) {
    final relacionId = DatosVideollamada.uuid(json['relacion_id']);

    final pagina = DatosVideollamada.entero(json['pagina'], 1, 10000);

    final porPagina = DatosVideollamada.entero(json['por_pagina'], 1, 100);

    final total = DatosVideollamada.entero(json['total'], 0, 9007199254740991);

    final totalPaginas = DatosVideollamada.entero(
      json['total_paginas'],
      0,
      9007199254740991,
    );

    final elementos = DatosVideollamada.lista(json['videollamadas'], porPagina);

    final llamadas = <Videollamada>[];
    final ids = <String>{};

    for (final elemento in elementos) {
      final llamada = Videollamada.fromJson(DatosVideollamada.objeto(elemento));

      if (llamada.relacionId != relacionId || !ids.add(llamada.id)) {
        throw const FormatException(
          'Historial de videollamadas inconsistente.',
        );
      }

      llamadas.add(llamada);
    }

    if (llamadas.length > total ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina) {
      throw const FormatException('Paginacion inconsistente.');
    }

    return PaginaVideollamadas(
      usuarioId: DatosVideollamada.uuid(json['usuario_id']),
      relacionId: relacionId,
      videollamadas: List.unmodifiable(llamadas),
      total: total,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
    );
  }
}
