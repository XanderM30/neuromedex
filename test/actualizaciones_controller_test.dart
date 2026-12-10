import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/actualizaciones_service.dart';
import 'package:neuromedex/services/version_instalada_service.dart';

class EntornoPruebas {
  Duration tiempo = Duration.zero;

  int consultas = 0;
  int lecturasVersion = 0;

  int instalada = 5;
  bool android = true;
  bool falloVersion = false;
  String paquete = paqueteAndroidOficial;

  late ActualizacionesController controlador;

  Future<http.Response> Function(http.Request)? manejador;

  EntornoPruebas() {
    controlador = ActualizacionesController(
      tiempoTranscurrido: () => tiempo,
      versionService: VersionInstaladaService(
        canal: 'beta',
        esAndroid: () => android,
        obtenerInformacion: () async {
          lecturasVersion++;

          if (falloVersion) {
            throw Exception('Error simulado');
          }

          return PackageInfo(
            appName: 'NeuroMedX Connect',
            packageName: paquete,
            version: '1.0.0',
            buildNumber: instalada.toString(),
          );
        },
      ),
      actualizacionesService: ActualizacionesService(
        crearCliente: () => MockClient((solicitud) async {
          consultas++;

          final personalizado = manejador;

          if (personalizado != null) {
            return personalizado(solicitud);
          }

          return respuesta();
        }),
      ),
    );
  }

  void avanzar(Duration duracion) {
    tiempo += duracion;
  }

  http.Response respuesta({
    bool publicada = false,
    int ultima = 10,
    int minima = 5,
  }) {
    final disponible = publicada && instalada < ultima;
    final obligatoria = disponible && instalada < minima;

    final String estado;

    if (!publicada) {
      estado = 'sin_publicaciones';
    } else if (instalada > ultima) {
      estado = 'version_superior';
    } else if (instalada == ultima) {
      estado = 'actualizado';
    } else if (obligatoria) {
      estado = 'actualizacion_requerida';
    } else {
      estado = 'actualizacion_disponible';
    }

    return http.Response(
      jsonEncode({
        'plataforma': 'android',
        'canal': 'beta',
        'estado': estado,
        'version_instalada': instalada,
        'actualizacion_disponible': disponible,
        'actualizacion_obligatoria': obligatoria,
        'ultima_version': publicada
            ? {
                'plataforma': 'android',
                'canal': 'beta',
                'version_nombre': '1.1.0',
                'version_codigo': ultima,
                'version_minima': minima,
                'identificador_paquete': paqueteAndroidOficial,
                'url_descarga':
                    'https://descargas.neuromedx.site/android/neuromedx-10.apk',
                'tamano_bytes': 100000000,
                'sha256': List.filled(64, 'a').join(),
                'certificado_sha256': certificadoAndroidOficial,
                'notas_version': 'Mejoras de seguridad.',
                'fecha_publicacion': '2026-12-03T12:00:00Z',
              }
            : null,
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  late EntornoPruebas entorno;
  late ActualizacionesController controlador;

  bool liberado = false;

  setUp(() {
    entorno = EntornoPruebas();
    controlador = entorno.controlador;
    liberado = false;
  });

  tearDown(() {
    if (!liberado) {
      controlador.dispose();
    }
  });

  group('Estados del controlador', () {
    test('Estado inicial', () {
      expect(controlador.estado, EstadoControladorActualizaciones.inicial);
      expect(controlador.resultado, isNull);
      expect(controlador.permiteDescarga, isFalse);
      expect(controlador.puedeConsultarManualmente, isTrue);
    });

    test('Estado consultando', () async {
      final inicio = Completer<void>();
      final pendiente = Completer<http.Response>();

      entorno.manejador = (_) {
        inicio.complete();
        return pendiente.future;
      };

      final consulta = controlador.consultarManualmente();

      await inicio.future;

      expect(controlador.consultando, isTrue);
      expect(controlador.permiteDescarga, isFalse);

      pendiente.complete(entorno.respuesta());

      await consulta;
    });

    test('Sin publicaciones', () async {
      await controlador.consultarAutomaticamente();

      expect(
        controlador.estado,
        EstadoControladorActualizaciones.sinPublicaciones,
      );
      expect(controlador.permiteDescarga, isFalse);
    });

    test('Aplicacion actualizada', () async {
      entorno.instalada = 10;

      entorno.manejador = (_) async => entorno.respuesta(publicada: true);

      await controlador.consultarManualmente();

      expect(controlador.estado, EstadoControladorActualizaciones.actualizado);
      expect(controlador.permiteDescarga, isFalse);
    });

    test('Actualizacion disponible', () async {
      entorno.manejador = (_) async => entorno.respuesta(publicada: true);

      await controlador.consultarManualmente();

      expect(controlador.estado, EstadoControladorActualizaciones.disponible);
      expect(controlador.permiteDescarga, isTrue);
      expect(controlador.actualizacionObligatoria, isFalse);
    });

    test('Actualizacion requerida', () async {
      entorno.instalada = 4;

      entorno.manejador = (_) async => entorno.respuesta(publicada: true);

      await controlador.consultarManualmente();

      expect(controlador.estado, EstadoControladorActualizaciones.requerida);
      expect(controlador.permiteDescarga, isTrue);
      expect(controlador.actualizacionObligatoria, isTrue);
    });

    test('Version superior sin downgrade', () async {
      entorno.instalada = 11;

      entorno.manejador = (_) async => entorno.respuesta(publicada: true);

      await controlador.consultarManualmente();

      expect(
        controlador.estado,
        EstadoControladorActualizaciones.versionSuperior,
      );
      expect(controlador.permiteDescarga, isFalse);
    });
  });

  group('Concurrencia', () {
    test('Diez consultas simultaneas generan una solicitud', () async {
      await Future.wait(
        List.generate(10, (_) => controlador.consultarManualmente()),
      );

      expect(entorno.consultas, 1);
      expect(entorno.lecturasVersion, 1);
    });

    test('Consulta manual y automatica comparten operacion', () async {
      final primera = controlador.consultarAutomaticamente();
      final segunda = controlador.consultarManualmente();

      expect(identical(primera, segunda), isTrue);

      await Future.wait([primera, segunda]);

      expect(entorno.consultas, 1);
    });
  });

  group('Intervalos de consulta', () {
    test('Consulta manual antes de 30 segundos bloqueada', () async {
      await controlador.consultarManualmente();

      entorno.avanzar(const Duration(seconds: 29));

      await controlador.consultarManualmente();

      expect(entorno.consultas, 1);
      expect(controlador.esperaRestante, const Duration(seconds: 1));
    });

    test('Consulta manual a los 30 segundos permitida', () async {
      await controlador.consultarManualmente();

      entorno.avanzar(const Duration(seconds: 30));

      await controlador.consultarManualmente();

      expect(entorno.consultas, 2);
    });

    test('Consulta automatica antes de seis horas bloqueada', () async {
      await controlador.consultarAutomaticamente();

      entorno.avanzar(const Duration(hours: 5, minutes: 59));

      await controlador.consultarAutomaticamente();

      expect(entorno.consultas, 1);
    });

    test('Consulta automatica a las seis horas permitida', () async {
      await controlador.consultarAutomaticamente();

      entorno.avanzar(const Duration(hours: 6));

      await controlador.consultarAutomaticamente();

      expect(entorno.consultas, 2);
    });

    test('Consulta manual no requiere esperar seis horas', () async {
      await controlador.consultarAutomaticamente();

      entorno.avanzar(const Duration(seconds: 30));

      expect(controlador.puedeConsultarManualmente, isTrue);

      await controlador.consultarManualmente();

      expect(entorno.consultas, 2);
    });
  });

  group('Manejo de errores', () {
    test('HTTP 429 respeta Retry-After', () async {
      entorno.manejador = (_) async =>
          http.Response('', 429, headers: {'retry-after': '120'});

      await controlador.consultarManualmente();

      expect(controlador.estado, EstadoControladorActualizaciones.error);

      expect(controlador.errorHttp, TipoErrorActualizacion.limiteSolicitudes);

      expect(controlador.esperaRestante, const Duration(seconds: 120));

      entorno.avanzar(const Duration(seconds: 119));

      await controlador.consultarManualmente();

      expect(entorno.consultas, 1);
    });

    test('HTTP 503 respeta Retry-After', () async {
      entorno.manejador = (_) async =>
          http.Response('', 503, headers: {'retry-after': '90'});

      await controlador.consultarManualmente();

      expect(
        controlador.errorHttp,
        TipoErrorActualizacion.servicioNoDisponible,
      );

      expect(controlador.esperaRestante, const Duration(seconds: 90));
    });

    test('Error de conexion espera 60 segundos', () async {
      entorno.manejador = (_) async {
        throw http.ClientException('Error simulado');
      };

      await controlador.consultarManualmente();

      expect(controlador.errorHttp, TipoErrorActualizacion.conexion);

      expect(controlador.esperaRestante, const Duration(seconds: 60));
    });

    test('Recuperacion despues del intervalo de error', () async {
      entorno.manejador = (_) async => http.Response('', 500);

      await controlador.consultarManualmente();

      entorno.avanzar(const Duration(seconds: 60));

      entorno.manejador = null;

      await controlador.consultarManualmente();

      expect(
        controlador.estado,
        EstadoControladorActualizaciones.sinPublicaciones,
      );

      expect(controlador.errorHttp, isNull);
      expect(entorno.consultas, 2);
    });

    test('Error de lectura no consulta servidor', () async {
      entorno.falloVersion = true;

      await controlador.consultarManualmente();

      expect(
        controlador.errorVersion,
        TipoErrorVersionInstalada.informacionNoDisponible,
      );

      expect(controlador.estado, EstadoControladorActualizaciones.error);

      expect(entorno.consultas, 0);
    });

    test('Paquete incorrecto no consulta servidor', () async {
      entorno.paquete = 'com.otra.app';

      await controlador.consultarManualmente();

      expect(
        controlador.errorVersion,
        TipoErrorVersionInstalada.paqueteIncorrecto,
      );

      expect(entorno.consultas, 0);
    });
  });

  group('Ciclo de vida y recursos', () {
    test('Plataforma incompatible no realiza consultas', () async {
      entorno.android = false;

      await controlador.consultarAutomaticamente();

      expect(controlador.estado, EstadoControladorActualizaciones.noCompatible);

      expect(entorno.consultas, 0);
      expect(controlador.puedeConsultarManualmente, isFalse);

      entorno.avanzar(const Duration(hours: 7));

      await controlador.consultarAutomaticamente();

      expect(entorno.consultas, 0);
    });

    test('Notificaciones de cambio de estado', () async {
      final estados = <EstadoControladorActualizaciones>[];

      controlador.addListener(() {
        estados.add(controlador.estado);
      });

      await controlador.consultarManualmente();

      expect(estados, contains(EstadoControladorActualizaciones.consultando));

      expect(estados.last, EstadoControladorActualizaciones.sinPublicaciones);
    });

    test('Dispose impide nuevas consultas', () async {
      controlador.dispose();
      liberado = true;

      await controlador.consultarManualmente();
      await controlador.consultarAutomaticamente();

      expect(entorno.consultas, 0);
      expect(controlador.permiteDescarga, isFalse);
      expect(controlador.puedeConsultarManualmente, isFalse);
    });

    test('Dispose durante una solicitud activa', () async {
      final inicio = Completer<void>();
      final pendiente = Completer<http.Response>();

      entorno.manejador = (_) {
        inicio.complete();
        return pendiente.future;
      };

      var notificaciones = 0;

      controlador.addListener(() {
        notificaciones++;
      });

      final consulta = controlador.consultarManualmente();

      await inicio.future;

      final anteriores = notificaciones;

      controlador.dispose();
      liberado = true;

      pendiente.complete(entorno.respuesta(publicada: true));

      await consulta;

      expect(notificaciones, anteriores);
      expect(controlador.resultado, isNull);
      expect(controlador.permiteDescarga, isFalse);
    });

    test('Error posterior invalida descarga anterior', () async {
      entorno.manejador = (_) async => entorno.respuesta(publicada: true);

      await controlador.consultarManualmente();

      expect(controlador.permiteDescarga, isTrue);

      entorno.avanzar(const Duration(seconds: 30));

      entorno.manejador = (_) async => http.Response('', 503);

      await controlador.consultarManualmente();

      expect(controlador.permiteDescarga, isFalse);
      expect(controlador.resultado, isNull);
    });
  });
}
