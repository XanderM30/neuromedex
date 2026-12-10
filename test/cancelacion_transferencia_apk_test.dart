import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:neuromedex/services/transferencia_apk_service.dart';

class ClienteCancelacion extends http.BaseClient {
  final Future<http.StreamedResponse> Function() responder;

  int cierres = 0;

  ClienteCancelacion(this.responder);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => responder();

  @override
  void close() {
    cierres++;
  }
}

void main() {
  final url = Uri.parse('https://descargas.neuromedx.site/android/prueba.apk');

  Future<void> ignorar(List<int> bloque) async {}

  TypeMatcher<TransferenciaApkException> error(TipoErrorTransferenciaApk tipo) {
    return isA<TransferenciaApkException>().having((e) => e.tipo, 'tipo', tipo);
  }

  http.StreamedResponse respuesta(Stream<List<int>> flujo) {
    return http.StreamedResponse(
      flujo,
      200,
      contentLength: 4,
      headers: {'content-type': 'application/octet-stream'},
    );
  }

  test('Cancelar sin transferencia no produce cambios', () {
    final servicio = TransferenciaApkService();

    expect(servicio.cancelar(), isFalse);
    expect(servicio.activa, isFalse);
  });

  test('Cancela durante espera de encabezados', () async {
    final pendiente = Completer<http.StreamedResponse>();

    final cliente = ClienteCancelacion(() => pendiente.future);

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    final futuro = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: ignorar,
    );

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorTransferenciaApk.cancelada)),
    );

    expect(servicio.cancelar(), isTrue);
    expect(servicio.cancelar(), isFalse);

    await comprobacion;

    pendiente.complete(respuesta(const Stream<List<int>>.empty()));

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Cancela mientras espera un nuevo bloque', () async {
    final escuchando = Completer<void>();
    var cancelaciones = 0;

    final flujo = StreamController<List<int>>(
      onListen: () => escuchando.complete(),
      onCancel: () {
        cancelaciones++;
      },
    );

    final cliente = ClienteCancelacion(() async => respuesta(flujo.stream));

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    final futuro = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: ignorar,
    );

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorTransferenciaApk.cancelada)),
    );

    await escuchando.future;

    expect(servicio.cancelar(), isTrue);

    await comprobacion;
    await flujo.close();

    expect(cancelaciones, 1);
    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Espera la escritura activa antes de liberar', () async {
    final inicioEscritura = Completer<void>();
    final finEscritura = Completer<void>();

    final cliente = ClienteCancelacion(
      () async => respuesta(
        Stream<List<int>>.fromIterable([
          [1, 2],
          [3, 4],
        ]),
      ),
    );

    final servicio = TransferenciaApkService(crearCliente: () => cliente);

    var escrituras = 0;

    final futuro = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: (_) async {
        escrituras++;
        inicioEscritura.complete();

        await finEscritura.future;
      },
    );

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorTransferenciaApk.cancelada)),
    );

    await inicioEscritura.future;

    expect(servicio.cancelar(), isTrue);
    expect(servicio.activa, isTrue);

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.transferenciaActiva)),
    );

    finEscritura.complete();

    await comprobacion;

    expect(escrituras, 1);
    expect(servicio.activa, isFalse);
    expect(cliente.cierres, 1);
  });

  test('Aplica tiempo real de espera de encabezados', () async {
    final pendiente = Completer<http.StreamedResponse>();

    final cliente = ClienteCancelacion(() => pendiente.future);

    final servicio = TransferenciaApkService(
      crearCliente: () => cliente,
      limiteEncabezados: const Duration(milliseconds: 50),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.tiempoAgotado)),
    );

    pendiente.complete(respuesta(const Stream<List<int>>.empty()));

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Aplica tiempo real de inactividad', () async {
    final flujo = StreamController<List<int>>();

    final cliente = ClienteCancelacion(() async => respuesta(flujo.stream));

    final servicio = TransferenciaApkService(
      crearCliente: () => cliente,
      limiteInactividad: const Duration(milliseconds: 50),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.tiempoAgotado)),
    );

    await flujo.close();

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Aplica limite total durante espera de encabezados', () async {
    final pendiente = Completer<http.StreamedResponse>();

    final cliente = ClienteCancelacion(() => pendiente.future);

    final servicio = TransferenciaApkService(
      crearCliente: () => cliente,
      limiteTotal: const Duration(milliseconds: 50),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.tiempoAgotado)),
    );

    pendiente.complete(respuesta(const Stream<List<int>>.empty()));

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Aplica limite total durante recepcion', () async {
    final flujo = StreamController<List<int>>();

    final cliente = ClienteCancelacion(() async => respuesta(flujo.stream));

    final servicio = TransferenciaApkService(
      crearCliente: () => cliente,
      limiteTotal: const Duration(milliseconds: 50),
    );

    await expectLater(
      servicio.transferir(url: url, tamanoEsperado: 4, recibirBloque: ignorar),
      throwsA(error(TipoErrorTransferenciaApk.tiempoAgotado)),
    );

    await flujo.close();

    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test('Permite transferencia nueva despues de cancelar', () async {
    final pendiente = Completer<http.StreamedResponse>();

    var intentos = 0;

    final servicio = TransferenciaApkService(
      crearCliente: () {
        intentos++;

        if (intentos == 1) {
          return ClienteCancelacion(() => pendiente.future);
        }

        return ClienteCancelacion(
          () async => respuesta(Stream<List<int>>.value([1, 2, 3, 4])),
        );
      },
    );

    final futuro = servicio.transferir(
      url: url,
      tamanoEsperado: 4,
      recibirBloque: ignorar,
    );

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorTransferenciaApk.cancelada)),
    );

    servicio.cancelar();

    await comprobacion;

    pendiente.complete(respuesta(const Stream<List<int>>.empty()));

    expect(
      await servicio.transferir(
        url: url,
        tamanoEsperado: 4,
        recibirBloque: ignorar,
      ),
      4,
    );

    expect(intentos, 2);
    expect(servicio.activa, isFalse);
  });

  for (final tipo in TipoErrorTransferenciaApk.values) {
    test('Clasifica reintento para $tipo', () {
      final excepcion = TransferenciaApkException(tipo);

      expect(
        excepcion.permiteReintento,
        tipo == TipoErrorTransferenciaApk.conexion ||
            tipo == TipoErrorTransferenciaApk.tiempoAgotado,
      );
    });
  }

  for (final codigo in [
    301,
    400,
    401,
    403,
    404,
    408,
    429,
    500,
    502,
    503,
    504,
  ]) {
    test('Clasifica reintento HTTP $codigo', () {
      final excepcion = TransferenciaApkException(
        TipoErrorTransferenciaApk.respuestaHttp,
        codigoHttp: codigo,
      );

      expect(
        excepcion.permiteReintento,
        const [408, 429, 500, 502, 503, 504].contains(codigo),
      );
    });
  }

  test('Rechaza tiempos de espera invalidos', () {
    expect(
      () => TransferenciaApkService(limiteTotal: Duration.zero),
      throwsArgumentError,
    );

    expect(
      () => TransferenciaApkService(
        limiteInactividad: const Duration(seconds: -1),
      ),
      throwsArgumentError,
    );

    expect(
      () => TransferenciaApkService(limiteEncabezados: Duration.zero),
      throwsArgumentError,
    );
  });
}
