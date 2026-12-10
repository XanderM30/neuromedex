import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/verificacion_apk_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const rutaValida =
      '/data/user/0/com.example.neuromedex/cache/'
      'neuromedx_apk_prueba/descarga.part';

  late int llamadas;
  late Map<String, Object>? argumentos;
  late Object? respuesta;
  late Object? fallo;
  late VerificacionApkService servicio;

  Map<String, Object> respuestaValida() => {
    'paquete': paqueteAndroidOficial,
    'certificado_sha256': certificadoAndroidOficial,
    'version_codigo': 10,
    'version_instalada': 1,
    'tamano_bytes': 1024,
  };

  setUp(() {
    llamadas = 0;
    argumentos = null;
    respuesta = respuestaValida();
    fallo = null;

    servicio = VerificacionApkService(
      esAndroid: () => true,
      verificarNativo: (datos) async {
        llamadas++;
        argumentos = datos;

        final error = fallo;

        if (error != null) {
          throw error;
        }

        return respuesta;
      },
    );
  });

  Future<IdentidadApkVerificada> verificar({
    String ruta = rutaValida,
    int version = 10,
    int tamano = 1024,
  }) => servicio.verificar(
    ruta: ruta,
    versionEsperada: version,
    tamanoEsperado: tamano,
  );

  Matcher error(TipoErrorVerificacionApk tipo) =>
      isA<VerificacionApkException>().having((e) => e.tipo, 'tipo', tipo);

  test('Identidad valida y argumentos exactos', () async {
    final resultado = await verificar();

    expect(resultado.paquete, paqueteAndroidOficial);
    expect(resultado.certificadoSha256, certificadoAndroidOficial);
    expect(resultado.versionCodigo, 10);
    expect(resultado.versionInstalada, 1);
    expect(resultado.tamanoBytes, 1024);
    expect(llamadas, 1);

    expect(argumentos, {
      'ruta': rutaValida,
      'version_codigo': 10,
      'tamano_bytes': 1024,
    });
  });

  test('Plataforma incompatible no invoca Android', () async {
    servicio = VerificacionApkService(
      esAndroid: () => false,
      verificarNativo: (_) async {
        llamadas++;
        return respuesta;
      },
    );

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.plataformaNoCompatible)),
    );

    expect(llamadas, 0);
  });

  for (final version in [0, maximoCodigoVersion + 1]) {
    test('Rechaza codigo solicitado $version', () async {
      await expectLater(
        verificar(version: version),
        throwsA(error(TipoErrorVerificacionApk.argumentosInvalidos)),
      );

      expect(llamadas, 0);
    });
  }

  for (final tamano in [0, maximoTamanoApk + 1]) {
    test('Rechaza tamano solicitado $tamano', () async {
      await expectLater(
        verificar(tamano: tamano),
        throwsA(error(TipoErrorVerificacionApk.argumentosInvalidos)),
      );

      expect(llamadas, 0);
    });
  }

  final rutasInvalidas = [
    'neuromedx_apk_prueba/descarga.part',
    '/cache/../neuromedx_apk_prueba/descarga.part',
    '/cache/directorio_ajeno/descarga.part',
    '/cache/neuromedx_apk_prueba/otro.apk',
    '/cache/neuromedx_apk_prueba/descarga.part\u0000',
  ];

  for (var i = 0; i < rutasInvalidas.length; i++) {
    test('Rechaza ruta invalida ${i + 1}', () async {
      await expectLater(
        verificar(ruta: rutasInvalidas[i]),
        throwsA(error(TipoErrorVerificacionApk.rutaNoPermitida)),
      );

      expect(llamadas, 0);
    });
  }

  test('Respuesta nula rechazada', () async {
    respuesta = null;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.respuestaInvalida)),
    );
  });

  test('Campo adicional rechazado', () async {
    respuesta = respuestaValida()..['extra'] = true;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.respuestaInvalida)),
    );
  });

  test('Campo ausente rechazado', () async {
    respuesta = respuestaValida()..remove('paquete');

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.respuestaInvalida)),
    );
  });

  test('Tipo numerico incorrecto rechazado', () async {
    respuesta = respuestaValida()..['version_codigo'] = 10.0;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.respuestaInvalida)),
    );
  });

  test('Paquete distinto rechazado', () async {
    respuesta = respuestaValida()..['paquete'] = 'com.example.ajeno';

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.paqueteIncorrecto)),
    );
  });

  test('Certificado distinto rechazado', () async {
    respuesta = respuestaValida()..['certificado_sha256'] = 'a' * 64;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.certificadoIncorrecto)),
    );
  });

  test('Version distinta de la publicada rechazada', () async {
    respuesta = respuestaValida()..['version_codigo'] = 11;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.versionIncorrecta)),
    );
  });

  test('Version igual a instalada rechazada', () async {
    respuesta = respuestaValida()..['version_instalada'] = 10;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.versionNoSuperior)),
    );
  });

  test('Version inferior a instalada rechazada', () async {
    respuesta = respuestaValida()..['version_instalada'] = 11;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.versionNoSuperior)),
    );
  });

  test('Version instalada invalida rechazada', () async {
    respuesta = respuestaValida()..['version_instalada'] = 0;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.respuestaInvalida)),
    );
  });

  test('Tamano distinto rechazado', () async {
    respuesta = respuestaValida()..['tamano_bytes'] = 1025;

    await expectLater(
      verificar(),
      throwsA(error(TipoErrorVerificacionApk.tamanoIncorrecto)),
    );
  });

  test('Errores nativos conocidos conservan su tipo', () async {
    const errores = {
      'ARGUMENTOS_INVALIDOS': TipoErrorVerificacionApk.argumentosInvalidos,
      'RUTA_NO_PERMITIDA': TipoErrorVerificacionApk.rutaNoPermitida,
      'TAMANO_INCORRECTO': TipoErrorVerificacionApk.tamanoIncorrecto,
      'APK_INVALIDO': TipoErrorVerificacionApk.apkInvalido,
      'PAQUETE_INCORRECTO': TipoErrorVerificacionApk.paqueteIncorrecto,
      'CERTIFICADO_INCORRECTO': TipoErrorVerificacionApk.certificadoIncorrecto,
      'FIRMA_NO_DISPONIBLE': TipoErrorVerificacionApk.firmaNoDisponible,
      'FIRMA_MULTIPLE': TipoErrorVerificacionApk.firmaMultiple,
      'VERSION_INCORRECTA': TipoErrorVerificacionApk.versionIncorrecta,
      'VERSION_NO_SUPERIOR': TipoErrorVerificacionApk.versionNoSuperior,
      'PAQUETE_INSTALADO_INCORRECTO':
          TipoErrorVerificacionApk.paqueteInstaladoIncorrecto,
      'CERTIFICADO_INSTALADO_INCORRECTO':
          TipoErrorVerificacionApk.certificadoInstaladoIncorrecto,
      'ARCHIVO_MODIFICADO': TipoErrorVerificacionApk.archivoModificado,
      'VERIFICACION_NO_DISPONIBLE': TipoErrorVerificacionApk.noDisponible,
    };

    for (final entrada in errores.entries) {
      fallo = PlatformException(
        code: entrada.key,
        message: 'TOKEN_PRIVADO_FICTICIO',
        details: '/ruta/privada/ficticia',
      );

      try {
        await verificar();
        fail('La verificacion debio fallar.');
      } on VerificacionApkException catch (e) {
        expect(e.tipo, entrada.value);
        expect(e.toString(), isNot(contains('TOKEN_PRIVADO_FICTICIO')));
        expect(e.toString(), isNot(contains('/ruta/privada')));
      }
    }

    expect(llamadas, errores.length);
  });

  test('Errores desconocidos se convierten en error seguro', () async {
    for (final excepcion in [
      PlatformException(code: 'DESCONOCIDO', message: 'TOKEN_PRIVADO_FICTICIO'),
      MissingPluginException('TOKEN_PRIVADO_FICTICIO'),
      StateError('TOKEN_PRIVADO_FICTICIO'),
    ]) {
      fallo = excepcion;

      try {
        await verificar();
        fail('La verificacion debio fallar.');
      } on VerificacionApkException catch (e) {
        expect(e.tipo, TipoErrorVerificacionApk.noDisponible);

        expect(e.toString(), isNot(contains('TOKEN_PRIVADO_FICTICIO')));
      }
    }
  });

  test('Contrato real MethodChannel', () async {
    const canal = MethodChannel('neuromedx/verificacion_apk');

    final mensajero =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    mensajero.setMockMethodCallHandler(canal, (llamada) async {
      expect(llamada.method, 'verificar');

      expect(llamada.arguments, {
        'ruta': rutaValida,
        'version_codigo': 10,
        'tamano_bytes': 1024,
      });

      return respuestaValida();
    });

    addTearDown(() {
      mensajero.setMockMethodCallHandler(canal, null);
    });

    servicio = VerificacionApkService(esAndroid: () => true);

    final resultado = await verificar();

    expect(resultado.versionCodigo, 10);
    expect(resultado.certificadoSha256, certificadoAndroidOficial);
  });
}
