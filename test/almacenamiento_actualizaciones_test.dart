import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/almacenamiento_actualizaciones_service.dart';

void main() {
  const reserva = AlmacenamientoActualizacionesService.reservaBytes;

  const ruta = '/data/user/0/com.example.neuromedex/cache';

  AlmacenamientoActualizacionesService servicio({
    Object? datos,
    bool android = true,
  }) {
    return AlmacenamientoActualizacionesService(
      esAndroid: () => android,
      consultar: () async => datos,
    );
  }

  Matcher error(TipoErrorAlmacenamiento tipo) {
    return isA<AlmacenamientoActualizacionesException>().having(
      (e) => e.tipo,
      'tipo',
      tipo,
    );
  }

  test('Reserva de seguridad de 64 MiB', () {
    expect(reserva, 67108864);
  });

  test('Plataforma no compatible sin llamada nativa', () async {
    var llamadas = 0;

    final s = AlmacenamientoActualizacionesService(
      esAndroid: () => false,
      consultar: () async {
        llamadas++;
        return null;
      },
    );

    await expectLater(
      s.preparar(tamanoBytes: 100),
      throwsA(error(TipoErrorAlmacenamiento.plataformaNoCompatible)),
    );

    expect(llamadas, 0);
  });

  for (final tamano in [0, -1, maximoTamanoApk + 1]) {
    test('Rechaza tamano invalido $tamano', () async {
      await expectLater(
        servicio().preparar(tamanoBytes: tamano),
        throwsA(error(TipoErrorAlmacenamiento.tamanoInvalido)),
      );
    });
  }

  test('Acepta espacio suficiente', () async {
    final resultado = await servicio(
      datos: {'directorio': ruta, 'bytes_disponibles': reserva + 1000},
    ).preparar(tamanoBytes: 100);

    expect(resultado.directorio, ruta);
    expect(resultado.bytesDisponibles, reserva + 1000);
  });

  test('Acepta exactamente el espacio requerido', () async {
    final resultado = await servicio(
      datos: {
        'directorio': ruta,
        'bytes_disponibles': reserva + maximoTamanoApk,
      },
    ).preparar(tamanoBytes: maximoTamanoApk);

    expect(resultado.bytesDisponibles, reserva + maximoTamanoApk);
  });

  test('Rechaza un byte menos del espacio requerido', () async {
    await expectLater(
      servicio(
        datos: {'directorio': ruta, 'bytes_disponibles': reserva + 99},
      ).preparar(tamanoBytes: 100),
      throwsA(error(TipoErrorAlmacenamiento.espacioInsuficiente)),
    );
  });

  test('Rechaza almacenamiento sin espacio', () async {
    await expectLater(
      servicio(
        datos: {'directorio': ruta, 'bytes_disponibles': 0},
      ).preparar(tamanoBytes: 100),
      throwsA(error(TipoErrorAlmacenamiento.espacioInsuficiente)),
    );
  });

  final invalidos = <Object?>[
    null,
    [],
    {},
    {'directorio': ruta},
    {'directorio': 'cache', 'bytes_disponibles': reserva},
    {'directorio': '', 'bytes_disponibles': reserva},
    {'directorio': '/', 'bytes_disponibles': reserva},
    {'directorio': '/cache\u0000', 'bytes_disponibles': reserva},
    {'directorio': ruta, 'bytes_disponibles': -1},
    {'directorio': ruta, 'bytes_disponibles': '100000000'},
    {'directorio': ruta, 'bytes_disponibles': 100000000.5},
    {'directorio': ruta, 'bytes_disponibles': reserva, 'extra': true},
  ];

  for (var i = 0; i < invalidos.length; i++) {
    test('Rechaza respuesta nativa invalida $i', () async {
      await expectLater(
        servicio(datos: invalidos[i]).preparar(tamanoBytes: 100),
        throwsA(error(TipoErrorAlmacenamiento.informacionNoDisponible)),
      );
    });
  }

  test('Controla error del canal nativo', () async {
    final s = AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async {
        throw PlatformException(code: 'ERROR');
      },
    );

    await expectLater(
      s.preparar(tamanoBytes: 100),
      throwsA(error(TipoErrorAlmacenamiento.informacionNoDisponible)),
    );
  });

  test('Controla canal nativo no registrado', () async {
    final s = AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async {
        throw MissingPluginException();
      },
    );

    await expectLater(
      s.preparar(tamanoBytes: 100),
      throwsA(error(TipoErrorAlmacenamiento.informacionNoDisponible)),
    );
  });

  test('Tiempo maximo de consulta nativa', () {
    expect(
      AlmacenamientoActualizacionesService.tiempoMaximo,
      const Duration(seconds: 5),
    );
  });
}
