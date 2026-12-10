import 'dart:async';
import 'dart:convert';

import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/actualizacion_aplicacion.dart';
import 'json_estricto_service.dart';
import 'retry_after_service.dart';

enum TipoErrorActualizacion {
  parametrosInvalidos,
  limiteSolicitudes,
  servicioNoDisponible,
  respuestaInvalida,
  tiempoAgotado,
  conexion,
  respuestaHttp,
}

class ActualizacionException implements Exception {
  final TipoErrorActualizacion tipo;
  final int? codigoHttp;
  final Duration? reintentarDespues;

  const ActualizacionException(
    this.tipo, {
    this.codigoHttp,
    this.reintentarDespues,
  });

  @override
  String toString() {
    return 'No fue posible consultar las actualizaciones.';
  }
}

class ActualizacionesService {
  static const tiempoMaximo = Duration(seconds: 15);
  static const maximoRespuestaBytes = 65536;

  final http.Client Function() _crearCliente;
  final DateTime Function() _ahora;

  ActualizacionesService({
    http.Client Function()? crearCliente,
    DateTime Function()? ahora,
  }) : _crearCliente = crearCliente ?? http.Client.new,
       _ahora = ahora ?? DateTime.now;

  Future<ActualizacionAplicacion> consultar({
    required int versionCodigo,
    String canal = 'beta',
  }) async {
    if (versionCodigo < 1 ||
        versionCodigo > maximoCodigoVersion ||
        (canal != 'beta' && canal != 'estable')) {
      throw const ActualizacionException(
        TipoErrorActualizacion.parametrosInvalidos,
      );
    }

    final direccion = Uri.https(
      'api.neuromedx.site',
      '/actualizaciones/android',
      {'version_codigo': versionCodigo.toString(), 'canal': canal},
    );

    final cliente = _crearCliente();
    var completada = false;

    try {
      final resultado = await _consultar(
        cliente,
        direccion,
        versionCodigo,
        canal,
      ).timeout(tiempoMaximo);

      completada = true;
      return resultado;
    } on ActualizacionException {
      rethrow;
    } on TimeoutException {
      throw const ActualizacionException(TipoErrorActualizacion.tiempoAgotado);
    } on FormatException {
      throw const ActualizacionException(
        TipoErrorActualizacion.respuestaInvalida,
      );
    } on Exception {
      throw const ActualizacionException(TipoErrorActualizacion.conexion);
    } finally {
      try {
        cliente.close();
      } catch (_) {
        // Conservar el error original, incluido Retry-After.
        // Si la consulta fue exitosa, rechazar su resultado.
        if (completada) {
          throw const ActualizacionException(
            TipoErrorActualizacion.respuestaInvalida,
          );
        }
      }
    }
  }

  Future<ActualizacionAplicacion> _consultar(
    http.Client cliente,
    Uri direccion,
    int versionCodigo,
    String canal,
  ) async {
    final solicitud = http.Request('GET', direccion)
      ..followRedirects = false
      ..maxRedirects = 0
      ..headers.addAll({
        'Accept': 'application/json',
        'Cache-Control': 'no-cache',
      });

    final respuesta = await cliente.send(solicitud);

    final codigo = respuesta.statusCode;

    if (codigo == 429) {
      throw ActualizacionException(
        TipoErrorActualizacion.limiteSolicitudes,
        codigoHttp: codigo,
        reintentarDespues: _leerRetryAfter(respuesta.headers['retry-after']),
      );
    }

    if (codigo == 503) {
      throw ActualizacionException(
        TipoErrorActualizacion.servicioNoDisponible,
        codigoHttp: codigo,
        reintentarDespues: _leerRetryAfter(respuesta.headers['retry-after']),
      );
    }

    if (codigo != 200) {
      throw ActualizacionException(
        TipoErrorActualizacion.respuestaHttp,
        codigoHttp: codigo,
      );
    }

    final tipoContenido = respuesta.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();

    if (tipoContenido != 'application/json') {
      throw const ActualizacionException(
        TipoErrorActualizacion.respuestaInvalida,
      );
    }

    final longitud = respuesta.contentLength;

    if (longitud != null &&
        (longitud <= 0 || longitud > maximoRespuestaBytes)) {
      throw const ActualizacionException(
        TipoErrorActualizacion.respuestaInvalida,
      );
    }

    final contenido = BytesBuilder(copy: true);

    await for (final bloque in respuesta.stream) {
      if (bloque.length > maximoRespuestaBytes - contenido.length) {
        throw const ActualizacionException(
          TipoErrorActualizacion.respuestaInvalida,
        );
      }

      contenido.add(bloque);
    }

    if (contenido.length == 0) {
      throw const ActualizacionException(
        TipoErrorActualizacion.respuestaInvalida,
      );
    }

    final texto = utf8.decode(contenido.takeBytes(), allowMalformed: false);

    final datos = JsonEstrictoService.decodificar(texto);

    if (datos is! Map<String, dynamic>) {
      throw const ActualizacionException(
        TipoErrorActualizacion.respuestaInvalida,
      );
    }

    return ActualizacionAplicacion.fromJson(
      datos,
      codigoInstalado: versionCodigo,
      canalSolicitado: canal,
    );
  }

  Duration _leerRetryAfter(String? valor) {
    return RetryAfterService.interpretar(
      valor,
      predeterminado: const Duration(seconds: 60),
      ahora: _ahora,
    );
  }
}
