import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/actualizacion_aplicacion.dart';
import 'retry_after_service.dart';

enum TipoErrorTransferenciaApk {
  urlInvalida,
  tamanoInvalido,
  transferenciaActiva,
  respuestaHttp,
  contenidoInvalido,
  longitudInvalida,
  tiempoAgotado,
  conexion,
  escritura,
  cancelada,
}

class TransferenciaApkException implements Exception {
  final TipoErrorTransferenciaApk tipo;
  final int? codigoHttp;
  final Duration? reintentarDespues;
  final bool falloLiberacion;

  const TransferenciaApkException(
    this.tipo, {
    this.codigoHttp,
    this.reintentarDespues,
    this.falloLiberacion = false,
  });

  bool get permiteReintento {
    if (falloLiberacion) return false;

    switch (tipo) {
      case TipoErrorTransferenciaApk.conexion:
      case TipoErrorTransferenciaApk.tiempoAgotado:
        return true;
      case TipoErrorTransferenciaApk.respuestaHttp:
        return const [408, 429, 500, 502, 503, 504].contains(codigoHttp);
      default:
        return false;
    }
  }

  @override
  String toString() => 'No fue posible transferir la actualizacion.';
}

class _OperacionTransferencia {
  final interrupcion = Completer<void>();

  TipoErrorTransferenciaApk? motivo;

  http.Client? cliente;
  StreamIterator<List<int>>? lector;

  Future<void>? cierreLector;

  bool _clienteCerrado = false;
  bool falloLiberacion = false;

  void cerrarCliente() {
    if (_clienteCerrado || cliente == null) {
      return;
    }

    _clienteCerrado = true;

    try {
      cliente!.close();
    } catch (_) {
      falloLiberacion = true;
    }
  }

  Future<void> cerrarLector() {
    final actual = lector;

    if (actual == null) {
      return Future<void>.value();
    }

    return cierreLector ??= _cancelarLector(actual);
  }

  Future<void> _cancelarLector(StreamIterator<List<int>> actual) async {
    try {
      await actual.cancel().timeout(const Duration(seconds: 5));
    } catch (_) {
      falloLiberacion = true;
    }
  }

  void interrumpir(TipoErrorTransferenciaApk tipo) {
    if (motivo != null) {
      return;
    }

    motivo = tipo;
    interrupcion.complete();

    cerrarCliente();

    unawaited(cerrarLector().catchError((Object _) {}));
  }

  void comprobar() {
    final error = motivo;

    if (error != null) {
      throw TransferenciaApkException(error);
    }
  }
}

class TransferenciaApkService {
  static const tiempoConexion = Duration(seconds: 15);
  static const tiempoEncabezados = Duration(seconds: 30);
  static const tiempoInactividad = Duration(seconds: 30);
  static const tiempoTotal = Duration(minutes: 30);

  static final _rutaPermitida = RegExp(
    r'https://descargas\.neuromedx\.site/android/[A-Za-z0-9_-]+\.apk',
  );

  final http.Client Function() _crearCliente;
  final DateTime Function() _ahora;

  final Duration _limiteEncabezados;
  final Duration _limiteInactividad;
  final Duration _limiteTotal;

  _OperacionTransferencia? _operacion;

  TransferenciaApkService({
    http.Client Function()? crearCliente,
    DateTime Function()? ahora,
    Duration limiteEncabezados = tiempoEncabezados,
    Duration limiteInactividad = tiempoInactividad,
    Duration limiteTotal = tiempoTotal,
  }) : _crearCliente = crearCliente ?? _clienteSeguro,
       _ahora = ahora ?? DateTime.now,
       _limiteEncabezados = limiteEncabezados,
       _limiteInactividad = limiteInactividad,
       _limiteTotal = limiteTotal {
    for (final limite in [limiteEncabezados, limiteInactividad, limiteTotal]) {
      if (limite <= Duration.zero) {
        throw ArgumentError.value(limite, 'limite');
      }
    }
  }

  bool get activa => _operacion != null;

  bool cancelar() {
    final operacion = _operacion;

    if (operacion == null || operacion.motivo != null) {
      return false;
    }

    operacion.interrumpir(TipoErrorTransferenciaApk.cancelada);

    return true;
  }

  static http.Client _clienteSeguro() {
    final cliente = HttpClient()
      ..connectionTimeout = tiempoConexion
      ..autoUncompress = false;

    return IOClient(cliente);
  }

  static bool _urlValida(Uri url) {
    final texto = url.toString();
    final coincidencia = _rutaPermitida.matchAsPrefix(texto);

    return texto.length <= 2048 &&
        coincidencia != null &&
        coincidencia.end == texto.length &&
        url.scheme == 'https' &&
        url.host == 'descargas.neuromedx.site' &&
        !url.hasPort &&
        !url.hasQuery &&
        !url.hasFragment &&
        url.userInfo.isEmpty;
  }

  Future<int> transferir({
    required Uri url,
    required int tamanoEsperado,
    required Future<void> Function(List<int>) recibirBloque,
  }) async {
    if (!_urlValida(url)) {
      throw const TransferenciaApkException(
        TipoErrorTransferenciaApk.urlInvalida,
      );
    }

    if (tamanoEsperado < 1 || tamanoEsperado > maximoTamanoApk) {
      throw const TransferenciaApkException(
        TipoErrorTransferenciaApk.tamanoInvalido,
      );
    }

    if (activa) {
      throw const TransferenciaApkException(
        TipoErrorTransferenciaApk.transferenciaActiva,
      );
    }

    final operacion = _OperacionTransferencia();
    TransferenciaApkException? causaOriginal;

    _operacion = operacion;

    final temporizador = Timer(
      _limiteTotal,
      () => operacion.interrumpir(TipoErrorTransferenciaApk.tiempoAgotado),
    );

    try {
      try {
        final cliente = _crearCliente();

        operacion.cliente = cliente;
        operacion.comprobar();

        final solicitud = http.Request('GET', url)
          ..followRedirects = false
          ..maxRedirects = 0
          ..headers.addAll({
            'Accept':
                'application/vnd.android.package-archive, '
                'application/octet-stream',
            'Accept-Encoding': 'identity',
            'Cache-Control': 'no-cache',
          });

        final respuesta = await Future.any<http.StreamedResponse>([
          cliente.send(solicitud).timeout(_limiteEncabezados),
          operacion.interrupcion.future.then<http.StreamedResponse>(
            (_) => throw TransferenciaApkException(operacion.motivo!),
          ),
        ]);

        operacion.comprobar();

        if (respuesta.statusCode != 200) {
          final codigo = respuesta.statusCode;

          final espera = codigo == 429 || codigo == 503
              ? RetryAfterService.interpretar(
                  respuesta.headers['retry-after'],
                  predeterminado: const Duration(seconds: 30),
                  ahora: _ahora,
                )
              : null;

          throw TransferenciaApkException(
            TipoErrorTransferenciaApk.respuestaHttp,
            codigoHttp: codigo,
            reintentarDespues: espera,
          );
        }

        final tipo = respuesta.headers['content-type']
            ?.split(';')
            .first
            .trim()
            .toLowerCase();

        final codificacion = respuesta.headers['content-encoding']
            ?.trim()
            .toLowerCase();

        if ((tipo != 'application/vnd.android.package-archive' &&
                tipo != 'application/octet-stream') ||
            (codificacion != null && codificacion != 'identity') ||
            respuesta.headers.containsKey('content-range')) {
          throw const TransferenciaApkException(
            TipoErrorTransferenciaApk.contenidoInvalido,
          );
        }

        final longitud = respuesta.contentLength;

        if (longitud != null && longitud != tamanoEsperado) {
          throw const TransferenciaApkException(
            TipoErrorTransferenciaApk.longitudInvalida,
          );
        }

        final lector = StreamIterator<List<int>>(respuesta.stream);

        operacion.lector = lector;

        var recibidos = 0;

        while (await lector.moveNext().timeout(_limiteInactividad)) {
          operacion.comprobar();

          final bloque = lector.current;

          if (bloque.isEmpty) {
            continue;
          }

          if (bloque.length > tamanoEsperado - recibidos) {
            throw const TransferenciaApkException(
              TipoErrorTransferenciaApk.longitudInvalida,
            );
          }

          try {
            await recibirBloque(bloque);
          } on Exception {
            operacion.comprobar();

            throw const TransferenciaApkException(
              TipoErrorTransferenciaApk.escritura,
            );
          }

          operacion.comprobar();

          recibidos += bloque.length;
        }

        operacion.comprobar();

        if (recibidos != tamanoEsperado) {
          throw const TransferenciaApkException(
            TipoErrorTransferenciaApk.longitudInvalida,
          );
        }

        return recibidos;
      } on TransferenciaApkException {
        rethrow;
      } on TimeoutException {
        operacion.comprobar();

        throw const TransferenciaApkException(
          TipoErrorTransferenciaApk.tiempoAgotado,
        );
      } on Exception {
        operacion.comprobar();

        throw const TransferenciaApkException(
          TipoErrorTransferenciaApk.conexion,
        );
      }
    } on TransferenciaApkException catch (error) {
      causaOriginal = error;
      rethrow;
    } finally {
      temporizador.cancel();

      try {
        operacion.cerrarCliente();
      } finally {
        try {
          await operacion.cerrarLector();
        } finally {
          _operacion = null;
        }
      }

      if (operacion.falloLiberacion) {
        throw TransferenciaApkException(
          causaOriginal?.tipo ?? TipoErrorTransferenciaApk.escritura,
          codigoHttp: causaOriginal?.codigoHttp,
          reintentarDespues: causaOriginal?.reintentarDespues,
          falloLiberacion: true,
        );
      }
    }
  }
}
