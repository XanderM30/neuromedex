import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/services/instalacion_apk_service.dart';

void main() {
  late List<String> llamadas;

  setUp(() {
    llamadas = [];
  });

  InstalacionApkService crearServicio(Object? respuesta) {
    return InstalacionApkService(
      esAndroid: () => true,
      invocarNativo: (metodo, argumentos) async {
        llamadas.add(metodo);
        return respuesta;
      },
    );
  }

  Map<String, Object> recuperacion({
    String estado = 'SIN_OPERACION',
    int sesion = -1,
    int version = 0,
    bool reintentar = true,
  }) {
    return {
      'estado': estado,
      'sesion_id': sesion,
      'version_esperada': version,
      'version_instalada': 2,
      'puede_reintentar': reintentar,
    };
  }

  Matcher errorConCodigo(String codigo) {
    return isA<InstalacionApkException>().having(
      (error) => error.codigo,
      'codigo',
      codigo,
    );
  }

  group('Permisos de instalacion', () {
    test('INS-01: permiso autorizado', () async {
      final servicio = crearServicio(true);

      expect(await servicio.consultarPermiso(), isTrue);
      expect(llamadas, ['consultarPermiso']);
    });

    test('INS-02: permiso no autorizado', () async {
      final servicio = crearServicio(false);

      expect(await servicio.consultarPermiso(), isFalse);
    });

    test('INS-03: respuesta de permiso invalida', () async {
      final servicio = crearServicio('true');

      await expectLater(
        servicio.consultarPermiso(),
        throwsA(isA<InstalacionApkException>()),
      );
    });
  });

  group('Confirmacion de instalacion', () {
    test('INS-04: confirmacion solicitada', () async {
      final servicio = crearServicio('CONFIRMACION_SOLICITADA');

      await servicio.confirmarInstalacion();

      expect(llamadas, ['confirmarInstalacion']);
    });

    test('INS-05: respuesta de confirmacion invalida', () async {
      final servicio = crearServicio('INSTALADA');

      await expectLater(
        servicio.confirmarInstalacion(),
        throwsA(errorConCodigo('RESPUESTA_INVALIDA')),
      );
    });

    test('INS-06: confirmacion duplicada rechazada', () async {
      final servicio = InstalacionApkService(
        esAndroid: () => true,
        invocarNativo: (metodo, argumentos) async {
          throw PlatformException(code: 'CONFIRMACION_YA_SOLICITADA');
        },
      );

      await expectLater(
        servicio.confirmarInstalacion(),
        throwsA(errorConCodigo('CONFIRMACION_YA_SOLICITADA')),
      );
    });

    test('INS-07: confirmacion no disponible', () async {
      final servicio = InstalacionApkService(
        esAndroid: () => true,
        invocarNativo: (metodo, argumentos) async {
          throw PlatformException(code: 'CONFIRMACION_NO_DISPONIBLE');
        },
      );

      await expectLater(
        servicio.confirmarInstalacion(),
        throwsA(errorConCodigo('CONFIRMACION_NO_DISPONIBLE')),
      );
    });
  });

  group('Cancelacion de instalacion', () {
    test('INS-08: respuesta de cancelacion valida', () async {
      final servicio = crearServicio(
        recuperacion(estado: 'INSTALACION_CANCELADA', sesion: 10, version: 3),
      );

      await servicio.cancelarInstalacion();

      expect(llamadas, ['cancelarInstalacion']);
    });

    test('INS-09: respuesta incompleta rechazada', () async {
      final servicio = crearServicio({'estado': 'INSTALACION_CANCELADA'});

      await expectLater(
        servicio.cancelarInstalacion(),
        throwsA(errorConCodigo('RESPUESTA_INVALIDA')),
      );
    });

    test('INS-10: tipo de respuesta incorrecto', () async {
      final servicio = crearServicio(true);

      await expectLater(
        servicio.cancelarInstalacion(),
        throwsA(errorConCodigo('RESPUESTA_INVALIDA')),
      );
    });

    test('INS-11: cancelacion no confirmada', () async {
      final servicio = InstalacionApkService(
        esAndroid: () => true,
        invocarNativo: (metodo, argumentos) async {
          throw PlatformException(code: 'CANCELACION_NO_CONFIRMADA');
        },
      );

      await expectLater(
        servicio.cancelarInstalacion(),
        throwsA(errorConCodigo('CANCELACION_NO_CONFIRMADA')),
      );
    });
  });

  group('Recuperacion de instalacion', () {
    test('INS-12: sin operacion pendiente', () async {
      final servicio = crearServicio(recuperacion());

      final estado = await servicio.recuperarEstado();

      expect(estado.activa, isFalse);
      expect(estado.puedeReintentar, isTrue);
    });

    test('INS-13: confirmacion pendiente', () async {
      final servicio = crearServicio(
        recuperacion(
          estado: 'PENDIENTE_CONFIRMACION',
          sesion: 10,
          version: 3,
          reintentar: false,
        ),
      );

      final estado = await servicio.recuperarEstado();

      expect(estado.activa, isTrue);
      expect(estado.puedeReintentar, isFalse);
    });

    test('INS-14: resultado incierto', () async {
      final servicio = crearServicio(
        recuperacion(
          estado: 'RESULTADO_INCIERTO',
          sesion: 10,
          version: 3,
          reintentar: false,
        ),
      );

      final estado = await servicio.recuperarEstado();

      expect(estado.activa, isTrue);
      expect(estado.confirmada, isFalse);
      expect(estado.puedeReintentar, isFalse);
    });

    test('INS-15: version instalada confirmada', () async {
      final servicio = crearServicio(
        recuperacion(
          estado: 'VERSION_INSTALADA_CONFIRMADA',
          sesion: 10,
          version: 3,
        ),
      );

      final estado = await servicio.recuperarEstado();

      expect(estado.confirmada, isTrue);
      expect(estado.activa, isFalse);
    });
  });
}
