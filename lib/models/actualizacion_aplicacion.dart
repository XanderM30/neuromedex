enum EstadoActualizacion {
  sinPublicaciones,
  actualizado,
  disponible,
  requerida,
  versionSuperior,
}

const paqueteAndroidOficial = 'com.example.neuromedex';

const certificadoAndroidOficial =
    'd94cc28d0c0d811e83ba428a9fa103bd3'
    'da99ecf516a513db4ad4251d7a16f7a';

const maximoCodigoVersion = 2100000000;
const maximoTamanoApk = 536870912;

Never _invalido() {
  throw const FormatException('Respuesta de actualizacion invalida.');
}

String _cadena(Object? valor) {
  if (valor is! String) _invalido();
  return valor;
}

int _entero(Object? valor, int minimo, int maximo) {
  if (valor is! int || valor < minimo || valor > maximo) {
    _invalido();
  }
  return valor;
}

bool _booleano(Object? valor) {
  if (valor is! bool) _invalido();
  return valor;
}

String _canal(Object? valor) {
  if (valor != 'beta' && valor != 'estable') {
    _invalido();
  }
  return valor as String;
}

bool _coincideCompleto(RegExp patron, String valor) {
  final coincidencia = patron.matchAsPrefix(valor);
  return coincidencia != null && coincidencia.end == valor.length;
}

void _validarCampos(Map<String, dynamic> json, Set<String> esperados) {
  if (json.length != esperados.length || !esperados.every(json.containsKey)) {
    _invalido();
  }
}

DateTime _fechaEstricta(String valor) {
  final patron = RegExp(
    r'([0-9]{4})-([0-9]{2})-([0-9]{2})'
    r'T([0-9]{2}):([0-9]{2}):([0-9]{2})'
    r'(?:\.([0-9]{1,6}))?'
    r'(Z|[+-][0-9]{2}:[0-9]{2})',
  );

  final coincidencia = patron.matchAsPrefix(valor);

  if (coincidencia == null || coincidencia.end != valor.length) {
    _invalido();
  }

  final anio = int.parse(coincidencia.group(1)!);
  final mes = int.parse(coincidencia.group(2)!);
  final dia = int.parse(coincidencia.group(3)!);
  final hora = int.parse(coincidencia.group(4)!);
  final minuto = int.parse(coincidencia.group(5)!);
  final segundo = int.parse(coincidencia.group(6)!);

  if (anio < 1 ||
      mes < 1 ||
      mes > 12 ||
      dia < 1 ||
      dia > 31 ||
      hora > 23 ||
      minuto > 59 ||
      segundo > 59) {
    _invalido();
  }

  final calendario = DateTime.utc(anio, mes, dia);

  if (calendario.year != anio ||
      calendario.month != mes ||
      calendario.day != dia) {
    _invalido();
  }

  final zona = coincidencia.group(8)!;

  if (zona != 'Z') {
    final horasZona = int.parse(zona.substring(1, 3));
    final minutosZona = int.parse(zona.substring(4, 6));

    if (horasZona > 23 || minutosZona > 59) {
      _invalido();
    }
  }

  final fecha = DateTime.tryParse(valor);

  if (fecha == null) _invalido();

  final utc = fecha.toUtc();

  if (utc.year < 1 || utc.year > 9999) {
    _invalido();
  }

  return utc;
}

class VersionAplicacion {
  final String plataforma;
  final String canal;
  final String nombre;
  final int codigo;
  final int minima;
  final String paquete;
  final Uri urlDescarga;
  final int tamanoBytes;
  final String sha256;
  final String certificadoSha256;
  final String notas;
  final DateTime fechaPublicacion;

  const VersionAplicacion._({
    required this.plataforma,
    required this.canal,
    required this.nombre,
    required this.codigo,
    required this.minima,
    required this.paquete,
    required this.urlDescarga,
    required this.tamanoBytes,
    required this.sha256,
    required this.certificadoSha256,
    required this.notas,
    required this.fechaPublicacion,
  });

  factory VersionAplicacion.fromJson(Map<String, dynamic> json) {
    _validarCampos(json, const {
      'plataforma',
      'canal',
      'version_nombre',
      'version_codigo',
      'version_minima',
      'identificador_paquete',
      'url_descarga',
      'tamano_bytes',
      'sha256',
      'certificado_sha256',
      'notas_version',
      'fecha_publicacion',
    });
    final plataforma = _cadena(json['plataforma']);

    if (plataforma != 'android') _invalido();

    final canal = _canal(json['canal']);

    final nombre = _cadena(json['version_nombre']);

    if (nombre.length > 32 ||
        !_coincideCompleto(RegExp(r'[0-9]+\.[0-9]+\.[0-9]+'), nombre)) {
      _invalido();
    }

    final codigo = _entero(json['version_codigo'], 1, maximoCodigoVersion);

    final minima = _entero(json['version_minima'], 1, codigo);

    final paquete = _cadena(json['identificador_paquete']);

    if (paquete != paqueteAndroidOficial) {
      _invalido();
    }

    final direccion = _cadena(json['url_descarga']);

    if (direccion.length > 2048 ||
        !_coincideCompleto(
          RegExp(
            r'https://descargas\.neuromedx\.site/'
            r'android/[A-Za-z0-9_-]+\.apk',
          ),
          direccion,
        )) {
      _invalido();
    }

    final url = Uri.tryParse(direccion);

    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'descargas.neuromedx.site' ||
        url.hasQuery ||
        url.hasFragment ||
        url.userInfo.isNotEmpty ||
        url.hasPort) {
      _invalido();
    }

    final tamano = _entero(json['tamano_bytes'], 1, maximoTamanoApk);

    final hash = _cadena(json['sha256']);

    if (!_coincideCompleto(RegExp(r'[0-9a-f]{64}'), hash)) {
      _invalido();
    }

    final certificado = _cadena(json['certificado_sha256']);

    if (certificado != certificadoAndroidOficial) {
      _invalido();
    }

    final notas = _cadena(json['notas_version']);

    if (notas.trim().isEmpty || notas.runes.length > 5000) {
      _invalido();
    }

    final fecha = _fechaEstricta(_cadena(json['fecha_publicacion']));

    return VersionAplicacion._(
      plataforma: plataforma,
      canal: canal,
      nombre: nombre,
      codigo: codigo,
      minima: minima,
      paquete: paquete,
      urlDescarga: url,
      tamanoBytes: tamano,
      sha256: hash,
      certificadoSha256: certificado,
      notas: notas.trim(),
      fechaPublicacion: fecha.toUtc(),
    );
  }
}

class ActualizacionAplicacion {
  final String plataforma;
  final String canal;
  final EstadoActualizacion estado;
  final int versionInstalada;
  final bool disponible;
  final bool obligatoria;
  final VersionAplicacion? ultimaVersion;

  const ActualizacionAplicacion._({
    required this.plataforma,
    required this.canal,
    required this.estado,
    required this.versionInstalada,
    required this.disponible,
    required this.obligatoria,
    required this.ultimaVersion,
  });

  factory ActualizacionAplicacion.fromJson(
    Map<String, dynamic> json, {
    required int codigoInstalado,
    required String canalSolicitado,
  }) {
    _validarCampos(json, const {
      'plataforma',
      'canal',
      'estado',
      'version_instalada',
      'actualizacion_disponible',
      'actualizacion_obligatoria',
      'ultima_version',
    });
    final plataforma = _cadena(json['plataforma']);

    if (plataforma != 'android') _invalido();

    final canal = _canal(json['canal']);

    if (canal != canalSolicitado) _invalido();

    final instalada = _entero(
      json['version_instalada'],
      1,
      maximoCodigoVersion,
    );

    if (instalada != codigoInstalado) {
      _invalido();
    }

    final estado = switch (json['estado']) {
      'sin_publicaciones' => EstadoActualizacion.sinPublicaciones,
      'actualizado' => EstadoActualizacion.actualizado,
      'actualizacion_disponible' => EstadoActualizacion.disponible,
      'actualizacion_requerida' => EstadoActualizacion.requerida,
      'version_superior' => EstadoActualizacion.versionSuperior,
      _ => _invalido(),
    };

    final disponible = _booleano(json['actualizacion_disponible']);

    final obligatoria = _booleano(json['actualizacion_obligatoria']);

    if (!json.containsKey('ultima_version')) {
      _invalido();
    }

    final datos = json['ultima_version'];

    VersionAplicacion? ultima;

    if (datos != null) {
      if (datos is! Map<String, dynamic>) {
        _invalido();
      }

      ultima = VersionAplicacion.fromJson(datos);

      if (ultima.canal != canal) _invalido();
    }

    final EstadoActualizacion esperado;

    if (ultima == null) {
      esperado = EstadoActualizacion.sinPublicaciones;
    } else if (instalada > ultima.codigo) {
      esperado = EstadoActualizacion.versionSuperior;
    } else if (instalada == ultima.codigo) {
      esperado = EstadoActualizacion.actualizado;
    } else if (instalada < ultima.minima) {
      esperado = EstadoActualizacion.requerida;
    } else {
      esperado = EstadoActualizacion.disponible;
    }

    final disponibleEsperada =
        esperado == EstadoActualizacion.disponible ||
        esperado == EstadoActualizacion.requerida;

    final obligatoriaEsperada = esperado == EstadoActualizacion.requerida;

    if (estado != esperado ||
        disponible != disponibleEsperada ||
        obligatoria != obligatoriaEsperada) {
      _invalido();
    }

    return ActualizacionAplicacion._(
      plataforma: plataforma,
      canal: canal,
      estado: estado,
      versionInstalada: instalada,
      disponible: disponible,
      obligatoria: obligatoria,
      ultimaVersion: ultima,
    );
  }

  bool get permiteDescarga =>
      disponible &&
      ultimaVersion != null &&
      ultimaVersion!.codigo > versionInstalada;
}
