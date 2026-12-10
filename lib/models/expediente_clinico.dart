import 'vinculacion_medica.dart';

class DatosExpediente {
  static const tiposSangre = <String>[
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];

  static const longitudMaxima = 5000;

  final String? tipoSangre;
  final String? alergias;
  final String? enfermedadesCronicas;
  final String? antecedentesFamiliares;
  final String? observaciones;

  const DatosExpediente({
    this.tipoSangre,
    this.alergias,
    this.enfermedadesCronicas,
    this.antecedentesFamiliares,
    this.observaciones,
  });

  static String? _validarTexto(dynamic valor) {
    if (valor == null) return null;

    if (valor is! String) {
      throw const FormatException('Campo clínico no válido.');
    }

    final texto = valor.trim();

    if (texto.runes.length > longitudMaxima) {
      throw const FormatException('El campo supera los 5000 caracteres.');
    }

    return texto.isEmpty ? null : texto;
  }

  static String? _validarTipoSangre(dynamic valor) {
    if (valor == null) return null;

    if (valor is! String || !tiposSangre.contains(valor)) {
      throw const FormatException('Tipo sanguíneo no válido.');
    }

    return valor;
  }

  factory DatosExpediente.fromJson(Map<String, dynamic> json) {
    const campos = [
      'tipo_sangre',
      'alergias',
      'enfermedades_cronicas',
      'antecedentes_familiares',
      'observaciones',
    ];

    if (campos.any((campo) => !json.containsKey(campo))) {
      throw const FormatException(
        'El expediente contiene información incompleta.',
      );
    }

    return DatosExpediente(
      tipoSangre: _validarTipoSangre(json['tipo_sangre']),
      alergias: _validarTexto(json['alergias']),
      enfermedadesCronicas: _validarTexto(json['enfermedades_cronicas']),
      antecedentesFamiliares: _validarTexto(json['antecedentes_familiares']),
      observaciones: _validarTexto(json['observaciones']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'tipo_sangre': _validarTipoSangre(tipoSangre),
      'alergias': _validarTexto(alergias),
      'enfermedades_cronicas': _validarTexto(enfermedadesCronicas),
      'antecedentes_familiares': _validarTexto(antecedentesFamiliares),
      'observaciones': _validarTexto(observaciones),
    };
  }
}

class ExpedienteClinico {
  final String pacienteId;
  final String? id;
  final DatosExpediente datos;
  final DateTime? fechaCreacion;
  final DateTime? fechaActualizacion;

  const ExpedienteClinico({
    required this.pacienteId,
    required this.id,
    required this.datos,
    required this.fechaCreacion,
    required this.fechaActualizacion,
  });

  bool get existe => id != null;

  static DateTime _validarFecha(dynamic valor) {
    if (valor is! String) {
      throw const FormatException('Fecha del expediente no válida.');
    }

    final fecha = DateTime.tryParse(valor);

    if (fecha == null) {
      throw const FormatException('Fecha del expediente no válida.');
    }

    return fecha;
  }

  factory ExpedienteClinico.fromJson(Map<String, dynamic> json) {
    final pacienteId = VinculacionMedica.validarId(json['paciente_id']);

    if (!json.containsKey('expediente')) {
      throw const FormatException('Respuesta del expediente incompleta.');
    }

    final expediente = json['expediente'];

    if (expediente == null) {
      return ExpedienteClinico(
        pacienteId: pacienteId,
        id: null,
        datos: const DatosExpediente(),
        fechaCreacion: null,
        fechaActualizacion: null,
      );
    }

    if (expediente is! Map<String, dynamic>) {
      throw const FormatException('Expediente clínico no válido.');
    }

    if (expediente['paciente_id'] != pacienteId) {
      throw const FormatException('El expediente no corresponde al paciente.');
    }

    return ExpedienteClinico(
      pacienteId: pacienteId,
      id: VinculacionMedica.validarId(expediente['id']),
      datos: DatosExpediente.fromJson(expediente),
      fechaCreacion: _validarFecha(expediente['fecha_creacion']),
      fechaActualizacion: _validarFecha(expediente['fecha_actualizacion']),
    );
  }
}
