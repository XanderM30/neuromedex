import 'dart:async';
import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';

class ClientePrueba extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest) responder;

  bool cerrado = false;

  final bool fallarCierre;
  int cierres = 0;

  ClientePrueba(this.responder, {this.fallarCierre = false});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      responder(request);

  @override
  void close() {
    cerrado = true;
    cierres++;

    if (fallarCierre) {
      throw StateError('DETALLE_PRIVADO_CIERRE');
    }
  }
}

void main() {
  final url = Uri.parse(
    'https://descargas.neuromedx.site/android/neuromedx-10.apk',
  );

  Future<void> ignorar(List<int> bloque) async {}

  TypeMatcher<TransferenciaApkException> error(TipoErrorTransferenciaApk tipo) {
    return isA<TransferenciaApkException>().having((e) => e.tipo, 'tipo', tipo);
  }

  http.StreamedResponse respuesta({
    int estado = 200,
    String tipo = 'application/octet-stream',
    int? longitud = 4,
    Map<String, String> adicionales = const {},
    List<List<int>> bloques = const [
      [1, 2],
      [3, 4],
    ],
  }) {
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(bloques),
      estado,
      contentLength: longitud,
      headers: {'content-type': tipo, ...adicionales},
    );
  }

  test('Transfiere bloques con solicitud segura', () async {
    final cliente = ClientePrueba((solicitud) async {
      expect(solicitud.url, url);
      expect(solicitud.method, 'GET');
      expect(solicitud.followRedirects, isFalse);
      expect(solicitud.maxRedirects, 0);
      expect(solicitud.headers['Accept-Encoding'], 'identity');
      expect(solicitud.headers['Authorization'], isNull);
      expect(solicitud.headers['Cookie'], isNull);

      return respuesta();
    });

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    final bloques = <List<int>>[];

    final total = await servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: (bloque) async {
        bloques.add(List<int>.of(bloque));
      },
    );

    expect(total, 4);
    expect(bloques, [
      [1, 2],
      [3, 4],
    ]);
    expect(cliente.cerrado, isTrue);
    expect(servicio.activa, isFalse);
  });

  final urlsInvalidas = [
    'http://descargas.neuromedx.site/android/a.apk',
    'https://otro.example/android/a.apk',
    'https://descargas.neuromedx.site.evil.example/android/a.apk',
    'https://descargas.neuromedx.site:8443/android/a.apk',
    'https://descargas.neuromedx.site/otra/a.apk',
    'https://descargas.neuromedx.site/android/a.zip',
    'https://descargas.neuromedx.site/android/a.apk?x=1',
    'https://descargas.neuromedx.site/android/a.apk#x',
    'https://usuario@descargas.neuromedx.site/android/a.apk',
    'https://descargas.neuromedx.site/android/sub/a.apk',
  ];

  for (var i = 0; i < urlsInvalidas.length; i++) {
    test('Rechaza URL invalida $i sin conexion', () async {
      var conexiones = 0;

      final servicio = TransferenciaApkService(
        crearCliente: () {
          conexiones++;
          throw StateError('Conexion inesperada');
        },
      );

      await expectLater(
        servicio.transferir(
          url: Uri.parse(urlsInvalidas[i]),
          tamanoEsperado: 4,
          recibirBloque: ignorar,
        ),
        throwsA(error(TipoErrorTransferenciaApk.urlInvalida)),
      );

      expect(conexiones, 0);
    });
  }

  for (final tamano in [0, -1, maximoTamanoApk + 1]) {
    test('Rechaza tamano invalido $tamano', () async {
      final servicio = TransferenciaApkService(
        crearCliente: () {
          throw StateError('Conexion inesperada');
        },
      );

      await expectLater(
        servicio.transferir(
          url: url,
          tamanoEsperado: tamano,
          recibirBloque: ignorar,
        ),
        throwsA(error(TipoErrorTransferenciaApk.tamanoInvalido)),
      );
    });
  }

  for (final estado in [206, 301, 302, 307, 308, 403, 404, 429, 503]) {
    test('Rechaza estado HTTP $estado', () async {
      final cliente = ClientePrueba((_) async => respuesta(estado: estado));

      final servicio = TransferenciaApkService(crearCliente: () => cliente);

      await expectLater(
        servicio.transferir(
          url: url,
          tamanoEsperado: 4,
          recibirBloque: ignorar,
        ),
        throwsA(
          error(
            TipoErrorTransferenciaApk.respuestaHttp,
          ).having((e) => e.codigoHttp, 'codigoHttp', estado),
        ),
      );

      expect(cliente.cerrado, isTrue);
      expect(servicio.activa, isFalse);
    });
  }

  for (final tipo in ['text/html', 'application/json', 'text/plain']) {
    test('Rechaza contenido $tipo', () async {
      final cliente = ClientePrueba((_) async => respuesta(tipo: tipo));

      await expectLater(
        TransferenciaApkService(
          crearCliente: () => cliente,
        ).transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
        throwsA(error(TipoErrorTransferenciaApk.contenidoInvalido)),
      );

      expect(cliente.cerrado, isTrue);
    });
  }

  test('Acepta tipo oficial APK', () async {
    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba(
        (_) async => respuesta(tipo: 'application/vnd.android.package-archive'),
      ),
    );

    expect(
      await servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: ignorar,
      ),
      4,
    );
  });

  test('Rechaza contenido comprimido', () async {
    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba(
        (_) async => respuesta(adicionales: {'content-encoding': 'gzip'}),
      ),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.contenidoInvalido)),
    );
  });

  test('Rechaza Content-Range', () async {
    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba(
        (_) async => respuesta(adicionales: {'content-range': 'bytes 0-3/8'}),
      ),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.contenidoInvalido)),
    );
  });

  for (final longitud in [0, 3, 5]) {
    test('Rechaza Content-Length incorrecto $longitud', () async {
      final servicio = TransferenciaApkService(
        crearCliente: () =>
            ClientePrueba((_) async => respuesta(longitud: longitud)),
      );

      await expectLater(
        servicio.transferir(
          url: url,
          tamanoEsperado: 4,
          recibirBloque: ignorar,
        ),
        throwsA(error(TipoErrorTransferenciaApk.longitudInvalida)),
      );
    });
  }

  test('Acepta longitud desconocida con total exacto', () async {
    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba((_) async => respuesta(longitud: null)),
    );

    expect(
      await servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: ignorar,
      ),
      4,
    );
  });

  test('Rechaza transferencia incompleta', () async {
    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba(
        (_) async => respuesta(
          longitud: null,
          bloques: [
            [1, 2],
          ],
        ),
      ),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.longitudInvalida)),
    );
  });

  test('Rechaza exceso antes de entregar el bloque', () async {
    var recibidos = 0;

    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba(
        (_) async => respuesta(
          longitud: null,
          bloques: [
            [1, 2],
            [3, 4, 5],
          ],
        ),
      ),
    );

    await expectLater(
      servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: (bloque) async {
          recibidos += bloque.length;
        },
      ),
      throwsA(error(TipoErrorTransferenciaApk.longitudInvalida)),
    );

    expect(recibidos, 2);
  });

  test('Controla errores de escritura y cierra cliente', () async {
    final cliente = ClientePrueba((_) async => respuesta());

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    await expectLater(
      servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: (_) async {
          throw Exception('Error de escritura');
        },
      ),
      throwsA(error(TipoErrorTransferenciaApk.escritura)),
    );

    expect(cliente.cerrado, isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Controla error de conexion', () async {
    final cliente = ClientePrueba(
      (_) async => throw http.ClientException('Error'),
    );

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.conexion)),
    );

    expect(cliente.cerrado, isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Controla timeout de transporte', () async {
    final cliente = ClientePrueba(
      (_) async => throw TimeoutException('Timeout'),
    );

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.tiempoAgotado)),
    );

    expect(cliente.cerrado, isTrue);
  });

  test('Impide transferencias simultaneas', () async {
    final pendiente = Completer<http.StreamedResponse>();

    final servicio = TransferenciaApkService(
      crearCliente: () => ClientePrueba((_) => pendiente.future),
    );

    final primera = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: ignorar,
    );

    expect(servicio.activa, isTrue);

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.transferenciaActiva)),
    );

    pendiente.complete(respuesta());

    expect(await primera, 4);
    expect(servicio.activa, isFalse);
  });

  test('Permite nueva transferencia despues de error', () async {
    var intentos = 0;

    final servicio = TransferenciaApkService(
      crearCliente: () {
        intentos++;

        return ClientePrueba(
          (_) async => respuesta(estado: intentos == 1 ? 503 : 200),
        );
      },
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.respuestaHttp)),
    );

    expect(
      await servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: ignorar,
      ),
      4,
    );

    expect(intentos, 2);
  });

  group('Retry-After de descargas APK', () {
    final ahora = DateTime.utc(2026, 12, 7, 12);

    final casos = <(int, String?, int?)>[
      (429, null, 30),
      (503, null, 30),
      (429, '120', 120),
      (503, '3600', 3600),
      (429, '0', 1),
      (503, '15', 15),
      (429, '-15', 30),
      (503, 'invalido', 30),
      (429, '1.5', 30),
      (503, '120, 180', 30),
      (429, ' 120 ', 120),
      (503, '86401', 86400),
      (429, '999999999999999999999999999', 86400),
      (503, List.filled(129, '9').join(), 30),
      (429, '', 30),
      (429, HttpDate.format(ahora.add(const Duration(seconds: 120))), 120),
      (503, HttpDate.format(ahora.subtract(const Duration(minutes: 1))), 1),
      (503, HttpDate.format(ahora.add(const Duration(days: 10))), 86400),
      (401, '120', null),
      (403, '120', null),
      (404, '120', null),
      (500, '120', null),
      (502, '120', null),
      (504, '120', null),
      (408, '120', null),
    ];

    for (var i = 0; i < casos.length; i++) {
      final (estado, cabecera, segundos) = casos[i];

      test('Retry-After caso $i HTTP $estado', () async {
        var bloquesRecibidos = 0;

        final cliente = ClientePrueba(
          (_) async => respuesta(
            estado: estado,
            adicionales: {if (cabecera != null) 'retry-after': cabecera},
          ),
        );

        final servicio = TransferenciaApkService(
          crearCliente: () => cliente,
          ahora: () => ahora,
        );

        await expectLater(
          servicio.transferir(
            url: url,
            tamanoEsperado: 4,
            recibirBloque: (_) async {
              bloquesRecibidos++;
            },
          ),
          throwsA(
            error(TipoErrorTransferenciaApk.respuestaHttp)
                .having((e) => e.codigoHttp, 'codigoHttp', estado)
                .having(
                  (e) => e.reintentarDespues,
                  'reintentarDespues',
                  segundos == null ? null : Duration(seconds: segundos),
                )
                .having(
                  (e) => e.permiteReintento,
                  'permiteReintento',
                  const [408, 429, 500, 502, 503, 504].contains(estado),
                ),
          ),
        );

        expect(bloquesRecibidos, 0);
        expect(cliente.cerrado, isTrue);
        expect(servicio.activa, isFalse);
      });
    }

    test('Retry-After redondea fracciones hacia arriba', () async {
      final cliente = ClientePrueba(
        (_) async => respuesta(
          estado: 503,
          adicionales: {
            'retry-after': HttpDate.format(
              ahora.add(const Duration(seconds: 2)),
            ),
          },
        ),
      );

      final servicio = TransferenciaApkService(
        crearCliente: () => cliente,
        ahora: () => ahora.add(const Duration(milliseconds: 500)),
      );

      await expectLater(
        servicio.transferir(
          url: url,
          tamanoEsperado: 4,
          recibirBloque: ignorar,
        ),
        throwsA(
          error(TipoErrorTransferenciaApk.respuestaHttp).having(
            (e) => e.reintentarDespues,
            'reintentarDespues',
            const Duration(seconds: 2),
          ),
        ),
      );

      expect(cliente.cerrado, isTrue);
      expect(servicio.activa, isFalse);
    });
  });

  test('HTTP 503 conserva Retry-After ante cierre fallido', () async {
    final cliente = ClientePrueba(
      (_) async => respuesta(estado: 503, adicionales: {'retry-after': '300'}),
      fallarCierre: true,
    );

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(
        error(TipoErrorTransferenciaApk.respuestaHttp)
            .having((e) => e.codigoHttp, 'HTTP', 503)
            .having(
              (e) => e.reintentarDespues,
              'espera',
              const Duration(seconds: 300),
            )
            .having((e) => e.falloLiberacion, 'cierre', isTrue)
            .having((e) => e.permiteReintento, 'reintento', isFalse)
            .having(
              (e) => e.toString(),
              'mensaje',
              isNot(contains('DETALLE_PRIVADO_CIERRE')),
            ),
      ),
    );

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Cancelar con cierre fallido no propaga excepcion privada', () async {
    final pendiente = Completer<http.StreamedResponse>();

    final cliente = ClientePrueba((_) => pendiente.future, fallarCierre: true);

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    final operacion = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: ignorar,
    );

    final comprobacion = expectLater(
      operacion,
      throwsA(
        error(
          TipoErrorTransferenciaApk.cancelada,
        ).having((e) => e.falloLiberacion, 'cierre', isTrue),
      ),
    );

    expect(servicio.cancelar(), isTrue);

    pendiente.complete(respuesta());

    await comprobacion;

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });
}
