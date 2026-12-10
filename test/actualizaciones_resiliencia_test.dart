import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/services/actualizaciones_service.dart';
import 'package:neuromedex/services/version_instalada_service.dart';

PackageInfo informacionValida() {
  return PackageInfo(
    appName: 'NeuroMedX Connect',
    packageName: 'com.example.neuromedex',
    version: '1.0.0',
    buildNumber: '5',
    buildSignature: '',
  );
}

http.Response respuestaCorrecta() {
  return http.Response(
    jsonEncode({
      'plataforma': 'android',
      'canal': 'beta',
      'estado': 'sin_publicaciones',
      'version_instalada': 5,
      'actualizacion_disponible': false,
      'actualizacion_obligatoria': false,
      'ultima_version': null,
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

class EntornoResiliencia {
  Duration tiempo = Duration.zero;
  int solicitudes = 0;
  int estadoHttp = 200;

  late final ActualizacionesController controlador = ActualizacionesController(
    tiempoTranscurrido: () => tiempo,
    versionService: VersionInstaladaService(
      esAndroid: () => true,
      obtenerInformacion: () async => informacionValida(),
      canal: 'beta',
    ),
    actualizacionesService: ActualizacionesService(
      crearCliente: () => MockClient((_) async {
        solicitudes++;

        if (estadoHttp == 200) {
          return respuestaCorrecta();
        }

        return http.Response('{}', estadoHttp, headers: {'retry-after': '120'});
      }),
    ),
  );

  void avanzar(Duration duracion) {
    tiempo += duracion;
  }
}

void main() {
  test('Limite de lectura nativa de cinco segundos', () {
    expect(VersionInstaladaService.tiempoMaximo, const Duration(seconds: 5));
  });

  test('Lectura nativa bloqueada termina con error controlado', () async {
    final pendiente = Completer<PackageInfo>();

    final servicio = VersionInstaladaService(
      esAndroid: () => true,
      obtenerInformacion: () => pendiente.future,
      canal: 'beta',
    );

    await expectLater(
      servicio.obtener(),
      throwsA(
        isA<VersionInstaladaException>().having(
          (error) => error.tipo,
          'tipo',
          TipoErrorVersionInstalada.informacionNoDisponible,
        ),
      ),
    );

    pendiente.complete(informacionValida());
  });

  test('Recuperacion despues de timeout nativo', () async {
    final pendiente = Completer<PackageInfo>();
    var intentos = 0;

    final servicio = VersionInstaladaService(
      esAndroid: () => true,
      canal: 'beta',
      obtenerInformacion: () {
        intentos++;

        return intentos == 1
            ? pendiente.future
            : Future.value(informacionValida());
      },
    );

    await expectLater(
      servicio.obtener(),
      throwsA(isA<VersionInstaladaException>()),
    );

    final instalada = await servicio.obtener();

    expect(instalada.versionCodigo, 5);
    expect(intentos, 2);

    pendiente.complete(informacionValida());
  });

  test('Error posterior a exito permite reintento automatico', () async {
    final entorno = EntornoResiliencia();
    final controlador = entorno.controlador;

    addTearDown(controlador.dispose);

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 1);

    entorno.avanzar(const Duration(seconds: 30));
    entorno.estadoHttp = 500;

    await controlador.consultarManualmente();

    expect(controlador.estado, EstadoControladorActualizaciones.error);

    entorno.avanzar(const Duration(seconds: 60));
    entorno.estadoHttp = 200;

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 3);

    expect(
      controlador.estado,
      EstadoControladorActualizaciones.sinPublicaciones,
    );
  });

  for (final codigo in [429, 503]) {
    test('Respeta Retry-After HTTP $codigo tras exito', () async {
      final entorno = EntornoResiliencia();
      final controlador = entorno.controlador;

      addTearDown(controlador.dispose);

      await controlador.consultarAutomaticamente();

      entorno.avanzar(const Duration(seconds: 30));
      entorno.estadoHttp = codigo;

      await controlador.consultarManualmente();

      expect(entorno.solicitudes, 2);

      expect(controlador.estado, EstadoControladorActualizaciones.error);

      entorno.avanzar(const Duration(seconds: 119));

      await controlador.consultarAutomaticamente();

      expect(entorno.solicitudes, 2);

      entorno.avanzar(const Duration(seconds: 1));
      entorno.estadoHttp = 200;

      await controlador.consultarAutomaticamente();

      expect(entorno.solicitudes, 3);

      expect(
        controlador.estado,
        EstadoControladorActualizaciones.sinPublicaciones,
      );
    });
  }

  test('Recuperacion restablece intervalo automatico de seis horas', () async {
    final entorno = EntornoResiliencia();
    final controlador = entorno.controlador;

    addTearDown(controlador.dispose);

    entorno.estadoHttp = 500;

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 1);

    entorno.avanzar(const Duration(seconds: 60));
    entorno.estadoHttp = 200;

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 2);

    entorno.avanzar(const Duration(hours: 5, minutes: 59, seconds: 59));

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 2);

    entorno.avanzar(const Duration(seconds: 1));

    await controlador.consultarAutomaticamente();

    expect(entorno.solicitudes, 3);
  });

  test('Timeout nativo no genera solicitudes HTTP', () async {
    final pendiente = Completer<PackageInfo>();
    var solicitudes = 0;

    final controlador = ActualizacionesController(
      versionService: VersionInstaladaService(
        esAndroid: () => true,
        canal: 'beta',
        obtenerInformacion: () => pendiente.future,
      ),
      actualizacionesService: ActualizacionesService(
        crearCliente: () => MockClient((_) async {
          solicitudes++;
          return respuestaCorrecta();
        }),
      ),
    );

    addTearDown(controlador.dispose);

    await controlador.consultarManualmente();

    expect(solicitudes, 0);

    expect(controlador.estado, EstadoControladorActualizaciones.error);

    expect(
      controlador.errorVersion,
      TipoErrorVersionInstalada.informacionNoDisponible,
    );

    expect(controlador.permiteDescarga, isFalse);
    expect(controlador.consultando, isFalse);

    pendiente.complete(informacionValida());
  });
}
