import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:neuromedex/services/almacenamiento_actualizaciones_service.dart';
import 'package:neuromedex/services/descarga_apk_service.dart';
import 'package:neuromedex/services/descarga_verificada_apk_service.dart';
import 'package:neuromedex/services/limpieza_apk_service.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';

void main() {
  late Directory raiz;
  late int disponibles;

  late AlmacenamientoActualizacionesService almacenamiento;

  const hashAbc =
      'ba7816bf8f01cfea414140de5dae2223'
      'b00361a396177a9cb410ff61f20015ad';

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp('neuromedx_espacio_prueba_');

    disponibles = 1024 * 1024 * 1024;

    almacenamiento = AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async => {
        'directorio': '/cache',
        'bytes_disponibles': disponibles,
      },
    );
  });

  tearDown(() async {
    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  DescargaVerificadaApkService crear() {
    return DescargaVerificadaApkService(
      almacenamiento: almacenamiento,
      resolverDirectorio: (_) => raiz,
      limpieza: LimpiezaApkService(
        ahora: () => DateTime.now().add(const Duration(hours: 48)),
      ),
      descarga: DescargaApkService(
        almacenamiento: almacenamiento,
        resolverDirectorio: (_) => raiz,
        transferencia: TransferenciaApkService(
          crearCliente: () => MockClient(
            (_) async => http.Response.bytes(
              [97, 98, 99],
              200,
              headers: {'content-type': 'application/octet-stream'},
            ),
          ),
        ),
      ),
    );
  }

  test('Consulta almacenamiento con cero bytes libres', () async {
    disponibles = 0;

    final resultado = await almacenamiento.consultarParaLimpieza();

    expect(resultado.bytesDisponibles, 0);
    expect(resultado.directorio, '/cache');
  });

  test('Mantiene reserva obligatoria para descargar', () async {
    disponibles = 0;

    await expectLater(
      almacenamiento.preparar(tamanoBytes: 3),
      throwsA(
        isA<AlmacenamientoActualizacionesException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorAlmacenamiento.espacioInsuficiente,
        ),
      ),
    );
  });

  test('Limpieza conserva validacion de plataforma', () async {
    var llamadas = 0;

    final servicio = AlmacenamientoActualizacionesService(
      esAndroid: () => false,
      consultar: () async {
        llamadas++;
        return null;
      },
    );

    await expectLater(
      servicio.consultarParaLimpieza(),
      throwsA(
        isA<AlmacenamientoActualizacionesException>().having(
          (e) => e.tipo,
          'tipo',
          TipoErrorAlmacenamiento.plataformaNoCompatible,
        ),
      ),
    );

    expect(llamadas, 0);
  });

  test('Recupera huerfanos sin espacio disponible', () async {
    final directorio = await raiz.createTemp(
      DescargaApkService.prefijoTemporal,
    );

    final archivo = File(
      '${directorio.path}${Platform.pathSeparator}'
      '${DescargaApkService.nombreTemporal}',
    );

    await archivo.writeAsBytes([1, 2, 3]);

    disponibles = 0;

    final servicio = crear();

    expect(await servicio.recuperarHuerfanos(), 1);
    expect(await directorio.exists(), isFalse);
    expect(servicio.activa, isFalse);
  });

  test('Descarta archivo pendiente sin espacio libre', () async {
    final servicio = crear();

    final resultado = await servicio.descargar(
      url: Uri.parse('https://descargas.neuromedx.site/android/prueba.apk'),
      tamanoEsperado: 3,
      sha256Esperado: hashAbc,
    );

    expect(await File(resultado.ruta).exists(), isTrue);

    disponibles = 0;

    await servicio.descartarPendiente();

    expect(await File(resultado.ruta).exists(), isFalse);
    expect(servicio.pendiente, isNull);
    expect(servicio.activa, isFalse);
  });
}
