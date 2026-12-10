import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/services/integridad_apk_service.dart';

void main() {
  late Directory raiz;
  late File archivo;
  late IntegridadApkService servicio;
  late List<int> contenido;
  late String huella;

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp(
      'neuromedx_integridad_concurrente_',
    );

    archivo = File('${raiz.path}${Platform.pathSeparator}descarga.part');

    contenido = List<int>.generate(2 * 1024 * 1024, (i) => i % 256);

    huella = sha256.convert(contenido).toString();

    await archivo.writeAsBytes(contenido, flush: true);

    servicio = IntegridadApkService();
  });

  tearDown(() async {
    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  Future<ResultadoIntegridadApk> verificar({bool Function()? comprobacion}) {
    return servicio.verificar(
      ruta: archivo.path,
      tamanoEsperado: contenido.length,
      sha256Esperado: huella,
      cancelada: comprobacion,
    );
  }

  Future<void> comprobarAlteracion(
    void Function() modificar, {
    Matcher? errorEsperado,
  }) async {
    var comprobaciones = 0;
    var modificaciones = 0;

    await expectLater(
      verificar(
        comprobacion: () {
          comprobaciones++;

          // La tercera comprobacion ocurre despues del
          // estado inicial y antes de consumir el archivo.
          if (comprobaciones == 3) {
            modificar();
            modificaciones++;
          }

          // No solicitamos cancelar la operacion.
          return false;
        },
      ),
      throwsA(errorEsperado ?? isA<IntegridadApkException>()),
    );

    expect(comprobaciones, greaterThanOrEqualTo(3));
    expect(modificaciones, 1);
  }

  test('Rechaza alteracion de contenido con igual longitud', () async {
    final modificado = List<int>.of(contenido);

    modificado[0] = (modificado[0] + 1) % 256;

    await comprobarAlteracion(() {
      archivo.writeAsBytesSync(modificado, flush: true);
    });

    expect(await archivo.length(), contenido.length);

    expect(
      sha256.convert(await archivo.readAsBytes()).toString(),
      isNot(huella),
    );
  });

  test('Rechaza cambio de fecha aunque SHA256 sea correcto', () async {
    final anterior = await archivo.lastModified();

    await comprobarAlteracion(
      () {
        archivo.setLastModifiedSync(anterior.subtract(const Duration(days: 2)));
      },
      errorEsperado: isA<IntegridadApkException>().having(
        (e) => e.tipo,
        'tipo',
        TipoErrorIntegridadApk.archivoModificado,
      ),
    );

    expect(sha256.convert(await archivo.readAsBytes()).toString(), huella);

    expect(await archivo.lastModified(), isNot(anterior));
  });

  test('Rechaza truncamiento durante verificacion', () async {
    await comprobarAlteracion(() {
      archivo.writeAsBytesSync(
        contenido.sublist(0, contenido.length ~/ 2),
        flush: true,
      );
    });

    expect(await archivo.length(), contenido.length ~/ 2);
  });

  test('Rechaza crecimiento durante verificacion', () async {
    await comprobarAlteracion(() {
      archivo.writeAsBytesSync(
        [1, 2, 3, 4],
        mode: FileMode.append,
        flush: true,
      );
    });

    expect(await archivo.length(), contenido.length + 4);
  });

  test('Rechaza desaparicion del archivo durante verificacion', () async {
    await comprobarAlteracion(() {
      archivo.deleteSync();
    });

    expect(await archivo.exists(), isFalse);
  });

  test('Permite verificar nuevamente despues de una alteracion', () async {
    await comprobarAlteracion(() {
      archivo.writeAsBytesSync([1, 2, 3], flush: true);
    });

    await archivo.writeAsBytes(contenido, flush: true);

    final resultado = await verificar();

    expect(resultado.ruta, archivo.path);
    expect(resultado.tamanoBytes, contenido.length);
    expect(resultado.sha256Calculado, huella);
    expect(await archivo.exists(), isTrue);
  });
}
