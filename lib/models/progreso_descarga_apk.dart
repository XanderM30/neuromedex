import 'actualizacion_aplicacion.dart';

class ProgresoDescargaApk {
  final int bytesRecibidos;
  final int bytesTotales;
  final Duration tiempoTranscurrido;
  final double? bytesPorSegundo;

  const ProgresoDescargaApk._({
    required this.bytesRecibidos,
    required this.bytesTotales,
    required this.tiempoTranscurrido,
    required this.bytesPorSegundo,
  });

  int get bytesPendientes => bytesTotales - bytesRecibidos;

  double get fraccion => bytesRecibidos / bytesTotales;

  double get porcentaje => fraccion * 100;

  bool get transferenciaCompleta => bytesRecibidos == bytesTotales;

  double get mebibytesRecibidos => bytesRecibidos / (1024 * 1024);

  double get mebibytesTotales => bytesTotales / (1024 * 1024);

  double? get mebibytesPorSegundo {
    final velocidad = bytesPorSegundo;

    return velocidad == null ? null : velocidad / (1024 * 1024);
  }

  double? get segundosRestantes {
    if (transferenciaCompleta) {
      return 0;
    }

    final velocidad = bytesPorSegundo;

    if (velocidad == null || velocidad <= 0) {
      return null;
    }

    final estimacion = bytesPendientes / velocidad;

    return estimacion.isFinite ? estimacion : null;
  }
}

class CalculadorProgresoDescargaApk {
  static const intervaloNotificacion = Duration(milliseconds: 250);

  final int bytesTotales;
  final Duration Function() _reloj;

  late final Duration _inicio;
  late Duration _ultimaLectura;

  Duration _ultimaNotificacion = Duration.zero;

  int _recibidos = 0;

  late ProgresoDescargaApk _actual;

  CalculadorProgresoDescargaApk({
    required this.bytesTotales,
    Duration Function()? reloj,
  }) : _reloj = reloj ?? _crearReloj() {
    if (bytesTotales < 1 || bytesTotales > maximoTamanoApk) {
      throw ArgumentError.value(bytesTotales, 'bytesTotales');
    }

    _inicio = _reloj();
    _ultimaLectura = _inicio;

    _actual = ProgresoDescargaApk._(
      bytesRecibidos: 0,
      bytesTotales: bytesTotales,
      tiempoTranscurrido: Duration.zero,
      bytesPorSegundo: null,
    );
  }

  static Duration Function() _crearReloj() {
    final cronometro = Stopwatch()..start();

    return () => cronometro.elapsed;
  }

  ProgresoDescargaApk get actual => _actual;

  ProgresoDescargaApk? registrarBloque(int cantidadBytes) {
    if (cantidadBytes <= 0) {
      throw ArgumentError.value(cantidadBytes, 'cantidadBytes');
    }

    if (cantidadBytes > bytesTotales - _recibidos) {
      throw StateError('El bloque excede el tamano esperado.');
    }

    final lectura = _reloj();

    if (lectura < _ultimaLectura) {
      throw StateError('El reloj monotono retrocedio.');
    }

    final transcurrido = lectura - _inicio;

    _ultimaLectura = lectura;
    _recibidos += cantidadBytes;

    final microsegundos = transcurrido.inMicroseconds;

    final velocidad = microsegundos > 0
        ? _recibidos * 1000000.0 / microsegundos
        : null;

    _actual = ProgresoDescargaApk._(
      bytesRecibidos: _recibidos,
      bytesTotales: bytesTotales,
      tiempoTranscurrido: transcurrido,
      bytesPorSegundo: velocidad,
    );

    final debeNotificar =
        _actual.transferenciaCompleta ||
        transcurrido - _ultimaNotificacion >= intervaloNotificacion;

    if (!debeNotificar) {
      return null;
    }

    _ultimaNotificacion = transcurrido;

    return _actual;
  }
}
