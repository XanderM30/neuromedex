import 'vinculacion_medica.dart';

class ReporteMedico {
  static const seccionesDisponibles = <String, String>{
    'antecedentes': 'Antecedentes cl\u00ednicos',
    'mediciones': 'Mediciones fisiol\u00f3gicas',
    'resultados_ia': 'Resultados de inteligencia artificial',
  };

  final String id;
  final String pacienteId;
  final String medicoId;
  final String nombreArchivo;
  final String tipoReporte;
  final String generadoPor;
  final String estado;

  final DateTime fechaGeneracion;
  final DateTime periodoDesde;
  final DateTime periodoHasta;

  final int tamanoBytes;
  final List<String> secciones;

  const ReporteMedico({
    required this.id,
    required this.pacienteId,
    required this.medicoId,
    required this.nombreArchivo,
    required this.tipoReporte,
    required this.generadoPor,
    required this.estado,
    required this.fechaGeneracion,
    required this.periodoDesde,
    required this.periodoHasta,
    required this.tamanoBytes,
    required this.secciones,
  });

  bool get disponible => estado == 'disponible';

  String get titulo => 'Reporte cl\u00ednico';

  String get tamanoVisible {
    if (tamanoBytes < 1024) {
      return '$tamanoBytes B';
    }

    if (tamanoBytes < 1024 * 1024) {
      return '${(tamanoBytes / 1024).toStringAsFixed(1)} KiB';
    }

    return '${(tamanoBytes / (1024 * 1024)).toStringAsFixed(2)} MiB';
  }

  List<String> get seccionesVisibles => List.unmodifiable(
    secciones.map((seccion) => seccionesDisponibles[seccion]!),
  );

  static String _texto(dynamic valor) {
    if (valor is! String || valor.trim().isEmpty) {
      throw const FormatException('Metadatos del reporte no v\u00e1lidos.');
    }

    return valor;
  }

  static DateTime _fecha(dynamic valor) {
    final fecha = DateTime.tryParse(_texto(valor));

    if (fecha == null || !fecha.isUtc) {
      throw const FormatException('Fecha del reporte no v\u00e1lida.');
    }

    return fecha;
  }

  factory ReporteMedico.fromJson(Map<String, dynamic> json) {
    final id = VinculacionMedica.validarId(json['id']);

    final nombre = _texto(json['nombre_archivo']);
    final tipo = _texto(json['tipo_reporte']);
    final generadoPor = _texto(json['generado_por']);
    final estado = _texto(json['estado']);

    if (nombre != 'NeuroMedX_Reporte_$id.pdf' ||
        tipo != 'clinico' ||
        generadoPor != 'medico' ||
        estado != 'disponible') {
      throw const FormatException('El reporte recibido no es v\u00e1lido.');
    }

    final tamano = json['tamano_bytes'];

    if (tamano is! int || tamano < 10 || tamano > 5 * 1024 * 1024) {
      throw const FormatException('Tama\u00f1o del reporte no v\u00e1lido.');
    }

    final elementos = json['secciones'];

    if (elementos is! List ||
        elementos.isEmpty ||
        elementos.length > seccionesDisponibles.length) {
      throw const FormatException('Secciones del reporte no v\u00e1lidas.');
    }

    final secciones = <String>[];

    for (final elemento in elementos) {
      if (elemento is! String ||
          !seccionesDisponibles.containsKey(elemento) ||
          secciones.contains(elemento)) {
        throw const FormatException('Secciones del reporte inconsistentes.');
      }

      secciones.add(elemento);
    }

    final desde = _fecha(json['periodo_desde']);
    final hasta = _fecha(json['periodo_hasta']);

    if (hasta.isBefore(desde) ||
        hasta.difference(desde) > const Duration(days: 31)) {
      throw const FormatException('Periodo del reporte no v\u00e1lido.');
    }

    return ReporteMedico(
      id: id,
      pacienteId: VinculacionMedica.validarId(json['paciente_id']),
      medicoId: VinculacionMedica.validarId(json['medico_id']),
      nombreArchivo: nombre,
      tipoReporte: tipo,
      generadoPor: generadoPor,
      estado: estado,
      fechaGeneracion: _fecha(json['fecha_generacion']),
      periodoDesde: desde,
      periodoHasta: hasta,
      tamanoBytes: tamano,
      secciones: List.unmodifiable(secciones),
    );
  }
}

class PaginaReportes {
  final String pacienteId;
  final List<ReporteMedico> reportes;
  final int total;
  final int pagina;
  final int porPagina;
  final int totalPaginas;

  const PaginaReportes({
    required this.pacienteId,
    required this.reportes,
    required this.total,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
  });

  bool get hayMas => pagina < totalPaginas && pagina < 10000;

  static int _entero(dynamic valor, int minimo) {
    if (valor is! int || valor < minimo) {
      throw const FormatException(
        'Paginaci\u00f3n de reportes no v\u00e1lida.',
      );
    }

    return valor;
  }

  factory PaginaReportes.fromJson(Map<String, dynamic> json) {
    final pacienteId = VinculacionMedica.validarId(json['paciente_id']);

    final elementos = json['reportes'];

    if (elementos is! List) {
      throw const FormatException('Listado de reportes no v\u00e1lido.');
    }

    final reportes = <ReporteMedico>[];
    final identificadores = <String>{};

    for (final elemento in elementos) {
      if (elemento is! Map<String, dynamic>) {
        throw const FormatException('Reporte no v\u00e1lido.');
      }

      final reporte = ReporteMedico.fromJson(elemento);

      if (reporte.pacienteId != pacienteId ||
          !identificadores.add(reporte.id)) {
        throw const FormatException('Listado de reportes inconsistente.');
      }

      reportes.add(reporte);
    }

    final total = _entero(json['total'], 0);
    final pagina = _entero(json['pagina'], 1);
    final porPagina = _entero(json['por_pagina'], 1);
    final totalPaginas = _entero(json['total_paginas'], 0);

    if (pagina > 10000 ||
        porPagina > 100 ||
        reportes.length > porPagina ||
        reportes.length > total ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina) {
      throw const FormatException('Paginaci\u00f3n de reportes inconsistente.');
    }

    return PaginaReportes(
      pacienteId: pacienteId,
      reportes: List.unmodifiable(reportes),
      total: total,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
    );
  }
}
