import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:neuromedex/services/transferencia_apk_service.dart';

class ClienteRecursosPrueba extends http.BaseClient {
  final Stream<List<int>> flujo;
  final bool fallarCierre;

  int cierres = 0;

  ClienteRecursosPrueba(this.flujo, {this.fallarCierre = false});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      flujo,
      200,
      contentLength: 4,
      headers: {'content-type': 'application/octet-stream'},
    );
  }

  @override
  void close() {
    cierres++;

    if (fallarCierre) {
      throw StateError('DETALLE_PRIVADO_CLIENTE');
    }
  }
}

void main() {
  final url = Uri.parse(
    'https://descargas.neuromedx.site/android/neuromedx-10.apk',
  );

  Matcher falloLiberacion(TipoErrorTransferenciaApk tipo) {
    return isA<TransferenciaApkException>()
        .having((e) => e.tipo, 'tipo', tipo)
        .having((e) => e.falloLiberacion, 'liberacion', isTrue)
        .having((e) => e.permiteReintento, 'reintento', isFalse)
        .having(
          (e) => e.toString(),
          'confidencialidad',
          isNot(contains('DETALLE_PRIVADO')),
        );
  }

  test('Transferencia completa rechazada si falla cierre HTTP', () async {
    final cliente = ClienteRecursosPrueba(
      Stream.value(<int>[1, 2, 3, 4]),
      fallarCierre: true,
    );

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    var recibidos = 0;

    await expectLater(
      servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: (bloque) async {
          recibidos += bloque.length;
        },
      ),
      throwsA(falloLiberacion(TipoErrorTransferenciaApk.escritura)),
    );

    expect(recibidos, 4);
    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
    expect(servicio.cancelar(), isFalse);
  });

  for (final bloquear in [false, true]) {
    test(
      bloquear
          ? 'Cancelacion del lector bloqueado tiene limite'
          : 'Cancelacion del lector con excepcion es controlada',
      () async {
        final liberacion = Completer<void>();
        final primerBloque = Completer<void>();
        final inicioCancelacion = Completer<void>();

        var cancelaciones = 0;

        final flujo = StreamController<List<int>>(
          onCancel: () {
            cancelaciones++;

            if (!inicioCancelacion.isCompleted) {
              inicioCancelacion.complete();
            }

            return liberacion.future;
          },
        );

        final cliente = ClienteRecursosPrueba(flujo.stream);

        final servicio = TransferenciaApkService(
          crearCliente: () => cliente,
          limiteInactividad: const Duration(seconds: 20),
          limiteTotal: const Duration(seconds: 30),
        );

        final operacion = servicio.transferir(
          url: url,
          tamanoEsperado: 4,
          recibirBloque: (_) async {
            if (!primerBloque.isCompleted) {
              primerBloque.complete();
            }
          },
        );

        final comprobacion = expectLater(
          operacion,
          throwsA(falloLiberacion(TipoErrorTransferenciaApk.cancelada)),
        );

        try {
          flujo.add(<int>[1, 2]);

          await primerBloque.future.timeout(const Duration(seconds: 3));

          expect(servicio.activa, isTrue);

          final reloj = Stopwatch()..start();

          expect(servicio.cancelar(), isTrue);
          expect(servicio.cancelar(), isFalse);

          await inicioCancelacion.future.timeout(const Duration(seconds: 3));

          if (!bloquear) {
            liberacion.completeError(StateError('DETALLE_PRIVADO_LECTOR'));
          }

          await comprobacion.timeout(const Duration(seconds: 9));

          reloj.stop();

          if (bloquear) {
            expect(
              reloj.elapsed,
              greaterThanOrEqualTo(const Duration(seconds: 4)),
            );

            expect(reloj.elapsed, lessThan(const Duration(seconds: 9)));

            expect(liberacion.isCompleted, isFalse);
          }

          expect(cliente.cierres, 1);
          expect(cancelaciones, 1);
          expect(servicio.activa, isFalse);
          expect(servicio.cancelar(), isFalse);
        } finally {
          if (!liberacion.isCompleted) {
            liberacion.complete();
          }

          await flujo.close();
        }
      },
    );
  }
}
