import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:neuromedex/services/almacenamiento_actualizaciones_service.dart';
import 'package:neuromedex/services/descarga_apk_service.dart';
import 'package:neuromedex/services/descarga_verificada_apk_service.dart';
import 'package:neuromedex/services/integridad_apk_service.dart';
import 'package:neuromedex/services/limpieza_apk_service.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';

class ClienteVerificacionPrueba extends http.BaseClient {
  int solicitudes = 0;
  List<int>? datos;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    solicitudes++;

    final contenido = datos;

    if (contenido != null) {
      return http.StreamedResponse(
        Stream<List<int>>.value(contenido),
        200,
        contentLength: contenido.length,
        headers: {'content-type': 'application/octet-stream'},
      );
    }

    return http.StreamedResponse(
      Stream<List<int>>.fromIterable([
        [97],
        [98, 99],
      ]),
      200,
      contentLength: 3,
      headers: {'content-type': 'application/octet-stream'},
    );
  }
}

class IntegridadCancelacionPrueba extends IntegridadApkService {
  void Function()? solicitarCancelacion;

  int comprobaciones = 0;
  bool cancelacionObservada = false;

  @override
  Future<ResultadoIntegridadApk> verificar({
    required String ruta,
    required int tamanoEsperado,
    required String sha256Esperado,
    bool Function()? cancelada,
  }) {
    comprobaciones = 0;
    cancelacionObservada = false;

    return super.verificar(
      ruta: ruta,
      tamanoEsperado: tamanoEsperado,
      sha256Esperado: sha256Esperado,
      cancelada: () {
        comprobaciones++;

        // En la implementacion actual, la quinta comprobacion
        // ocurre despues de entregar el primer bloque al hash.
        if (comprobaciones == 5) {
          solicitarCancelacion?.call();
        }

        final resultado = cancelada?.call() ?? false;

        if (resultado) {
          cancelacionObservada = true;
        }

        return resultado;
      },
    );
  }
}

class LimpiezaBloqueadaPrueba extends LimpiezaApkService {
  final entrada = Completer<void>();
  final permiso = Completer<void>();

  int descartes = 0;
  int recuperaciones = 0;

  Future<void> _esperar() async {
    if (!entrada.isCompleted) {
      entrada.complete();
    }

    await permiso.future;
  }

  void liberar() {
    if (!permiso.isCompleted) {
      permiso.complete();
    }
  }

  @override
  Future<void> eliminarArchivo(
    ArchivoApkTemporal archivo, {
    required Directory raiz,
  }) async {
    descartes++;

    await _esperar();

    await super.eliminarArchivo(archivo, raiz: raiz);
  }

  @override
  Future<int> recuperarHuerfanos({
    required Directory raiz,
    Set<String> directoriosProtegidos = const {},
  }) async {
    recuperaciones++;

    await _esperar();

    return super.recuperarHuerfanos(
      raiz: raiz,
      directoriosProtegidos: directoriosProtegidos,
    );
  }
}

class IntegridadBloqueadaPrueba extends IntegridadApkService {
  final entrada = Completer<void>();
  final permiso = Completer<void>();

  void liberar() {
    if (!permiso.isCompleted) {
      permiso.complete();
    }
  }

  @override
  Future<ResultadoIntegridadApk> verificar({
    required String ruta,
    required int tamanoEsperado,
    required String sha256Esperado,
    bool Function()? cancelada,
  }) async {
    if (!entrada.isCompleted) {
      entrada.complete();
    }

    await permiso.future;

    return super.verificar(
      ruta: ruta,
      tamanoEsperado: tamanoEsperado,
      sha256Esperado: sha256Esperado,
      cancelada: cancelada,
    );
  }
}

void main() {
  late Directory raiz;
  late ClienteVerificacionPrueba cliente;

  const hashAbc =
      'ba7816bf8f01cfea414140de5dae2223'
      'b00361a396177a9cb410ff61f20015ad';

  final url = Uri.parse('https://descargas.neuromedx.site/android/prueba.apk');

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp(
      'neuromedx_verificacion_prueba_',
    );

    cliente = ClienteVerificacionPrueba();
  });

  tearDown(() async {
    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  DescargaVerificadaApkService crear({
    LimpiezaApkService? limpieza,
    IntegridadApkService? integridad,
    Directory? directorioRaiz,
  }) {
    final destino = directorioRaiz ?? raiz;
    final almacenamiento = AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async => {
        'directorio': '/cache',
        'bytes_disponibles': 1024 * 1024 * 1024,
      },
    );

    return DescargaVerificadaApkService(
      almacenamiento: almacenamiento,
      resolverDirectorio: (_) => destino,
      limpieza: limpieza,
      integridad: integridad,
      descarga: DescargaApkService(
        almacenamiento: almacenamiento,
        resolverDirectorio: (_) => destino,
        transferencia: TransferenciaApkService(crearCliente: () => cliente),
      ),
    );
  }

  Future<ArchivoApkConIntegridad> descargar(
    DescargaVerificadaApkService servicio, {
    String hash = hashAbc,
    void Function()? alVerificar,
  }) {
    return servicio.descargar(
      url: url,
      tamanoEsperado: 3,
      sha256Esperado: hash,
      alVerificar: alVerificar,
    );
  }

  LimpiezaApkService relojFuturo() {
    return LimpiezaApkService(
      ahora: () => DateTime.now().add(const Duration(hours: 48)),
    );
  }

  Future<Directory> temporal() {
    return raiz.createTemp(DescargaApkService.prefijoTemporal);
  }

  File archivoDe(Directory directorio) {
    return File(
      '${directorio.path}${Platform.pathSeparator}'
      '${DescargaApkService.nombreTemporal}',
    );
  }

  Matcher errorCancelacion() {
    return isA<DescargaApkException>().having(
      (e) => e.tipo,
      'tipo',
      TipoErrorDescargaApk.cancelada,
    );
  }

  test('Propaga cancelacion durante calculo SHA256 real', () async {
    final datos = List<int>.generate(2 * 1024 * 1024, (i) => i % 256);

    cliente.datos = datos;

    final integridad = IntegridadCancelacionPrueba();
    final servicio = crear(integridad: integridad);

    integridad.solicitarCancelacion = () {
      expect(servicio.estado, EstadoDescargaVerificada.verificando);
      expect(servicio.pendiente, isNull);
      expect(servicio.cancelar(), isTrue);
    };

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: datos.length,
        sha256Esperado: sha256.convert(datos).toString(),
      ),
      throwsA(errorCancelacion()),
    );

    expect(integridad.cancelacionObservada, isTrue);
    expect(integridad.comprobaciones, 5);
    expect(servicio.pendiente, isNull);
    expect(servicio.estado, EstadoDescargaVerificada.inactiva);
    expect(cliente.solicitudes, 1);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Cancelacion durante SHA256 elimina archivo y directorio', () async {
    final integridad = IntegridadCancelacionPrueba();
    final servicio = crear(integridad: integridad);

    late String rutaDirectorio;
    late String rutaArchivo;

    integridad.solicitarCancelacion = () {
      final directorios = raiz.listSync().whereType<Directory>().toList();

      expect(directorios, hasLength(1));

      rutaDirectorio = directorios.single.path;
      rutaArchivo = archivoDe(directorios.single).path;

      expect(File(rutaArchivo).existsSync(), isTrue);
      expect(servicio.cancelar(), isTrue);
    };

    await expectLater(descargar(servicio), throwsA(errorCancelacion()));

    expect(integridad.cancelacionObservada, isTrue);
    expect(await File(rutaArchivo).exists(), isFalse);
    expect(await Directory(rutaDirectorio).exists(), isFalse);
    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
  });

  test('Permite nueva descarga tras cancelar durante SHA256', () async {
    final integridad = IntegridadCancelacionPrueba();
    final servicio = crear(integridad: integridad);

    integridad.solicitarCancelacion = () {
      expect(servicio.cancelar(), isTrue);
    };

    await expectLater(descargar(servicio), throwsA(errorCancelacion()));

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);

    integridad.solicitarCancelacion = null;

    final resultado = await descargar(servicio);

    expect(resultado.sha256, hashAbc);
    expect(integridad.cancelacionObservada, isFalse);
    expect(servicio.pendiente, same(resultado));
    expect(cliente.solicitudes, 2);

    await servicio.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Cancelacion SHA256 conserva archivos ajenos', () async {
    final ajeno = await raiz.createTemp('documentos_');
    final documento = File(
      '${ajeno.path}${Platform.pathSeparator}documento.txt',
    );

    await documento.writeAsString('Contenido protegido');

    final integridad = IntegridadCancelacionPrueba();
    final servicio = crear(integridad: integridad);

    integridad.solicitarCancelacion = () {
      expect(servicio.cancelar(), isTrue);
    };

    await expectLater(descargar(servicio), throwsA(errorCancelacion()));

    expect(integridad.cancelacionObservada, isTrue);
    expect(await documento.readAsString(), 'Contenido protegido');
    expect(await ajeno.exists(), isTrue);
    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);

    final restantes = await raiz.list().toList();

    expect(restantes, hasLength(1));
    expect(restantes.single.path, ajeno.path);
  });

  test('Descarga y verifica SHA256 antes de entregar', () async {
    final servicio = crear();

    final resultado = await descargar(servicio);

    expect(resultado.sha256, hashAbc);
    expect(resultado.tamanoBytes, 3);
    expect(await File(resultado.ruta).readAsBytes(), [97, 98, 99]);
    expect(servicio.pendiente, same(resultado));
    expect(servicio.activa, isFalse);
    expect(cliente.solicitudes, 1);
  });

  test('Conserva extension temporal despues de verificar', () async {
    final resultado = await descargar(crear());

    expect(resultado.ruta.endsWith('.part'), isTrue);
  });

  test('Elimina descarga con SHA256 incorrecto', () async {
    final servicio = crear();

    await expectLater(
      descargar(servicio, hash: '0' * 64),
      throwsA(
        isA<IntegridadApkException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorIntegridadApk.huellaIncorrecta,
        ),
      ),
    );

    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
  });

  test('Rechaza SHA256 invalido antes de iniciar HTTPS', () async {
    final servicio = crear();

    await expectLater(
      descargar(servicio, hash: 'invalido'),
      throwsA(isA<IntegridadApkException>()),
    );

    expect(cliente.solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Notifica estado de verificacion', () async {
    final servicio = crear();

    var notificado = false;

    await descargar(
      servicio,
      alVerificar: () {
        notificado = true;

        expect(servicio.estado, EstadoDescargaVerificada.verificando);

        expect(servicio.pendiente, isNull);
      },
    );

    expect(notificado, isTrue);
  });

  test('Cancela antes de verificar y elimina temporal', () async {
    final servicio = crear();

    await expectLater(
      descargar(
        servicio,
        alVerificar: () {
          expect(servicio.cancelar(), isTrue);
        },
      ),
      throwsA(
        isA<DescargaApkException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorDescargaApk.cancelada,
        ),
      ),
    );

    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.pendiente, isNull);
  });

  test('Cancela durante preparacion', () async {
    final servicio = crear();

    final futuro = descargar(servicio);

    final comprobacion = expectLater(
      futuro,
      throwsA(
        isA<DescargaApkException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorDescargaApk.cancelada,
        ),
      ),
    );

    expect(servicio.cancelar(), isTrue);
    expect(servicio.cancelar(), isFalse);

    await comprobacion;

    expect(cliente.solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
  });

  Matcher errorOperacionActiva() {
    return isA<DescargaApkException>().having(
      (e) => e.tipo,
      'tipo',
      TipoErrorDescargaApk.descargaActiva,
    );
  }

  test('Descarte activo excluye todas las operaciones incompatibles', () async {
    final limpieza = LimpiezaBloqueadaPrueba();
    final servicio = crear(limpieza: limpieza);

    final resultado = await descargar(servicio);

    final operacion = servicio.descartarPendiente();

    try {
      await limpieza.entrada.future.timeout(const Duration(seconds: 5));

      expect(servicio.estado, EstadoDescargaVerificada.limpiando);
      expect(servicio.activa, isTrue);
      expect(servicio.pendiente, same(resultado));
      expect(await File(resultado.ruta).exists(), isTrue);

      await expectLater(descargar(servicio), throwsA(errorOperacionActiva()));

      await expectLater(
        servicio.descartarPendiente(),
        throwsA(errorOperacionActiva()),
      );

      await expectLater(
        servicio.recuperarHuerfanos(),
        throwsA(errorOperacionActiva()),
      );

      expect(servicio.cancelar(), isFalse);
      expect(limpieza.descartes, 1);
      expect(limpieza.recuperaciones, 0);
      expect(cliente.solicitudes, 1);

      expect(await File(resultado.ruta).exists(), isTrue);
    } finally {
      limpieza.liberar();
      await operacion;
    }

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);

    final nueva = await descargar(servicio);

    expect(nueva.sha256, hashAbc);
    expect(cliente.solicitudes, 2);

    await servicio.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Recuperacion activa excluye operaciones incompatibles', () async {
    final limpieza = LimpiezaBloqueadaPrueba();
    final servicio = crear(limpieza: limpieza);

    final resultado = await descargar(servicio);

    final operacion = servicio.recuperarHuerfanos();

    try {
      await limpieza.entrada.future.timeout(const Duration(seconds: 5));

      expect(servicio.estado, EstadoDescargaVerificada.limpiando);
      expect(servicio.pendiente, same(resultado));

      await expectLater(descargar(servicio), throwsA(errorOperacionActiva()));

      await expectLater(
        servicio.descartarPendiente(),
        throwsA(errorOperacionActiva()),
      );

      await expectLater(
        servicio.recuperarHuerfanos(),
        throwsA(errorOperacionActiva()),
      );

      expect(servicio.cancelar(), isFalse);
      expect(limpieza.recuperaciones, 1);
      expect(limpieza.descartes, 0);
      expect(cliente.solicitudes, 1);
      expect(await File(resultado.ruta).exists(), isTrue);
    } finally {
      limpieza.liberar();
      await operacion;
    }

    expect(await operacion, 0);
    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, same(resultado));

    expect(await File(resultado.ruta).readAsBytes(), [97, 98, 99]);

    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Verificacion excluye operaciones incompatibles', () async {
    final servicio = crear();

    final comprobaciones = <Future<void>>[];

    final resultado = await descargar(
      servicio,
      alVerificar: () {
        expect(servicio.estado, EstadoDescargaVerificada.verificando);

        expect(servicio.pendiente, isNull);

        comprobaciones.add(
          expectLater(descargar(servicio), throwsA(errorOperacionActiva())),
        );

        comprobaciones.add(
          expectLater(
            servicio.descartarPendiente(),
            throwsA(errorOperacionActiva()),
          ),
        );

        comprobaciones.add(
          expectLater(
            servicio.recuperarHuerfanos(),
            throwsA(errorOperacionActiva()),
          ),
        );
      },
    );

    expect(comprobaciones, hasLength(3));

    await Future.wait(comprobaciones);

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, same(resultado));
    expect(resultado.sha256, hashAbc);
    expect(cliente.solicitudes, 1);

    expect(await File(resultado.ruta).readAsBytes(), [97, 98, 99]);

    await servicio.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Instancias excluyen descargas durante verificacion', () async {
    final integridad = IntegridadBloqueadaPrueba();
    final primera = crear(integridad: integridad);
    final segunda = crear();

    final operacion = descargar(primera);

    try {
      await integridad.entrada.future.timeout(const Duration(seconds: 5));

      await expectLater(descargar(segunda), throwsA(errorOperacionActiva()));

      expect(segunda.activa, isFalse);
      expect(segunda.pendiente, isNull);
      expect(cliente.solicitudes, 1);

      await expectLater(
        segunda.recuperarHuerfanos(),
        throwsA(errorOperacionActiva()),
      );
    } finally {
      integridad.liberar();
      await operacion;
    }

    expect(primera.pendiente, isNotNull);

    await primera.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Pendiente conserva reserva frente a otra instancia', () async {
    final primera = crear();
    final segunda = crear(limpieza: relojFuturo());

    final resultado = await descargar(primera);

    await expectLater(
      segunda.recuperarHuerfanos(),
      throwsA(errorOperacionActiva()),
    );

    await expectLater(descargar(segunda), throwsA(errorOperacionActiva()));

    expect(await File(resultado.ruta).readAsBytes(), [97, 98, 99]);

    expect(primera.pendiente, same(resultado));
    expect(cliente.solicitudes, 1);

    await primera.descartarPendiente();

    final nueva = await descargar(segunda);

    expect(nueva.sha256, hashAbc);
    expect(cliente.solicitudes, 2);

    await segunda.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Cancelacion libera reserva para otra instancia', () async {
    final integridad = IntegridadBloqueadaPrueba();
    final primera = crear(integridad: integridad);
    final segunda = crear();

    final operacion = descargar(primera);

    final comprobacion = expectLater(operacion, throwsA(errorCancelacion()));

    try {
      await integridad.entrada.future.timeout(const Duration(seconds: 5));

      expect(primera.cancelar(), isTrue);

      await expectLater(descargar(segunda), throwsA(errorOperacionActiva()));
    } finally {
      integridad.liberar();
      await comprobacion;
    }

    expect(primera.pendiente, isNull);
    expect(primera.activa, isFalse);
    expect(await raiz.list().isEmpty, isTrue);

    final nueva = await descargar(segunda);

    expect(nueva.sha256, hashAbc);

    await segunda.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Error de integridad libera reserva compartida', () async {
    final primera = crear();
    final segunda = crear();

    await expectLater(
      descargar(primera, hash: '0' * 64),
      throwsA(isA<IntegridadApkException>()),
    );

    expect(primera.activa, isFalse);
    expect(primera.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);

    final nueva = await descargar(segunda);

    expect(nueva.sha256, hashAbc);

    await segunda.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Raices diferentes mantienen reservas independientes', () async {
    final externa = await Directory.systemTemp.createTemp(
      'neuromedx_raiz_independiente_',
    );

    final primera = crear();
    final segunda = crear(directorioRaiz: externa);

    try {
      final resultado1 = await descargar(primera);
      final resultado2 = await descargar(segunda);

      expect(resultado1.ruta, isNot(resultado2.ruta));
      expect(primera.pendiente, same(resultado1));
      expect(segunda.pendiente, same(resultado2));

      expect(await File(resultado1.ruta).exists(), isTrue);
      expect(await File(resultado2.ruta).exists(), isTrue);

      await primera.descartarPendiente();

      expect(await File(resultado2.ruta).exists(), isTrue);

      await segunda.descartarPendiente();

      expect(await raiz.list().isEmpty, isTrue);
      expect(await externa.list().isEmpty, isTrue);
    } finally {
      await primera.descartarPendiente();
      await segunda.descartarPendiente();

      if (await externa.exists()) {
        await externa.delete(recursive: true);
      }
    }
  });

  test('Recuperacion activa bloquea otra instancia', () async {
    final limpieza = LimpiezaBloqueadaPrueba();
    final primera = crear(limpieza: limpieza);
    final segunda = crear();

    final operacion = primera.recuperarHuerfanos();

    try {
      await limpieza.entrada.future.timeout(const Duration(seconds: 5));

      await expectLater(descargar(segunda), throwsA(errorOperacionActiva()));

      await expectLater(
        segunda.recuperarHuerfanos(),
        throwsA(errorOperacionActiva()),
      );

      expect(cliente.solicitudes, 0);
    } finally {
      limpieza.liberar();
      await operacion;
    }

    expect(await operacion, 0);

    final nueva = await descargar(segunda);

    expect(nueva.sha256, hashAbc);

    await segunda.descartarPendiente();
  });

  test('Bloquea operaciones simultaneas', () async {
    final servicio = crear();

    final futuro = descargar(servicio);

    await expectLater(
      descargar(servicio),
      throwsA(isA<DescargaApkException>()),
    );

    await expectLater(
      servicio.recuperarHuerfanos(),
      throwsA(isA<DescargaApkException>()),
    );

    await futuro;
  });

  test('Impide nueva descarga con archivo pendiente', () async {
    final servicio = crear();

    await descargar(servicio);

    await expectLater(descargar(servicio), throwsStateError);

    expect(cliente.solicitudes, 1);
  });

  test('Descarta pendiente cuando Android elimina el APK', () async {
    final servicio = crear();
    final resultado = await descargar(servicio);

    await File(resultado.ruta).delete();

    expect(servicio.pendiente, isNotNull);

    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Descarta pendiente cuando Android elimina directorio', () async {
    final servicio = crear();
    final resultado = await descargar(servicio);

    final directorio = File(resultado.ruta).parent;

    await directorio.delete(recursive: true);

    expect(await directorio.exists(), isFalse);
    expect(servicio.pendiente, isNotNull);

    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(servicio.estado, EstadoDescargaVerificada.inactiva);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Permite descargar nuevamente tras perdida de cache', () async {
    final servicio = crear();
    final anterior = await descargar(servicio);

    await File(anterior.ruta).parent.delete(recursive: true);

    await servicio.descartarPendiente();

    final resultado = await descargar(servicio);

    expect(resultado.sha256, hashAbc);
    expect(await File(resultado.ruta).exists(), isTrue);
    expect(servicio.pendiente, same(resultado));
    expect(cliente.solicitudes, 2);

    await servicio.descartarPendiente();

    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Recupera huerfanos aunque falte directorio protegido', () async {
    final ausente = await temporal();

    await ausente.delete();

    final huerfano = await temporal();

    await archivoDe(huerfano).writeAsBytes([1]);

    final eliminados = await relojFuturo().recuperarHuerfanos(
      raiz: raiz,
      directoriosProtegidos: {ausente.path},
    );

    expect(eliminados, 1);
    expect(await huerfano.exists(), isFalse);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Recuperacion funciona con pendiente eliminado de cache', () async {
    final servicio = crear(limpieza: relojFuturo());
    final resultado = await descargar(servicio);

    await File(resultado.ruta).parent.delete(recursive: true);

    final huerfano = await temporal();

    await archivoDe(huerfano).writeAsBytes([1]);

    expect(await servicio.recuperarHuerfanos(), 1);
    expect(await huerfano.exists(), isFalse);

    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Descarte repetido tras perdida de cache es seguro', () async {
    final servicio = crear();
    final resultado = await descargar(servicio);

    await File(resultado.ruta).parent.delete(recursive: true);

    await servicio.descartarPendiente();
    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('No elimina archivo que reemplaza directorio temporal', () async {
    final servicio = crear();
    final resultado = await descargar(servicio);

    final directorio = File(resultado.ruta).parent;
    final ruta = directorio.path;

    await directorio.delete(recursive: true);

    final ajeno = File(ruta);

    await ajeno.writeAsString('Contenido protegido');

    await expectLater(
      servicio.descartarPendiente(),
      throwsA(isA<LimpiezaApkException>()),
    );

    expect(await ajeno.readAsString(), 'Contenido protegido');
    expect(servicio.pendiente, isNotNull);
    expect(servicio.activa, isFalse);

    await ajeno.delete();

    await servicio.descartarPendiente();

    expect(servicio.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Descarta archivo verificado de forma controlada', () async {
    final servicio = crear();

    final resultado = await descargar(servicio);

    await servicio.descartarPendiente();

    expect(await File(resultado.ruta).exists(), isFalse);
    expect(await raiz.list().isEmpty, isTrue);
    expect(servicio.pendiente, isNull);
  });

  test('Permite descargar despues de descartar', () async {
    final servicio = crear();

    await descargar(servicio);
    await servicio.descartarPendiente();

    final resultado = await descargar(servicio);

    expect(resultado.sha256, hashAbc);
    expect(cliente.solicitudes, 2);
  });

  test('Descartar sin archivo pendiente es seguro', () async {
    final servicio = crear();

    await servicio.descartarPendiente();

    expect(servicio.activa, isFalse);
  });

  test('Limpieza directa rechaza directorio fuera de raiz', () async {
    final externa = await Directory.systemTemp.createTemp(
      'neuromedx_externa_prueba_',
    );

    try {
      final directorio = await externa.createTemp(
        DescargaApkService.prefijoTemporal,
      );

      final archivo = archivoDe(directorio);

      await archivo.writeAsString('Contenido protegido');

      await expectLater(
        LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await archivo.readAsString(), 'Contenido protegido');
      expect(await directorio.exists(), isTrue);
    } finally {
      await externa.delete(recursive: true);
    }
  });

  test('Limpieza rechaza directorio ausente fuera de raiz', () async {
    final externa = await Directory.systemTemp.createTemp(
      'neuromedx_externa_prueba_',
    );

    try {
      final directorio = Directory(
        '${externa.path}${Platform.pathSeparator}'
        'neuromedx_apk_ausente',
      );

      expect(await directorio.exists(), isFalse);

      await expectLater(
        LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await externa.exists(), isTrue);
    } finally {
      await externa.delete(recursive: true);
    }
  });

  test('Limpieza directa rechaza nombre no autorizado', () async {
    final directorio = await raiz.createTemp('documentos_');
    final archivo = archivoDe(directorio);

    await archivo.writeAsString('Conservar');

    await expectLater(
      LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz),
      throwsA(isA<LimpiezaApkException>()),
    );

    expect(await archivo.readAsString(), 'Conservar');
    expect(await directorio.exists(), isTrue);
  });

  test('Limpieza directa rechaza directorio anidado', () async {
    final padre = await raiz.createTemp('documentos_');

    final directorio = await padre.createTemp(
      DescargaApkService.prefijoTemporal,
    );

    final archivo = archivoDe(directorio);

    await archivo.writeAsString('Contenido protegido');

    await expectLater(
      LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz),
      throwsA(isA<LimpiezaApkException>()),
    );

    expect(await archivo.readAsString(), 'Contenido protegido');
    expect(await padre.exists(), isTrue);
    expect(await directorio.exists(), isTrue);
  });

  test('Limpieza rechaza subdirectorio que suplanta APK', () async {
    final directorio = await temporal();

    final sustituto = Directory(archivoDe(directorio).path);

    await sustituto.create();

    final protegido = File(
      '${sustituto.path}${Platform.pathSeparator}documento.txt',
    );

    await protegido.writeAsString('No eliminar');

    await expectLater(
      LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz),
      throwsA(isA<LimpiezaApkException>()),
    );

    expect(await protegido.readAsString(), 'No eliminar');
    expect(await sustituto.exists(), isTrue);
  });

  test('Limpieza directa repetida es idempotente', () async {
    final directorio = await temporal();

    await archivoDe(directorio).writeAsBytes([1, 2, 3]);

    final limpieza = LimpiezaApkService();

    await limpieza.eliminarTemporal(directorio, raiz: raiz);

    expect(await directorio.exists(), isFalse);

    await limpieza.eliminarTemporal(directorio, raiz: raiz);
    await limpieza.eliminarTemporal(directorio, raiz: raiz);

    expect(await raiz.exists(), isTrue);
    expect(await raiz.list().isEmpty, isTrue);
  });

  test('Limpieza directa elimina exclusivamente temporal autorizado', () async {
    final directorio = await temporal();
    final archivo = archivoDe(directorio);

    await archivo.writeAsBytes([1, 2, 3]);

    final protegido = File(
      '${raiz.path}${Platform.pathSeparator}documento.txt',
    );

    await protegido.writeAsString('Conservar');

    final otroTemporal = await temporal();

    await archivoDe(otroTemporal).writeAsBytes([4, 5, 6]);

    await LimpiezaApkService().eliminarTemporal(directorio, raiz: raiz);

    expect(await archivo.exists(), isFalse);
    expect(await directorio.exists(), isFalse);
    expect(await protegido.readAsString(), 'Conservar');
    expect(await archivoDe(otroTemporal).readAsBytes(), [4, 5, 6]);
    expect(await raiz.exists(), isTrue);
  });

  test('Conserva temporales recientes', () async {
    final directorio = await temporal();

    await archivoDe(directorio).writeAsBytes([1]);

    final eliminados = await LimpiezaApkService().recuperarHuerfanos(
      raiz: raiz,
    );

    expect(eliminados, 0);
    expect(await directorio.exists(), isTrue);
  });

  test('Recupera temporal antiguo', () async {
    final directorio = await temporal();

    await archivoDe(directorio).writeAsBytes([1]);

    final eliminados = await relojFuturo().recuperarHuerfanos(raiz: raiz);

    expect(eliminados, 1);
    expect(await directorio.exists(), isFalse);
  });

  test('Recupera directorio temporal vacio antiguo', () async {
    final directorio = await temporal();

    expect(await relojFuturo().recuperarHuerfanos(raiz: raiz), 1);

    expect(await directorio.exists(), isFalse);
  });

  test('No elimina directorios ajenos', () async {
    final ajeno = await raiz.createTemp('documentos_');

    await archivoDe(ajeno).writeAsBytes([1]);

    expect(await relojFuturo().recuperarHuerfanos(raiz: raiz), 0);

    expect(await ajeno.exists(), isTrue);
  });

  test('No elimina temporales con archivos inesperados', () async {
    final directorio = await temporal();

    final ajeno = File('${directorio.path}${Platform.pathSeparator}ajeno.txt');

    await ajeno.writeAsString('Conservar');
    await archivoDe(directorio).writeAsBytes([1]);

    expect(await relojFuturo().recuperarHuerfanos(raiz: raiz), 0);

    expect(await ajeno.readAsString(), 'Conservar');
    expect(await archivoDe(directorio).exists(), isTrue);
  });

  test('No elimina subdirectorios inesperados', () async {
    final directorio = await temporal();

    final subdirectorio = await directorio.createTemp('contenido_');

    expect(await relojFuturo().recuperarHuerfanos(raiz: raiz), 0);

    expect(await subdirectorio.exists(), isTrue);
  });

  group('Proteccion adversarial final', () {
    test('Rechaza ruta protegida ausente fuera de raiz', () async {
      final externa = await Directory.systemTemp.createTemp(
        'neuromedx_externa_',
      );

      addTearDown(() async {
        if (await externa.exists()) {
          await externa.delete(recursive: true);
        }
      });

      final ausente = Directory(
        '${externa.path}${Platform.pathSeparator}'
        'neuromedx_apk_ausente',
      );

      final huerfano = await temporal();
      await archivoDe(huerfano).writeAsBytes([1]);

      await expectLater(
        relojFuturo().recuperarHuerfanos(
          raiz: raiz,
          directoriosProtegidos: {ausente.path},
        ),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await huerfano.exists(), isTrue);
      expect(await archivoDe(huerfano).readAsBytes(), [1]);
    });

    test('Rechaza ruta protegida existente fuera de raiz', () async {
      final externa = await Directory.systemTemp.createTemp(
        'neuromedx_externa_',
      );

      addTearDown(() async {
        if (await externa.exists()) {
          await externa.delete(recursive: true);
        }
      });

      final protegido = await externa.createTemp(
        DescargaApkService.prefijoTemporal,
      );

      await archivoDe(protegido).writeAsBytes([7, 8, 9]);

      final huerfano = await temporal();
      await archivoDe(huerfano).writeAsBytes([1]);

      await expectLater(
        relojFuturo().recuperarHuerfanos(
          raiz: raiz,
          directoriosProtegidos: {protegido.path},
        ),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await archivoDe(protegido).readAsBytes(), [7, 8, 9]);
      expect(await archivoDe(huerfano).readAsBytes(), [1]);
    });

    test('Rechaza nombre protegido no autorizado', () async {
      final invalido = await raiz.createTemp('documentos_');
      await archivoDe(invalido).writeAsBytes([5]);

      final huerfano = await temporal();
      await archivoDe(huerfano).writeAsBytes([1]);

      await expectLater(
        relojFuturo().recuperarHuerfanos(
          raiz: raiz,
          directoriosProtegidos: {invalido.path},
        ),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await archivoDe(invalido).readAsBytes(), [5]);
      expect(await archivoDe(huerfano).readAsBytes(), [1]);
    });

    test('Rechaza ruta protegida anidada aunque no exista', () async {
      final padre = await raiz.createTemp('ajeno_');

      final ausente = Directory(
        '${padre.path}${Platform.pathSeparator}'
        'neuromedx_apk_ausente',
      );

      final huerfano = await temporal();
      await archivoDe(huerfano).writeAsBytes([1]);

      await expectLater(
        relojFuturo().recuperarHuerfanos(
          raiz: raiz,
          directoriosProtegidos: {ausente.path},
        ),
        throwsA(isA<LimpiezaApkException>()),
      );

      expect(await padre.exists(), isTrue);
      expect(await archivoDe(huerfano).readAsBytes(), [1]);
    });

    test('Rechaza descarga fuera de la raiz reservada', () async {
      final distinta = await raiz.createTemp('otra_raiz_');

      final ajeno = File(
        '${distinta.path}${Platform.pathSeparator}documento.txt',
      );

      await ajeno.writeAsString('contenido protegido');

      final almacenamiento = AlmacenamientoActualizacionesService(
        esAndroid: () => true,
        consultar: () async => {
          'directorio': '/cache',
          'bytes_disponibles': 1024 * 1024 * 1024,
        },
      );

      final servicio = DescargaVerificadaApkService(
        almacenamiento: almacenamiento,
        resolverDirectorio: (_) => raiz,
        descarga: DescargaApkService(
          almacenamiento: almacenamiento,
          resolverDirectorio: (_) => distinta,
          transferencia: TransferenciaApkService(crearCliente: () => cliente),
        ),
      );

      var verificaciones = 0;

      await expectLater(
        descargar(servicio, alVerificar: () => verificaciones++),
        throwsA(
          isA<DescargaApkException>().having(
            (e) => e.tipo,
            'tipo',
            TipoErrorDescargaApk.limpieza,
          ),
        ),
      );

      expect(verificaciones, 0);
      expect(servicio.pendiente, isNull);
      expect(servicio.activa, isFalse);
      expect(await ajeno.readAsString(), 'contenido protegido');

      // No eliminar archivos de una raiz que no fue reservada.
      final temporales = await distinta
          .list()
          .where((e) => e is Directory)
          .toList();

      expect(temporales, hasLength(1));

      final otro = crear();
      await descargar(otro);
      await otro.descartarPendiente();

      expect(otro.pendiente, isNull);
    });
  });

  test('Respeta directorios protegidos', () async {
    final directorio = await temporal();

    await archivoDe(directorio).writeAsBytes([1]);

    expect(
      await relojFuturo().recuperarHuerfanos(
        raiz: raiz,
        directoriosProtegidos: {directorio.path},
      ),
      0,
    );

    expect(await directorio.exists(), isTrue);
  });

  test('Protege archivo verificado durante recuperacion', () async {
    final servicio = crear(limpieza: relojFuturo());

    final resultado = await descargar(servicio);

    final huerfano = await temporal();

    await archivoDe(huerfano).writeAsBytes([1]);

    expect(await servicio.recuperarHuerfanos(), 1);

    expect(await File(resultado.ruta).exists(), isTrue);
    expect(await huerfano.exists(), isFalse);
  });

  test('Limpieza repetida no elimina otros archivos', () async {
    final directorio = await temporal();

    await archivoDe(directorio).writeAsBytes([1]);

    final limpieza = relojFuturo();

    expect(await limpieza.recuperarHuerfanos(raiz: raiz), 1);

    expect(await limpieza.recuperarHuerfanos(raiz: raiz), 0);
  });

  test(
    'No sigue enlaces simbolicos durante limpieza',
    () async {
      final ajeno = await raiz.createTemp('ajeno_');

      final archivo = archivoDe(ajeno);

      await archivo.writeAsBytes([1]);

      final directorio = await temporal();

      await Link(archivoDe(directorio).path).create(archivo.path);

      expect(await relojFuturo().recuperarHuerfanos(raiz: raiz), 0);

      expect(await archivo.exists(), isTrue);
    },
    skip:
        Platform.isWindows &&
            Platform.environment['NEUROMEDX_PRUEBAS_ENLACES_SIMBOLICOS'] != '1'
        ? 'Habilitar pruebas tras comprobar enlaces simbolicos.'
        : false,
  );

  test('SHA incorrecto y limpieza fallida conservan causa original', () async {
    final servicio = crear();
    File? protegido;

    await expectLater(
      descargar(
        servicio,
        hash: List.filled(64, '0').join(),
        alVerificar: () {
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
              TipoErrorIntegridadApk.huellaIncorrecta,
            ),
      ),
    );

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, isNull);
    expect(protegido!.readAsStringSync(), 'Conservar');
  });

  test('Cancelacion durante verificacion no oculta limpieza fallida', () async {
    final servicio = crear();
    File? protegido;

    await expectLater(
      descargar(
        servicio,
        alVerificar: () {
          final directorio = raiz.listSync().whereType<Directory>().single;

          protegido = File(
            '${directorio.path}${Platform.pathSeparator}protegido.txt',
          );

          protegido!.writeAsStringSync('Conservar');

          expect(servicio.cancelar(), isTrue);
        },
      ),
      throwsA(
        isA<DescargaApkException>()
            .having((e) => e.tipo, 'tipo', TipoErrorDescargaApk.limpieza)
            .having(
              (e) => e.causaOriginal,
              'causa',
              TipoErrorDescargaApk.cancelada,
            ),
      ),
    );

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, isNull);
    expect(protegido!.readAsStringSync(), 'Conservar');
  });

  test('Cancelacion durante descarga conserva fallo de limpieza', () async {
    final servicio = crear();
    File? protegido;

    await expectLater(
      servicio.descargar(
        url: url,
        tamanoEsperado: 3,
        sha256Esperado: hashAbc,
        alProgreso: (_) {
          final directorio = raiz.listSync().whereType<Directory>().single;

          protegido = File(
            '${directorio.path}${Platform.pathSeparator}protegido.txt',
          );

          protegido!.writeAsStringSync('Conservar');

          expect(servicio.cancelar(), isTrue);
        },
      ),
      throwsA(
        isA<DescargaApkException>()
            .having((e) => e.tipo, 'tipo', TipoErrorDescargaApk.limpieza)
            .having(
              (e) => e.causaOriginal,
              'causa',
              TipoErrorDescargaApk.cancelada,
            ),
      ),
    );

    expect(servicio.activa, isFalse);
    expect(servicio.pendiente, isNull);
    expect(protegido!.readAsStringSync(), 'Conservar');
  });
}
