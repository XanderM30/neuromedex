import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/integridad_apk_service.dart';

void main() {
  late Directory raiz;
  late File archivo;

  const hashAbc =
      'ba7816bf8f01cfea414140de5dae2223'
      'b00361a396177a9cb410ff61f20015ad';

  final servicio = IntegridadApkService();

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp(
      'neuromedx_integridad_prueba_',
    );

    archivo = File('${raiz.path}${Platform.pathSeparator}descarga.part');

    await archivo.writeAsBytes([97, 98, 99]);
  });

  tearDown(() async {
    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  Matcher error(TipoErrorIntegridadApk tipo) {
    return isA<IntegridadApkException>().having((e) => e.tipo, 'tipo', tipo);
  }

  Future<ResultadoIntegridadApk> verificar({
    String? ruta,
    int tamano = 3,
    String hash = hashAbc,
  }) {
    return servicio.verificar(
      ruta: ruta ?? archivo.path,
      tamanoEsperado: tamano,
      sha256Esperado: hash,
    );
  }

  test('Cancela antes de acceder al archivo', () async {
    await archivo.delete();

    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: 3,
        sha256Esperado: hashAbc,
        cancelada: () => true,
      ),
      throwsA(error(TipoErrorIntegridadApk.cancelada)),
    );
  });

  test('Cancela durante lectura de multiples bloques', () async {
    final datos = List<int>.generate(2 * 1024 * 1024, (i) => i % 256);

    await archivo.writeAsBytes(datos);

    var comprobaciones = 0;

    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: datos.length,
        sha256Esperado: sha256.convert(datos).toString(),
        cancelada: () => ++comprobaciones >= 5,
      ),
      throwsA(error(TipoErrorIntegridadApk.cancelada)),
    );

    expect(comprobaciones, 5);
    expect(await archivo.exists(), isTrue);
    expect(await archivo.length(), datos.length);
  });

  test('Cancelacion tardia impide entregar resultado verificado', () async {
    var comprobaciones = 0;

    await servicio.verificar(
      ruta: archivo.path,
      tamanoEsperado: 3,
      sha256Esperado: hashAbc,
      cancelada: () {
        comprobaciones++;
        return false;
      },
    );

    final limite = comprobaciones;
    var actual = 0;

    expect(limite, greaterThan(5));

    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: 3,
        sha256Esperado: hashAbc,
        cancelada: () => ++actual >= limite,
      ),
      throwsA(error(TipoErrorIntegridadApk.cancelada)),
    );

    expect(actual, limite);
  });

  test('Verifica normalmente con cancelacion desactivada', () async {
    final resultado = await servicio.verificar(
      ruta: archivo.path,
      tamanoEsperado: 3,
      sha256Esperado: hashAbc,
      cancelada: () => false,
    );

    expect(resultado.sha256Calculado, hashAbc);
    expect(resultado.tamanoBytes, 3);
  });

  test('Permite verificar nuevamente despues de cancelar', () async {
    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: 3,
        sha256Esperado: hashAbc,
        cancelada: () => true,
      ),
      throwsA(error(TipoErrorIntegridadApk.cancelada)),
    );

    final resultado = await verificar();

    expect(resultado.sha256Calculado, hashAbc);
    expect(await archivo.readAsBytes(), [97, 98, 99]);
  });

  test('Conserva validacion de parametros ante cancelacion', () async {
    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: 3,
        sha256Esperado: 'invalido',
        cancelada: () => true,
      ),
      throwsA(error(TipoErrorIntegridadApk.sha256Invalido)),
    );

    await expectLater(
      servicio.verificar(
        ruta: archivo.path,
        tamanoEsperado: 0,
        sha256Esperado: hashAbc,
        cancelada: () => true,
      ),
      throwsA(error(TipoErrorIntegridadApk.tamanoInvalido)),
    );
  });

  test('Valida vector SHA256 conocido abc', () async {
    final resultado = await verificar();

    expect(resultado.sha256Calculado, hashAbc);
    expect(resultado.tamanoBytes, 3);
    expect(resultado.ruta, archivo.path);
  });

  test('No modifica el contenido verificado', () async {
    final antes = await archivo.readAsBytes();

    await verificar();

    expect(await archivo.readAsBytes(), antes);
  });

  test('Rechaza archivo alterado del mismo tamano', () async {
    await archivo.writeAsBytes([97, 98, 100]);

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorIntegridadApk.huellaIncorrecta)),
    );
  });

  test('Rechaza huella incorrecta', () async {
    await expectLater(
      verificar(hash: '0' * 64),
      throwsA(error(TipoErrorIntegridadApk.huellaIncorrecta)),
    );
  });

  final hashesInvalidos = [
    '',
    'a' * 63,
    'a' * 65,
    'g' * 64,
    hashAbc.toUpperCase(),
    '$hashAbc\n',
    ' ${hashAbc.substring(1)}',
    '${hashAbc.substring(0, 63)}\u0000',
  ];

  for (var i = 0; i < hashesInvalidos.length; i++) {
    test('Rechaza formato SHA256 invalido $i', () async {
      await expectLater(
        verificar(hash: hashesInvalidos[i]),
        throwsA(error(TipoErrorIntegridadApk.sha256Invalido)),
      );
    });
  }

  for (final tamano in [0, -1, maximoTamanoApk + 1]) {
    test('Rechaza tamano invalido $tamano', () async {
      await expectLater(
        verificar(tamano: tamano),
        throwsA(error(TipoErrorIntegridadApk.tamanoInvalido)),
      );
    });
  }

  test('Rechaza archivo inexistente', () async {
    await archivo.delete();

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorIntegridadApk.archivoInexistente)),
    );
  });

  test('Rechaza directorio en lugar de archivo', () async {
    await expectLater(
      verificar(ruta: raiz.path),
      throwsA(error(TipoErrorIntegridadApk.archivoNoPermitido)),
    );
  });

  test('Rechaza archivo truncado', () async {
    await archivo.writeAsBytes([97, 98]);

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorIntegridadApk.longitudIncorrecta)),
    );
  });

  test('Rechaza archivo con bytes adicionales', () async {
    await archivo.writeAsBytes([97, 98, 99, 100]);

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorIntegridadApk.longitudIncorrecta)),
    );
  });

  test('Rechaza archivo vacio', () async {
    await archivo.writeAsBytes([]);

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorIntegridadApk.longitudIncorrecta)),
    );
  });

  test('Verifica archivo binario de un byte', () async {
    final datos = [255];

    await archivo.writeAsBytes(datos);

    final resultado = await verificar(
      tamano: 1,
      hash: sha256.convert(datos).toString(),
    );

    expect(resultado.tamanoBytes, 1);
  });

  test('Verifica archivo binario de multiples bloques', () async {
    final datos = List<int>.generate(2 * 1024 * 1024, (i) => i % 256);

    await archivo.writeAsBytes(datos);

    final esperado = sha256.convert(datos).toString();

    final resultado = await verificar(tamano: datos.length, hash: esperado);

    expect(resultado.sha256Calculado, esperado);
    expect(resultado.tamanoBytes, datos.length);
  });

  test('Permite nueva verificacion despues de error', () async {
    await expectLater(
      verificar(hash: '0' * 64),
      throwsA(error(TipoErrorIntegridadApk.huellaIncorrecta)),
    );

    final resultado = await verificar();

    expect(resultado.sha256Calculado, hashAbc);
  });

  test('No elimina archivos cuando falla la integridad', () async {
    await expectLater(
      verificar(hash: '0' * 64),
      throwsA(error(TipoErrorIntegridadApk.huellaIncorrecta)),
    );

    expect(await archivo.exists(), isTrue);
  });

  test(
    'Rechaza enlace simbolico directo',
    () async {
      final enlace = Link('${raiz.path}${Platform.pathSeparator}enlace.part');

      await enlace.create(archivo.path);

      await expectLater(
        verificar(ruta: enlace.path),
        throwsA(error(TipoErrorIntegridadApk.archivoNoPermitido)),
      );

      expect(await archivo.exists(), isTrue);
    },
    skip:
        Platform.isWindows &&
            Platform.environment['NEUROMEDX_PRUEBAS_ENLACES_SIMBOLICOS'] != '1'
        ? 'Habilitar pruebas tras comprobar enlaces simbolicos.'
        : false,
  );
}
