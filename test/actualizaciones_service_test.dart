import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/actualizaciones_service.dart';

Map<String, dynamic> respuestaValida({
  int instalada = 1,
  String canal = 'beta',
}) => {
  'plataforma': 'android',
  'canal': canal,
  'estado': 'sin_publicaciones',
  'version_instalada': instalada,
  'actualizacion_disponible': false,
  'actualizacion_obligatoria': false,
  'ultima_version': null,
};

http.Response respuestaJson(
  Object? datos, {
  int codigo = 200,
  Map<String, String>? headers,
}) => http.Response(
  jsonEncode(datos),
  codigo,
  headers: {'content-type': 'application/json; charset=utf-8', ...?headers},
);

ActualizacionesService servicio(
  Future<http.Response> Function(http.Request) manejador,
) => ActualizacionesService(crearCliente: () => MockClient(manejador));

Matcher errorEsperado(
  TipoErrorActualizacion tipo, {
  int? codigo,
  int? espera,
}) => throwsA(
  predicate<ActualizacionException>(
    (error) =>
        error.tipo == tipo &&
        (codigo == null || error.codigoHttp == codigo) &&
        (espera == null || error.reintentarDespues?.inSeconds == espera),
  ),
);

class ClienteControlado extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) manejador;

  bool cerrado = false;

  final bool fallarCierre;
  int cierres = 0;

  ClienteControlado(this.manejador, {this.fallarCierre = false});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      manejador(request);

  @override
  void close() {
    cerrado = true;
    cierres++;
    super.close();

    if (fallarCierre) {
      throw StateError('DETALLE_PRIVADO_CIERRE');
    }
  }
}

void main() {
  group('Contrato canonico de canales', () {
    test(
      'Identificador no autorizado rechazado antes de crear cliente',
      () async {
        final api = ActualizacionesService(
          crearCliente: () {
            fail('No debe crearse un cliente HTTP.');
          },
        );

        await expectLater(
          api.consultar(versionCodigo: 3, canal: 'stable'),
          errorEsperado(TipoErrorActualizacion.parametrosInvalidos),
        );
      },
    );

    test('Respuesta con identificador no autorizado rechazada', () async {
      final api = servicio((solicitud) async {
        expect(solicitud.url.queryParameters['canal'], 'estable');

        return respuestaJson(respuestaValida(instalada: 3, canal: 'stable'));
      });

      await expectLater(
        api.consultar(versionCodigo: 3, canal: 'estable'),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });
  });

  group('Contrato HTTP', () {
    test('HTTPS, dominio, ruta y metodo oficiales', () async {
      final api = servicio((solicitud) async {
        expect(solicitud.method, 'GET');
        expect(solicitud.url.scheme, 'https');
        expect(solicitud.url.host, 'api.neuromedx.site');
        expect(solicitud.url.path, '/actualizaciones/android');
        expect(solicitud.url.queryParameters, {
          'version_codigo': '1',
          'canal': 'beta',
        });

        return respuestaJson(respuestaValida());
      });

      final resultado = await api.consultar(versionCodigo: 1);

      expect(resultado.estado, EstadoActualizacion.sinPublicaciones);
    });

    test('Canal estable', () async {
      final api = servicio((solicitud) async {
        expect(solicitud.url.queryParameters['canal'], 'estable');

        return respuestaJson(respuestaValida(canal: 'estable'));
      });

      final resultado = await api.consultar(versionCodigo: 1, canal: 'estable');

      expect(resultado.canal, 'estable');
    });

    test('Sin credenciales ni datos personales', () async {
      final api = servicio((solicitud) async {
        expect(solicitud.headers.containsKey('authorization'), isFalse);
        expect(solicitud.headers.containsKey('cookie'), isFalse);
        expect(solicitud.body, isEmpty);
        expect(solicitud.url.queryParameters.length, 2);

        return respuestaJson(respuestaValida());
      });

      await api.consultar(versionCodigo: 1);
    });

    test('Cabeceras de consulta', () async {
      final api = servicio((solicitud) async {
        expect(solicitud.headers['accept'], 'application/json');
        expect(solicitud.headers['cache-control'], 'no-cache');

        return respuestaJson(respuestaValida());
      });

      await api.consultar(versionCodigo: 1);
    });

    test('Redirecciones desactivadas', () async {
      final cliente = ClienteControlado((solicitud) async {
        expect(solicitud.followRedirects, isFalse);
        expect(solicitud.maxRedirects, 0);

        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(respuestaValida()))),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ActualizacionesService(crearCliente: () => cliente);

      await api.consultar(versionCodigo: 1);
    });
  });

  group('Parametros invalidos', () {
    for (final codigo in [0, -1, 2100000001]) {
      test('Version invalida $codigo', () async {
        final api = ActualizacionesService(
          crearCliente: () {
            fail('No debe crearse un cliente HTTP.');
          },
        );

        await expectLater(
          api.consultar(versionCodigo: codigo),
          errorEsperado(TipoErrorActualizacion.parametrosInvalidos),
        );
      });
    }

    test('Canal no autorizado', () async {
      final api = ActualizacionesService(
        crearCliente: () {
          fail('No debe crearse un cliente HTTP.');
        },
      );

      await expectLater(
        api.consultar(versionCodigo: 1, canal: 'desarrollo'),
        errorEsperado(TipoErrorActualizacion.parametrosInvalidos),
      );
    });
  });

  group('Errores HTTP', () {
    for (final codigo in [301, 302, 403, 404, 500]) {
      test('HTTP $codigo rechazado', () async {
        final api = servicio((_) async {
          return http.Response('', codigo);
        });

        await expectLater(
          api.consultar(versionCodigo: 1),
          errorEsperado(TipoErrorActualizacion.respuestaHttp, codigo: codigo),
        );
      });
    }

    test('HTTP 429 con Retry-After', () async {
      final api = servicio((_) async {
        return http.Response('', 429, headers: {'retry-after': '30'});
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(
          TipoErrorActualizacion.limiteSolicitudes,
          codigo: 429,
          espera: 30,
        ),
      );
    });

    test('HTTP 429 sin Retry-After', () async {
      final api = servicio((_) async {
        return http.Response('', 429);
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(
          TipoErrorActualizacion.limiteSolicitudes,
          codigo: 429,
          espera: 60,
        ),
      );
    });

    test('HTTP 503 con Retry-After', () async {
      final api = servicio((_) async {
        return http.Response('', 503, headers: {'retry-after': '120'});
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(
          TipoErrorActualizacion.servicioNoDisponible,
          codigo: 503,
          espera: 120,
        ),
      );
    });

    test('Retry-After invalido', () async {
      final api = servicio((_) async {
        return http.Response('', 503, headers: {'retry-after': 'invalido'});
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.servicioNoDisponible, espera: 60),
      );
    });

    test('Retry-After excesivo', () async {
      final api = servicio((_) async {
        return http.Response('', 429, headers: {'retry-after': '999999'});
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.limiteSolicitudes, espera: 86400),
      );
    });
  });

  group('Validacion de respuestas', () {
    test('Contenido HTML rechazado', () async {
      final api = servicio((_) async {
        return http.Response(
          '<html>Error</html>',
          200,
          headers: {'content-type': 'text/html'},
        );
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('JSON malformado', () async {
      final api = servicio((_) async {
        return http.Response(
          '{',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('JSON no es un objeto', () async {
      final api = servicio((_) async {
        return respuestaJson([]);
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('Respuesta vacia', () async {
      final api = servicio((_) async {
        return http.Response(
          '',
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('Respuesta mayor al limite declarado', () async {
      final cliente = ClienteControlado((_) async {
        return http.StreamedResponse(
          const Stream<List<int>>.empty(),
          200,
          contentLength: 65537,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ActualizacionesService(crearCliente: () => cliente);

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('Respuesta por bloques excede el limite', () async {
      final cliente = ClienteControlado((_) async {
        return http.StreamedResponse(
          Stream.fromIterable([
            List<int>.filled(32768, 65),
            List<int>.filled(32768, 65),
            [65],
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ActualizacionesService(crearCliente: () => cliente);

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('UTF-8 invalido', () async {
      final api = servicio((_) async {
        return http.Response.bytes(
          [255, 254],
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });

    test('Modelo inconsistente rechazado', () async {
      final api = servicio((_) async {
        return respuestaJson(respuestaValida(instalada: 2));
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.respuestaInvalida),
      );
    });
  });

  group('Conexion y recursos', () {
    test('Error de conexion', () async {
      final api = servicio((_) async {
        throw http.ClientException('Error simulado');
      });

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.conexion),
      );
    });

    test('Cliente cerrado despues de respuesta correcta', () async {
      final cliente = ClienteControlado((_) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode(respuestaValida()))),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = ActualizacionesService(crearCliente: () => cliente);

      await api.consultar(versionCodigo: 1);

      expect(cliente.cerrado, isTrue);
    });

    test('Timeout real y cierre del cliente', () async {
      final pendiente = Completer<http.StreamedResponse>();

      final cliente = ClienteControlado((_) => pendiente.future);

      final api = ActualizacionesService(crearCliente: () => cliente);

      await expectLater(
        api.consultar(versionCodigo: 1),
        errorEsperado(TipoErrorActualizacion.tiempoAgotado),
      );

      expect(cliente.cerrado, isTrue);
    }, timeout: const Timeout(Duration(seconds: 25)));
  });

  test('Consulta 429 conserva espera si falla el cierre', () async {
    final cliente = ClienteControlado(
      (_) async => http.StreamedResponse(
        Stream.value(<int>[]),
        429,
        headers: {'retry-after': '300'},
      ),
      fallarCierre: true,
    );

    final api = ActualizacionesService(crearCliente: () => cliente);

    await expectLater(
      api.consultar(versionCodigo: 1),
      errorEsperado(
        TipoErrorActualizacion.limiteSolicitudes,
        codigo: 429,
        espera: 300,
      ),
    );

    expect(cliente.cierres, 1);
  });

  test('Consulta correcta rechazada cuando falla el cierre', () async {
    final cliente = ClienteControlado(
      (_) async => http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(respuestaValida()))),
        200,
        headers: {'content-type': 'application/json'},
      ),
      fallarCierre: true,
    );

    final api = ActualizacionesService(crearCliente: () => cliente);

    await expectLater(
      api.consultar(versionCodigo: 1),
      errorEsperado(TipoErrorActualizacion.respuestaInvalida),
    );

    expect(cliente.cierres, 1);
  });
}
