import 'vinculacion_medica.dart';

class DocumentoMedico {
  static const categorias = <String, String>{
    'receta': 'Receta médica',
    'estudio_clinico': 'Estudio clínico',
    'documento': 'Documento médico',
    'otro': 'Otro documento',
  };

  final String id;
  final String pacienteId;
  final String nombre;
  final String tipo;
  final String categoria;
  final DateTime fechaSubida;
  final int? tamanoBytes;

  const DocumentoMedico({
    required this.id,
    required this.pacienteId,
    required this.nombre,
    required this.tipo,
    required this.categoria,
    required this.fechaSubida,
    required this.tamanoBytes,
  });

  bool get esPdf => tipo == 'application/pdf';

  String get categoriaVisible => categorias[categoria] ?? 'Otro documento';

  String get tamanoVisible {
    final bytes = tamanoBytes;

    if (bytes == null) return 'Tamaño no disponible';

    if (bytes < 1024) return '$bytes B';

    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    }

    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MiB';
  }

  static String _texto(dynamic valor) {
    if (valor is! String || valor.trim().isEmpty) {
      throw const FormatException('Metadatos del documento no válidos.');
    }

    return valor;
  }

  factory DocumentoMedico.fromJson(Map<String, dynamic> json) {
    final fecha = DateTime.tryParse(_texto(json['fecha_subida']));

    if (fecha == null) {
      throw const FormatException('Fecha del documento no válida.');
    }

    final tamano = json['tamano_bytes'];

    if (tamano != null &&
        (tamano is! int || tamano < 10 || tamano > 5 * 1024 * 1024)) {
      throw const FormatException('Tamaño del documento no válido.');
    }

    return DocumentoMedico(
      id: VinculacionMedica.validarId(json['id']),
      pacienteId: VinculacionMedica.validarId(json['paciente_id']),
      nombre: _texto(json['nombre_archivo']),
      tipo: _texto(json['tipo_archivo']),
      categoria: _texto(json['categoria']),
      fechaSubida: fecha,
      tamanoBytes: tamano as int?,
    );
  }
}

class PaginaDocumentos {
  final String pacienteId;
  final List<DocumentoMedico> documentos;
  final int total;
  final int pagina;
  final int porPagina;
  final int totalPaginas;

  const PaginaDocumentos({
    required this.pacienteId,
    required this.documentos,
    required this.total,
    required this.pagina,
    required this.porPagina,
    required this.totalPaginas,
  });

  bool get hayMas => pagina < totalPaginas;

  static int _entero(dynamic valor, int minimo) {
    if (valor is! int || valor < minimo) {
      throw const FormatException('Paginación de documentos no válida.');
    }

    return valor;
  }

  factory PaginaDocumentos.fromJson(Map<String, dynamic> json) {
    final pacienteId = VinculacionMedica.validarId(json['paciente_id']);

    final elementos = json['documentos'];

    if (elementos is! List) {
      throw const FormatException('Listado de documentos no válido.');
    }

    final documentos = <DocumentoMedico>[];
    final identificadores = <String>{};

    for (final elemento in elementos) {
      if (elemento is! Map<String, dynamic>) {
        throw const FormatException('Documento no válido.');
      }

      final documento = DocumentoMedico.fromJson(elemento);

      if (documento.pacienteId != pacienteId ||
          !identificadores.add(documento.id)) {
        throw const FormatException('Listado de documentos inconsistente.');
      }

      documentos.add(documento);
    }

    final total = _entero(json['total'], 0);
    final pagina = _entero(json['pagina'], 1);
    final porPagina = _entero(json['por_pagina'], 1);
    final totalPaginas = _entero(json['total_paginas'], 0);

    if (pagina > 10000 ||
        porPagina > 100 ||
        documentos.length > porPagina ||
        documentos.length > total ||
        totalPaginas != (total + porPagina - 1) ~/ porPagina) {
      throw const FormatException('Paginación de documentos inconsistente.');
    }

    return PaginaDocumentos(
      pacienteId: pacienteId,
      documentos: List.unmodifiable(documentos),
      total: total,
      pagina: pagina,
      porPagina: porPagina,
      totalPaginas: totalPaginas,
    );
  }
}
