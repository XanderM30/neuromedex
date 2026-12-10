import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/version_instalada_service.dart';

PackageInfo informacion({
  String paquete = paqueteAndroidOficial,
  String version = '1.0.0',
  String codigo = '1',
}) => PackageInfo(
  appName: 'NeuroMedX Connect',
  packageName: paquete,
  version: version,
  buildNumber: codigo,
);

VersionInstaladaService servicio({
  PackageInfo? datos,
  bool android = true,
  String canal = 'beta',
}) => VersionInstaladaService(
  obtenerInformacion: () async => datos ?? informacion(),
  esAndroid: () => android,
  canal: canal,
);

Matcher errorEsperado(TipoErrorVersionInstalada tipo) => throwsA(
  predicate<VersionInstaladaException>((error) => error.tipo == tipo),
);

void main() {
  group('Contrato canonico de canales', () {
    test('Identificador no autorizado stable rechazado', () async {
      await expectLater(
        servicio(canal: 'stable').obtener(),
        errorEsperado(TipoErrorVersionInstalada.canalInvalido),
      );
    });
  });

  group('Identificacion correcta', () {
    test('Informacion oficial de NeuroMedX', () async {
      final resultado = await servicio().obtener();

      expect(resultado.nombreAplicacion, 'NeuroMedX Connect');
      expect(resultado.identificadorPaquete, paqueteAndroidOficial);
      expect(resultado.versionNombre, '1.0.0');
      expect(resultado.versionCodigo, 1);
      expect(resultado.canal, 'beta');
    });

    test('Version completa', () async {
      final resultado = await servicio().obtener();

      expect(resultado.versionCompleta, '1.0.0+1');
    });

    test('Nueva version sin modificar el servicio', () async {
      final resultado = await servicio(
        datos: informacion(version: '2.3.4', codigo: '125'),
      ).obtener();

      expect(resultado.versionNombre, '2.3.4');
      expect(resultado.versionCodigo, 125);
      expect(resultado.versionCompleta, '2.3.4+125');
    });

    test('Codigo maximo permitido', () async {
      final resultado = await servicio(
        datos: informacion(codigo: '2100000000'),
      ).obtener();

      expect(resultado.versionCodigo, maximoCodigoVersion);
    });
  });

  group('Plataforma y paquete', () {
    test('Plataforma no compatible', () async {
      await expectLater(
        servicio(android: false).obtener(),
        errorEsperado(TipoErrorVersionInstalada.plataformaNoCompatible),
      );
    });

    test('Paquete diferente', () async {
      await expectLater(
        servicio(datos: informacion(paquete: 'com.otra.app')).obtener(),
        errorEsperado(TipoErrorVersionInstalada.paqueteIncorrecto),
      );
    });

    test('Paquete vacio', () async {
      await expectLater(
        servicio(datos: informacion(paquete: '')).obtener(),
        errorEsperado(TipoErrorVersionInstalada.paqueteIncorrecto),
      );
    });
  });

  group('Validacion de version', () {
    final versiones = [
      '',
      '1.0',
      '1.0.0-beta',
      'v1.0.0',
      '1.0.0 ',
      '${List.filled(33, '1').join()}.0.0',
    ];

    for (var i = 0; i < versiones.length; i++) {
      test('Version invalida ${i + 1}', () async {
        await expectLater(
          servicio(datos: informacion(version: versiones[i])).obtener(),
          errorEsperado(TipoErrorVersionInstalada.versionInvalida),
        );
      });
    }
  });

  group('Codigo de compilacion', () {
    final codigos = [
      '',
      '0',
      '-1',
      '1.5',
      'abc',
      '01',
      '+1',
      '1 ',
      '2100000001',
    ];

    for (var i = 0; i < codigos.length; i++) {
      test('Codigo invalido ${i + 1}', () async {
        await expectLater(
          servicio(datos: informacion(codigo: codigos[i])).obtener(),
          errorEsperado(TipoErrorVersionInstalada.codigoInvalido),
        );
      });
    }
  });

  group('Canal de distribucion', () {
    test('Canal estable permitido', () async {
      final resultado = await servicio(canal: 'estable').obtener();

      expect(resultado.canal, 'estable');
    });

    test('Canal desconocido rechazado', () async {
      await expectLater(
        servicio(canal: 'desarrollo').obtener(),
        errorEsperado(TipoErrorVersionInstalada.canalInvalido),
      );
    });
  });

  group('Error de lectura', () {
    test('Informacion no disponible', () async {
      final api = VersionInstaladaService(
        esAndroid: () => true,
        canal: 'beta',
        obtenerInformacion: () async {
          throw Exception('Error simulado');
        },
      );

      await expectLater(
        api.obtener(),
        errorEsperado(TipoErrorVersionInstalada.informacionNoDisponible),
      );
    });
  });
}
