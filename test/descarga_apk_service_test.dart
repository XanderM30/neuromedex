import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/models/progreso_descarga_apk.dart';
import 'package:neuromedex/services/almacenamiento_actualizaciones_service.dart';
import 'package:neuromedex/services/descarga_apk_service.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';

class ClienteDescargaPrueba extends http.BaseClient {
  final Future<http.StreamedResponse> Function() responder;

  int solicitudes = 0;
  int cierres = 0;

  ClienteDescargaPrueba(this.responder);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    solicitudes++;

    return responder();
  }

  @override
  void close() {
    cierres++;
  }
}

void main() {
  late Directory raiz;

  final url = Uri.parse('https://descargas.neuromedx.site/android/prueba.apk');

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp('neuromedx_prueba_descarga_');
  });

  tearDown(() async {
    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  AlmacenamientoActualizacionesService almacenamiento({
    int disponibles = 1024 * 1024 * 1024,
  }) {
    return AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async => {
        'directorio': '/cache',
        'bytes_disponibles': disponibles,
      },
    );
  }

  http.StreamedResponse respuesta({
    List<List<int>> bloques = const [
      [1, 2],
      [3, 4],
    ],
    int? longitud = 4,
    int estado = 200,
  }) {
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(bloques),
      estado,
      contentLength: longitud,
      headers: {'content-type': 'application/octet-stream'},
    );
  }

  DescargaApkService crear({
    ClienteDescargaPrueba? cliente,
    AlmacenamientoActualizacionesService? espacio,
    Directory Function(String)? resolver,
  }) {
    return DescargaApkService(
      almacenamiento: espacio ?? almacenamiento(),
      transferencia: TransferenciaApkService(
        crearCliente: () =>
            cliente ?? ClienteDescargaPrueba(() async => respuesta()),
      ),
      resolverDirectorio: resolver ?? (_) => raiz,
    );
  }

  Matcher error(TipoErrorDescargaApk tipo) {
    return isA<DescargaApkException>().having((e) => e.tipo, 'tipo', tipo);
  }

  Matcher errorTransferencia(TipoErrorTransferenciaApk tipo) {
    return isA<TransferenciaApkException>().having((e) => e.tipo, 'tipo', tipo);
  }

  test('Escribe bloques en archivo fisico temporal', () async {
    final servicio = crear();

    final resultado = await servicio.descargar(url: url, tamanoEsperado: 4);

    final archivo = File(resultado.ruta);

    expect(await archivo.exists(), isTrue);
    expect(await archivo.readAsBytes(), [1, 2, 3, 4]);
    expect(await archivo.length(), 4);
    expect(resultado.tamanoBytes, 4);
    expect(resultado.ruta.endsWith('descarga.part'), isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Crea directorio exclusivo por descarga', () async {
    final servicio = crear();

    final primero = await servicio.descargar(url: url, tamanoEsperado: 4);

    final segundo = await servicio.descargar(url: url, tamanoEsperado: 4);

    expect(primero.directorio, isNot(segundo.directorio));
    expect(primero.ruta, isNot(segundo.ruta));
    expect(await File(primero.ruta).exists(), isTrue);
    expect(await File(segundo.ruta).exists(), isTrue);
    expect(await raiz.list().length, 2);
  });

  test('Notifica progreso inicial y final', () async {
    final servicio = crear();

    final eventos = <ProgresoDescargaApk>[];

    await servicio.descargar(
      url: url,
      tamanoEsperado: 4,
      alProgreso: eventos.add,
    );

    expect(eventos.first.bytesRecibidos, 0);
    expect(eventos.first.porcentaje, 0);
    expect(eventos.last.bytesRecibidos, 4);
    expect(eventos.last.porcentaje, 100);
    expect(eventos.last.transferenciaCompleta, isTrue);
  });

  for (final tamano in [0, -1, maximoTamanoApk + 1]) {
    test('Rechaza tamano invalido $tamano', () async {
      final servicio = crear();

      await expectLater(
        servicio.descargar(url: url, tamanoEsperado: tamano),
        throwsA(error(TipoErrorDescargaApk.tamanoInvalido)),
      );

      expect(await raiz.list().isEmpty, isTrue);
      expect(servicio.activa, isFalse);
    });
  }

  test('Espacio insuficiente sin iniciar HTTPS', () async {
    final cliente = ClienteDescargaPrueba(() async => respuesta());

    final servicio = crear(
      cliente: cliente,
      espacio: almacenamiento(disponibles: 0),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(
        isA<AlmacenamientoActualizacionesException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorAlmacenamiento.espacioInsuficiente,
        ),
      ),
    );

    expect(cliente.solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Rechaza directorio inexistente', () async {
    final servicio = crear(
      resolver: (_) =>
          Directory('${raiz.path}${Platform.pathSeparator}inexistente'),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(error(TipoErrorDescargaApk.almacenamiento)),
    );

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Rechaza archivo regular como raiz de almacenamiento', () async {
    final archivo = File('${raiz.path}${Platform.pathSeparator}protegido.txt');

    await archivo.writeAsString('Conservar');

    final cliente = ClienteDescargaPrueba(() async => respuesta());

    final servicio = crear(
      cliente: cliente,
      resolver: (_) => Directory(archivo.path),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(error(TipoErrorDescargaApk.almacenamiento)),
    );

    expect(cliente.solicitudes, 0);
    expect(await archivo.readAsString(), 'Conservar');
    expect(servicio.activa, isFalse);
  });

  test('Descarga utiliza raiz canonica y directorio exclusivo', () async {
    final servicio = crear();

    final resultado = await servicio.descargar(url: url, tamanoEsperado: 4);

    final directorio = Directory(resultado.directorio);
    final archivo = File(resultado.ruta);

    expect(
      await directorio.parent.resolveSymbolicLinks(),
      await raiz.resolveSymbolicLinks(),
    );

    expect(
      await FileSystemEntity.type(directorio.path, followLinks: false),
      FileSystemEntityType.directory,
    );

    expect(
      await FileSystemEntity.type(archivo.path, followLinks: false),
      FileSystemEntityType.file,
    );

    expect(await archivo.readAsBytes(), [1, 2, 3, 4]);
  });

  test(
    'Cancelacion conserva archivos inesperados dentro del temporal',
    () async {
      final cliente = ClienteDescargaPrueba(() async => respuesta());
      final servicio = crear(cliente: cliente);

      late File protegido;

      await expectLater(
        servicio.descargar(
          url: url,
          tamanoEsperado: 4,
          alProgreso: (_) {
            final directorio = raiz.listSync().whereType<Directory>().single;

            protegido = File(
              '${directorio.path}${Platform.pathSeparator}protegido.txt',
            );

            protegido.writeAsStringSync('No eliminar');

            servicio.cancelar();
          },
        ),
        throwsA(error(TipoErrorDescargaApk.limpieza)),
      );

      expect(await protegido.readAsString(), 'No eliminar');
      expect(cliente.solicitudes, 0);
      expect(servicio.activa, isFalse);
    },
  );

  test('Cancelacion conserva subdirectorios inesperados', () async {
    final cliente = ClienteDescargaPrueba(() async => respuesta());
    final servicio = crear(cliente: cliente);

    late Directory protegido;
    late File documento;

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 4,
        alProgreso: (_) {
          final directorio = raiz.listSync().whereType<Directory>().single;

          protegido = Directory(
            '${directorio.path}${Platform.pathSeparator}documentos',
          )..createSync();

          documento = File(
            '${protegido.path}${Platform.pathSeparator}archivo.txt',
          )..writeAsStringSync('Contenido protegido');

          servicio.cancelar();
        },
      ),
      throwsA(error(TipoErrorDescargaApk.limpieza)),
    );

    expect(await protegido.exists(), isTrue);
    expect(await documento.readAsString(), 'Contenido protegido');
    expect(cliente.solicitudes, 0);
    expect(servicio.activa, isFalse);
  });

  test('Elimina temporal ante URL no autorizada', () async {
    final servicio = crear();

    await expectLater(
      servicio.descargar(
        url: Uri.parse('https://example.com/prueba.apk'),
        tamanoEsperado: 4,
      ),
      throwsA(errorTransferencia(TipoErrorTransferenciaApk.urlInvalida)),
    );

    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Elimina temporal ante HTTP 503', () async {
    final cliente = ClienteDescargaPrueba(() async => respuesta(estado: 503));

    final servicio = crear(cliente: cliente);

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(
        isA<TransferenciaApkException>().having(
          (e) => e.codigoHttp,
          'codigoHttp',
          503,
        ),
      ),
    );

    expect(await raiz.list().isEmpty, isTrue);
    expect(cliente.cierres, 1);
  });

  test('Elimina archivo cuando Content-Length no coincide', () async {
    final servicio = crear(
      cliente: ClienteDescargaPrueba(() async => respuesta(longitud: 5)),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(errorTransferencia(TipoErrorTransferenciaApk.longitudInvalida)),
    );

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Elimina archivo ante transferencia incompleta', () async {
    final servicio = crear(
      cliente: ClienteDescargaPrueba(
        () async => respuesta(
          bloques: [
            [1, 2],
          ],
        ),
      ),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(errorTransferencia(TipoErrorTransferenciaApk.longitudInvalida)),
    );

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Elimina archivo ante exceso de bytes', () async {
    final servicio = crear(
      cliente: ClienteDescargaPrueba(
        () async => respuesta(
          bloques: [
            [1, 2],
            [3, 4, 5],
          ],
        ),
      ),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(errorTransferencia(TipoErrorTransferenciaApk.longitudInvalida)),
    );

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Admite longitud desconocida con total exacto', () async {
    final servicio = crear(
      cliente: ClienteDescargaPrueba(() async => respuesta(longitud: null)),
    );

    final resultado = await servicio.descargar(url: url, tamanoEsperado: 4);

    expect(await File(resultado.ruta).length(), 4);
  });

  test('Cancelar sin descarga activa no produce cambios', () {
    final servicio = crear();

    expect(servicio.cancelar(), isFalse);
    expect(servicio.activa, isFalse);
  });

  test('Cancela durante preparacion del almacenamiento', () async {
    final pendiente = Completer<Object?>();

    final cliente = ClienteDescargaPrueba(() async => respuesta());

    final servicio = crear(
      cliente: cliente,
      espacio: AlmacenamientoActualizacionesService(
        esAndroid: () => true,
        consultar: () => pendiente.future,
      ),
    );

    final futuro = servicio.descargar(url: url, tamanoEsperado: 4);

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorDescargaApk.cancelada)),
    );

    expect(servicio.activa, isTrue);
    expect(servicio.cancelar(), isTrue);
    expect(servicio.cancelar(), isFalse);

    pendiente.complete({
      'directorio': '/cache',
      'bytes_disponibles': 1024 * 1024 * 1024,
    });

    await comprobacion;

    expect(cliente.solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Cancela antes de iniciar transferencia HTTPS', () async {
    final cliente = ClienteDescargaPrueba(() async => respuesta());

    final servicio = crear(cliente: cliente);

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 4,
        alProgreso: (_) {
          servicio.cancelar();
        },
      ),
      throwsA(error(TipoErrorDescargaApk.cancelada)),
    );

    expect(cliente.solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Cancela durante recepcion y elimina temporal', () async {
    final escuchando = Completer<void>();

    final flujo = StreamController<List<int>>(
      onListen: () => escuchando.complete(),
    );

    final cliente = ClienteDescargaPrueba(
      () async => http.StreamedResponse(
        flujo.stream,
        200,
        contentLength: 4,
        headers: {'content-type': 'application/octet-stream'},
      ),
    );

    final servicio = crear(cliente: cliente);

    final futuro = servicio.descargar(url: url, tamanoEsperado: 4);

    final comprobacion = expectLater(
      futuro,
      throwsA(error(TipoErrorDescargaApk.cancelada)),
    );

    await escuchando.future;

    expect(await raiz.list().length, 1);

    expect(servicio.cancelar(), isTrue);

    await comprobacion;
    await flujo.close();

    expect(await raiz.list().isEmpty, isTrue);
    expect(cliente.cierres, 1);
    expect(servicio.activa, isFalse);
  });

  test(
    'Cancelar al recibir el ultimo bloque impide entregar archivo',
    () async {
      final servicio = crear();

      await expectLater(
        servicio.descargar(
          url: url,
          tamanoEsperado: 4,
          alProgreso: (progreso) {
            if (progreso.transferenciaCompleta) {
              servicio.cancelar();
            }
          },
        ),
        throwsA(error(TipoErrorDescargaApk.cancelada)),
      );

      expect(await raiz.list().isEmpty, isTrue);
      expect(servicio.activa, isFalse);
    },
  );

  test('Bloquea descargas simultaneas', () async {
    final pendiente = Completer<Object?>();

    final servicio = crear(
      espacio: AlmacenamientoActualizacionesService(
        esAndroid: () => true,
        consultar: () => pendiente.future,
      ),
    );

    final primero = servicio.descargar(url: url, tamanoEsperado: 4);

    final comprobacion = expectLater(
      primero,
      throwsA(error(TipoErrorDescargaApk.cancelada)),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(error(TipoErrorDescargaApk.descargaActiva)),
    );

    servicio.cancelar();

    pendiente.complete({
      'directorio': '/cache',
      'bytes_disponibles': 1024 * 1024 * 1024,
    });

    await comprobacion;

    expect(servicio.activa, isFalse);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Permite nueva descarga despues de un error', () async {
    final servicio = crear();

    await expectLater(
      servicio.descargar(
        url: Uri.parse('https://example.com/prueba.apk'),
        tamanoEsperado: 4,
      ),
      throwsA(errorTransferencia(TipoErrorTransferenciaApk.urlInvalida)),
    );

    final resultado = await servicio.descargar(url: url, tamanoEsperado: 4);

    expect(await File(resultado.ruta).length(), 4);
    expect(await raiz.list().length, 1);
  });

  test('No elimina archivos ajenos a la operacion', () async {
    final ajeno = File('${raiz.path}${Platform.pathSeparator}ajeno.txt');

    await ajeno.writeAsString('Conservar');

    final servicio = crear(
      cliente: ClienteDescargaPrueba(() async => respuesta(estado: 503)),
    );

    await expectLater(
      servicio.descargar(url: url, tamanoEsperado: 4),
      throwsA(isA<TransferenciaApkException>()),
    );

    expect(await ajeno.readAsString(), 'Conservar');
    expect(await raiz.list().length, 1);
  });

  test('Error del observador no conserva archivo parcial', () async {
    final servicio = crear();

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 4,
        alProgreso: (_) {
          throw Exception('Observador de prueba');
        },
      ),
      throwsException,
    );

    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.activa, isFalse);
  });

  test('Escribe multiples bloques sin alterar contenido', () async {
    final bloques = List.generate(128, (i) => List<int>.filled(1024, i));

    const total = 128 * 1024;

    final servicio = crear(
      cliente: ClienteDescargaPrueba(
        () async => respuesta(bloques: bloques, longitud: total),
      ),
    );

    final resultado = await servicio.descargar(url: url, tamanoEsperado: total);

    final bytes = await File(resultado.ruta).readAsBytes();

    expect(bytes.length, total);
    expect(bytes, bloques.expand((bloque) => bloque).toList());
  });

  test('HTTP 503 y limpieza fallida conservan causa tipificada', () async {
    final cliente = ClienteDescargaPrueba(() async => respuesta(estado: 503));

    final servicio = crear(cliente: cliente);
    File? protegido;

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 4,
        alProgreso: (_) {
          if (protegido != null) return;

          final directorio = raiz.listSync().whereType<Directory>().single;

          protegido = File(
            '${directorio.path}${Platform.pathSeparator}protegido.txt',
          );

          protegido!.writeAsStringSync('Conservar');
        },
      ),
      throwsA(
        isA<DescargaApkException>()
            .having((e) => e.tipo, 'tipo', TipoErrorDescargaApk.limpieza)
            .having(
              (e) => e.causaOriginal,
              'causa',
              TipoErrorTransferenciaApk.respuestaHttp,
            ),
      ),
    );

    expect(servicio.activa, isFalse);
    expect(cliente.cierres, 1);
    expect(protegido!.readAsStringSync(), 'Conservar');
  });

  test('Error privado y limpieza fallida no exponen mensaje', () async {
    final servicio = crear();
    File? protegido;

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 4,
        alProgreso: (_) {
          final directorio = raiz.listSync().whereType<Directory>().single;

          protegido = File(
            '${directorio.path}${Platform.pathSeparator}protegido.txt',
          );

          protegido!.writeAsStringSync('Conservar');

          throw StateError('RUTA_INTERNA_PRIVADA');
        },
      ),
      throwsA(
        isA<DescargaApkException>()
            .having((e) => e.tipo, 'tipo', TipoErrorDescargaApk.limpieza)
            .having(
              (e) => e.causaOriginal,
              'causa',
              CausaOriginalApk.inesperada,
            )
            .having(
              (e) => e.toString(),
              'mensaje',
              isNot(contains('RUTA_INTERNA_PRIVADA')),
            ),
      ),
    );

    expect(servicio.activa, isFalse);
    expect(protegido!.readAsStringSync(), 'Conservar');
  });
}
