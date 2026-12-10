class PermisosClinicos {
  static const claves = <String>[
    'consultar_mediciones',
    'consultar_antecedentes',
    'consultar_reportes',
    'consultar_resultados_ia',
    'comunicacion_mensajes',
    'comunicacion_videollamadas',
  ];

  static const etiquetas = <String, String>{
    'consultar_mediciones': 'Consultar mediciones',
    'consultar_antecedentes': 'Consultar antecedentes y documentos',
    'consultar_reportes': 'Generar y consultar reportes',
    'consultar_resultados_ia': 'Consultar resultados de IA',
    'comunicacion_mensajes': 'Comunicación por mensajes',
    'comunicacion_videollamadas': 'Comunicación por videollamadas',
  };

  final Map<String, bool> valores;

  PermisosClinicos._(Map<String, bool> datos)
    : valores = Map.unmodifiable(datos);

  factory PermisosClinicos.vacios() {
    return PermisosClinicos._({for (final clave in claves) clave: false});
  }

  factory PermisosClinicos.fromJson(Map<String, dynamic> json) {
    final datos = <String, bool>{};

    for (final clave in claves) {
      final valor = json[clave];

      if (valor is! bool) {
        throw const FormatException(
          'El servidor no devolvió todos los permisos clínicos.',
        );
      }

      datos[clave] = valor;
    }

    return PermisosClinicos._(datos);
  }

  bool autorizado(String clave) => valores[clave] == true;

  PermisosClinicos cambiar(String clave, bool valor) {
    if (!claves.contains(clave)) {
      throw ArgumentError('Permiso desconocido.');
    }

    return PermisosClinicos._({...valores, clave: valor});
  }

  Map<String, bool> toJson() => Map.of(valores);
}

class VinculacionMedica {
  final String id;
  final String medicoId;
  final String pacienteId;
  final String nombre;
  final String apellido;
  final String especialidad;
  final String estado;
  final DateTime fechaSolicitud;
  final PermisosClinicos? permisos;
  final bool consentimientoVigente;
  final String? versionConsentimiento;

  const VinculacionMedica({
    required this.id,
    required this.medicoId,
    required this.pacienteId,
    required this.nombre,
    required this.apellido,
    required this.especialidad,
    required this.estado,
    required this.fechaSolicitud,
    required this.permisos,
    required this.consentimientoVigente,
    required this.versionConsentimiento,
  });

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static String validarId(dynamic valor) {
    if (valor is! String || !_uuid.hasMatch(valor)) {
      throw const FormatException('Identificador no válido.');
    }

    return valor;
  }

  static String _cadena(dynamic valor) {
    if (valor is! String || valor.trim().isEmpty) {
      throw const FormatException('Información del médico no válida.');
    }

    return valor;
  }

  factory VinculacionMedica.fromJson(Map<String, dynamic> json) {
    final estado = _cadena(json['estado']);

    if (!const {'pendiente', 'activa'}.contains(estado)) {
      throw const FormatException('Estado de vinculación no válido.');
    }

    final fecha = DateTime.tryParse(_cadena(json['fecha_solicitud']));

    if (fecha == null) {
      throw const FormatException('Fecha de solicitud no válida.');
    }

    PermisosClinicos? permisos;
    String? version;
    bool vigente = false;

    if (estado == 'activa') {
      final datos = json['permisos'];

      if (datos is! Map<String, dynamic>) {
        throw const FormatException('Permisos no disponibles.');
      }

      permisos = PermisosClinicos.fromJson(datos);

      final valorVigente = json['consentimiento_vigente'];

      if (valorVigente is! bool) {
        throw const FormatException('Consentimiento no válido.');
      }

      vigente = valorVigente;

      if (!json.containsKey('version_consentimiento')) {
        throw const FormatException(
          'El servidor todavía no dispone del contrato actualizado.',
        );
      }

      final valorVersion = json['version_consentimiento'];

      if (vigente) {
        if (valorVersion is! String ||
            !const {'1.0', '1.1', '1.2'}.contains(valorVersion)) {
          throw const FormatException('Versión de consentimiento no válida.');
        }

        version = valorVersion;
      }
    }

    return VinculacionMedica(
      id: validarId(json['id']),
      medicoId: validarId(json['medico_id']),
      pacienteId: validarId(json['paciente_id']),
      nombre: _cadena(json['nombre']),
      apellido: _cadena(json['apellido']),
      especialidad: _cadena(json['especialidad']),
      estado: estado,
      fechaSolicitud: fecha,
      permisos: permisos,
      consentimientoVigente: vigente,
      versionConsentimiento: version,
    );
  }

  String get nombreCompleto => '$nombre $apellido';

  bool get activa => estado == 'activa';

  bool get pendiente => estado == 'pendiente';
}

class PaginaVinculaciones {
  final List<VinculacionMedica> relaciones;
  final int total;
  final int pagina;
  final int porPagina;
  final int totalPaginas;

  const PaginaVinculaciones({
    required this.relaciones,
    required this.total,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
  });

  factory PaginaVinculaciones.fromJson(Map<String, dynamic> json) {
    final datos = json['relaciones'];
    final total = json['total'];
    final pagina = json['pagina'];
    final porPagina = json['por_pagina'];
    final totalPaginas = json['total_paginas'];

    if (datos is! List ||
        total is! int ||
        pagina is! int ||
        porPagina is! int ||
        totalPaginas is! int ||
        total < 0 ||
        pagina < 1 ||
        porPagina < 1 ||
        porPagina > 100 ||
        totalPaginas < 0 ||
        datos.length > porPagina ||
        datos.length > total ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina) {
      throw const FormatException('Listado de vinculaciones no válido.');
    }

    final relaciones = datos
        .map((dato) {
          if (dato is! Map<String, dynamic>) {
            throw const FormatException('Vinculación no válida.');
          }

          return VinculacionMedica.fromJson(dato);
        })
        .toList(growable: false);

    if (relaciones.map((r) => r.id).toSet().length != relaciones.length) {
      throw const FormatException('Vinculaciones duplicadas.');
    }

    return PaginaVinculaciones(
      relaciones: List.unmodifiable(relaciones),
      total: total,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
    );
  }
}
