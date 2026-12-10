import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/services/actualizaciones_service.dart';
import 'package:neuromedex/services/almacenamiento_actualizaciones_service.dart';
import 'package:neuromedex/services/descarga_apk_service.dart';
import 'package:neuromedex/services/descarga_verificada_apk_service.dart';
import 'package:neuromedex/services/limpieza_apk_service.dart';
import 'package:neuromedex/services/integridad_apk_service.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';
import 'package:neuromedex/services/version_instalada_service.dart';

class IntegridadClasificacionPrueba extends IntegridadApkService {
  final Object? Function() obtenerError;

  IntegridadClasificacionPrueba(this.obtenerError);

  @override
  Future<ResultadoIntegridadApk> verificar({
    required String ruta,
    required int tamanoEsperado,
    required String sha256Esperado,
    bool Function()? cancelada,
  }) async {
    final error = obtenerError();

    if (error != null) {
      throw error;
    }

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
  late ActualizacionesController controlador;
  late DescargaVerificadaApkService descarga;

  late Duration reloj;
  late int espacio;
  late int consultas;
  late int solicitudes;
  late int estadoHttp;
  late String? retryAfterDescarga;
  late int estadoConsultaHttp;
  late int codigoPublicacion;
  late String hash;
  late bool liberado;
  late Object? falloConsulta;
  late Object? falloTransferencia;
  late Object? falloIntegridad;

  const hashAbc =
      'ba7816bf8f01cfea414140de5dae2223'
      'b00361a396177a9cb410ff61f20015ad';

  setUp(() async {
    raiz = await Directory.systemTemp.createTemp(
      'neuromedx_controlador_prueba_',
    );

    reloj = Duration.zero;
    espacio = 1024 * 1024 * 1024;
    consultas = 0;
    solicitudes = 0;
    estadoHttp = 200;
    retryAfterDescarga = null;
    estadoConsultaHttp = 200;
    codigoPublicacion = 2;
    hash = hashAbc;
    liberado = false;
    falloConsulta = null;
    falloTransferencia = null;
    falloIntegridad = null;

    final almacenamiento = AlmacenamientoActualizacionesService(
      esAndroid: () => true,
      consultar: () async => {
        'directorio': '/cache',
        'bytes_disponibles': espacio,
      },
    );

    descarga = DescargaVerificadaApkService(
      integridad: IntegridadClasificacionPrueba(() => falloIntegridad),
      almacenamiento: almacenamiento,
      resolverDirectorio: (_) => raiz,
      limpieza: LimpiezaApkService(
        ahora: () => DateTime.now().add(const Duration(hours: 48)),
      ),
      descarga: DescargaApkService(
        almacenamiento: almacenamiento,
        resolverDirectorio: (_) => raiz,
        transferencia: TransferenciaApkService(
          crearCliente: () => MockClient((_) async {
            solicitudes++;

            final error = falloTransferencia;

            if (error != null) {
              throw error;
            }

            return http.Response.bytes(
              [97, 98, 99],
              estadoHttp,
              headers: {
                'content-type': 'application/octet-stream',
                if (retryAfterDescarga != null)
                  'retry-after': retryAfterDescarga!,
              },
            );
          }),
        ),
      ),
    );

    controlador = ActualizacionesController(
      tiempoTranscurrido: () => reloj,
      descargaService: descarga,
      versionService: VersionInstaladaService(
        esAndroid: () => true,
        canal: 'beta',
        obtenerInformacion: () async => PackageInfo(
          appName: 'NeuroMedX Connect',
          packageName: paqueteAndroidOficial,
          version: '1.0.0',
          buildNumber: '1',
        ),
      ),
      actualizacionesService: ActualizacionesService(
        crearCliente: () => MockClient((_) async {
          consultas++;

          final error = falloConsulta;

          if (error != null) {
            throw error;
          }

          if (estadoConsultaHttp != 200) {
            return http.Response(
              '{}',
              estadoConsultaHttp,
              headers: {'retry-after': '60'},
            );
          }

          return http.Response(
            jsonEncode({
              'plataforma': 'android',
              'canal': 'beta',
              'estado': 'actualizacion_disponible',
              'version_instalada': 1,
              'actualizacion_disponible': true,
              'actualizacion_obligatoria': false,
              'ultima_version': {
                'plataforma': 'android',
                'canal': 'beta',
                'version_nombre': '1.1.0',
                'version_codigo': codigoPublicacion,
                'version_minima': 1,
                'identificador_paquete': paqueteAndroidOficial,
                'url_descarga':
                    'https://descargas.neuromedx.site/android/prueba.apk',
                'tamano_bytes': 3,
                'sha256': hash,
                'certificado_sha256': certificadoAndroidOficial,
                'notas_version': 'Actualizacion de prueba.',
                'fecha_publicacion': '2026-12-03T12:00:00Z',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
    );
  });

  tearDown(() async {
    if (descarga.pendiente != null && !descarga.activa) {
      await descarga.descartarPendiente();
    }

    if (!liberado) {
      controlador.dispose();
    }

    if (await raiz.exists()) {
      await raiz.delete(recursive: true);
    }
  });

  Future<void> consultar() async {
    await controlador.consultarManualmente();

    expect(controlador.estado, EstadoControladorActualizaciones.disponible);
  }

  test('No descarga sin version consultada', () async {
    expect(controlador.puedeIniciarDescarga, isFalse);

    await controlador.iniciarDescarga();

    expect(solicitudes, 0);
  });

  test('Habilita descarga con version disponible', () async {
    await consultar();

    expect(controlador.puedeIniciarDescarga, isTrue);
  });

  test('Descarga verifica y conserva estado de consulta', () async {
    await consultar();

    await controlador.iniciarDescarga();

    expect(
      controlador.estadoDescarga,
      EstadoControladorDescarga.integridadVerificada,
    );

    expect(controlador.estado, EstadoControladorActualizaciones.disponible);

    expect(controlador.tieneArchivoVerificado, isTrue);
    expect(controlador.descargaActiva, isFalse);
    expect(controlador.puedeIniciarDescarga, isFalse);
    expect(controlador.puedeDescartarDescarga, isTrue);
    expect(controlador.progresoDescarga?.bytesRecibidos, 3);
    expect(solicitudes, 1);
  });

  test('Notifica las etapas de descarga', () async {
    await consultar();

    final estados = <EstadoControladorDescarga>[];

    controlador.addListener(() {
      estados.add(controlador.estadoDescarga);
    });

    await controlador.iniciarDescarga();

    expect(
      estados,
      containsAllInOrder([
        EstadoControladorDescarga.preparando,
        EstadoControladorDescarga.descargando,
        EstadoControladorDescarga.verificando,
        EstadoControladorDescarga.integridadVerificada,
      ]),
    );
  });

  test('Impide descargas simultaneas', () async {
    await consultar();

    final primera = controlador.iniciarDescarga();

    await controlador.iniciarDescarga();
    await primera;

    expect(solicitudes, 1);
  });

  test('Impide consultas durante descarga activa', () async {
    await consultar();

    reloj = const Duration(hours: 7);

    final operacion = controlador.iniciarDescarga();

    expect(controlador.puedeConsultarManualmente, isFalse);

    await controlador.consultarManualmente();
    await controlador.consultarAutomaticamente();

    await operacion;

    expect(consultas, 1);
  });

  test('Impide consulta con archivo verificado pendiente', () async {
    await consultar();
    await controlador.iniciarDescarga();

    reloj = const Duration(hours: 7);

    await controlador.consultarManualmente();

    expect(consultas, 1);
    expect(controlador.puedeConsultarManualmente, isFalse);
  });

  test('Cancela durante preparacion', () async {
    await consultar();

    final operacion = controlador.iniciarDescarga();

    expect(controlador.cancelarDescarga(), isTrue);
    expect(controlador.cancelarDescarga(), isFalse);

    await operacion;

    expect(controlador.estadoDescarga, EstadoControladorDescarga.cancelada);

    expect(solicitudes, 0);
    expect(await raiz.list().isEmpty, isTrue);
    expect(controlador.puedeIniciarDescarga, isTrue);
  });

  test('Cancela al comenzar verificacion', () async {
    await consultar();

    controlador.addListener(() {
      if (controlador.estadoDescarga == EstadoControladorDescarga.verificando) {
        controlador.cancelarDescarga();
      }
    });

    await controlador.iniciarDescarga();

    expect(controlador.estadoDescarga, EstadoControladorDescarga.cancelada);

    expect(await raiz.list().isEmpty, isTrue);
    expect(controlador.tieneArchivoVerificado, isFalse);
  });

  test('Descarta archivo y permite otra descarga', () async {
    await consultar();
    await controlador.iniciarDescarga();

    await controlador.descartarDescarga();

    expect(await raiz.list().isEmpty, isTrue);
    expect(controlador.tieneArchivoVerificado, isFalse);
    expect(controlador.puedeIniciarDescarga, isTrue);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
  });

  test('Clasifica falta de espacio y espera de reintento', () async {
    await consultar();

    espacio = 0;

    await controlador.iniciarDescarga();

    expect(
      controlador.errorDescarga,
      TipoErrorControladorDescarga.espacioInsuficiente,
    );

    expect(controlador.esperaDescargaRestante, const Duration(seconds: 30));

    expect(controlador.puedeIniciarDescarga, isFalse);
    expect(solicitudes, 0);

    espacio = 1024 * 1024 * 1024;
    reloj = const Duration(seconds: 30);

    expect(controlador.puedeIniciarDescarga, isTrue);

    await controlador.iniciarDescarga();

    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Error HTTP transitorio permite reintento controlado', () async {
    await consultar();

    estadoHttp = 503;

    await controlador.iniciarDescarga();

    expect(controlador.errorDescarga, TipoErrorControladorDescarga.servidor);

    expect(controlador.puedeIniciarDescarga, isFalse);

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    reloj = const Duration(seconds: 30);
    estadoHttp = 200;

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('SHA256 incorrecto exige nueva consulta', () async {
    hash = '0' * 64;

    await consultar();
    await controlador.iniciarDescarga();

    expect(controlador.errorDescarga, TipoErrorControladorDescarga.integridad);

    expect(await raiz.list().isEmpty, isTrue);

    reloj = const Duration(hours: 7);

    expect(controlador.puedeIniciarDescarga, isFalse);

    hash = hashAbc;

    await controlador.consultarManualmente();

    expect(controlador.puedeIniciarDescarga, isTrue);
  });

  test('Recupera archivos huerfanos desde controlador', () async {
    final temporal = await raiz.createTemp(DescargaApkService.prefijoTemporal);

    final archivo = File(
      '${temporal.path}${Platform.pathSeparator}'
      '${DescargaApkService.nombreTemporal}',
    );

    await archivo.writeAsBytes([1, 2, 3]);

    espacio = 0;

    expect(await controlador.recuperarDescargasHuerfanas(), 1);

    expect(await temporal.exists(), isFalse);
    expect(controlador.descargaActiva, isFalse);
  });

  test('Liberar controlador cancela operacion activa', () async {
    await consultar();

    final operacion = controlador.iniciarDescarga();

    controlador.dispose();
    liberado = true;

    await operacion;

    expect(descarga.activa, isFalse);
    expect(descarga.pendiente, isNull);
    expect(await raiz.list().isEmpty, isTrue);
    expect(controlador.puedeIniciarDescarga, isFalse);
  });

  test('Consulta manual conserva plazo de descarga', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    estadoHttp = 503;

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    reloj += const Duration(seconds: 10);

    await controlador.consultarManualmente();

    expect(consultas, 2);
    expect(controlador.permiteDescarga, isTrue);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 20));
    expect(controlador.puedeIniciarDescarga, isFalse);

    estadoHttp = 200;

    reloj += const Duration(seconds: 19);

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 1));

    reloj += const Duration(seconds: 1);

    expect(controlador.puedeIniciarDescarga, isTrue);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Consulta automatica conserva plazo de descarga', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    estadoHttp = 503;

    await controlador.iniciarDescarga();

    reloj += const Duration(seconds: 5);

    await controlador.consultarAutomaticamente();

    expect(consultas, 2);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 25));
    expect(controlador.puedeIniciarDescarga, isFalse);

    estadoHttp = 200;

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    reloj += const Duration(seconds: 25);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Nueva publicacion no elimina plazo vigente', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    estadoHttp = 503;

    await controlador.iniciarDescarga();

    codigoPublicacion = 3;

    reloj += const Duration(seconds: 10);

    await controlador.consultarManualmente();

    expect(controlador.resultado?.ultimaVersion?.codigo, 3);
    expect(consultas, 2);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 20));

    expect(controlador.puedeIniciarDescarga, isFalse);

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    estadoHttp = 200;
    reloj += const Duration(seconds: 20);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Consulta fallida conserva restriccion de descarga', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    estadoHttp = 503;

    await controlador.iniciarDescarga();

    reloj += const Duration(seconds: 10);
    estadoConsultaHttp = 503;

    await controlador.consultarManualmente();

    expect(consultas, 2);
    expect(controlador.estado, EstadoControladorActualizaciones.error);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 20));
    expect(controlador.esperaRestante, const Duration(seconds: 60));

    reloj += const Duration(seconds: 20);

    expect(controlador.esperaDescargaRestante, Duration.zero);
    expect(controlador.puedeIniciarDescarga, isFalse);

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    reloj += const Duration(seconds: 40);

    estadoConsultaHttp = 200;
    estadoHttp = 200;

    await controlador.consultarManualmente();
    await controlador.iniciarDescarga();

    expect(consultas, 3);
    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Intentos repetidos no eluden restriccion temporal', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    estadoHttp = 503;

    await controlador.iniciarDescarga();

    reloj += const Duration(seconds: 10);

    await controlador.consultarManualmente();

    estadoHttp = 200;

    for (var i = 0; i < 10; i++) {
      await controlador.iniciarDescarga();
      await controlador.consultarManualmente();
      await controlador.consultarAutomaticamente();
    }

    expect(consultas, 2);
    expect(solicitudes, 1);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 20));
    expect(await raiz.list().isEmpty, isTrue);

    reloj += const Duration(seconds: 20);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Nuevo error recuperable establece otro plazo completo', () async {
    await consultar();

    estadoHttp = 503;

    await controlador.iniciarDescarga();

    reloj += const Duration(seconds: 30);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 30));

    reloj += const Duration(seconds: 29);

    estadoHttp = 200;

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.puedeIniciarDescarga, isFalse);

    reloj += const Duration(seconds: 1);

    await controlador.iniciarDescarga();

    expect(solicitudes, 3);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  test('Consulta conserva espera por almacenamiento insuficiente', () async {
    await consultar();

    reloj = const Duration(hours: 7);
    espacio = 0;

    await controlador.iniciarDescarga();

    expect(
      controlador.errorDescarga,
      TipoErrorControladorDescarga.espacioInsuficiente,
    );

    expect(solicitudes, 0);

    reloj += const Duration(seconds: 10);

    espacio = 1024 * 1024 * 1024;

    await controlador.consultarManualmente();

    expect(consultas, 2);
    expect(controlador.esperaDescargaRestante, const Duration(seconds: 20));

    await controlador.iniciarDescarga();

    expect(solicitudes, 0);

    reloj += const Duration(seconds: 20);

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);
    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  group('Restricciones HTTP de descarga', () {
    final casos = <(int, String?, int)>[
      (429, '120', 120),
      (503, '3600', 3600),
      (429, '15', 30),
      (503, '0', 30),
      (429, null, 30),
      (503, 'invalido', 30),
      (429, '-10', 30),
      (503, '999999999999999999999999', 86400),
      (500, '120', 30),
    ];

    for (var i = 0; i < casos.length; i++) {
      final (estado, cabecera, segundos) = casos[i];

      test('Respeta plazo HTTP caso $i', () async {
        await consultar();

        estadoHttp = estado;
        retryAfterDescarga = cabecera;

        await controlador.iniciarDescarga();

        expect(solicitudes, 1);
        expect(
          controlador.errorDescarga,
          TipoErrorControladorDescarga.servidor,
        );
        expect(controlador.esperaDescargaRestante, Duration(seconds: segundos));
        expect(controlador.puedeIniciarDescarga, isFalse);
        expect(await raiz.list().isEmpty, isTrue);

        estadoHttp = 200;
        reloj += Duration(seconds: segundos - 1);

        await controlador.iniciarDescarga();

        expect(solicitudes, 1);
        expect(controlador.esperaDescargaRestante, const Duration(seconds: 1));

        reloj += const Duration(seconds: 1);

        expect(controlador.puedeIniciarDescarga, isTrue);

        await controlador.iniciarDescarga();

        expect(solicitudes, 2);
        expect(controlador.tieneArchivoVerificado, isTrue);
      });
    }

    test('Consulta manual conserva Retry-After extendido', () async {
      await consultar();

      reloj = const Duration(hours: 7);
      estadoHttp = 429;
      retryAfterDescarga = '120';

      await controlador.iniciarDescarga();

      reloj += const Duration(seconds: 30);
      await controlador.consultarManualmente();

      expect(consultas, 2);
      expect(controlador.esperaDescargaRestante, const Duration(seconds: 90));

      estadoHttp = 200;

      for (var i = 0; i < 10; i++) {
        await controlador.iniciarDescarga();
      }

      expect(solicitudes, 1);
      expect(controlador.puedeIniciarDescarga, isFalse);

      reloj += const Duration(seconds: 90);
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    test('Consulta automatica conserva Retry-After', () async {
      await consultar();

      reloj = const Duration(hours: 7);
      estadoHttp = 503;
      retryAfterDescarga = '300';

      await controlador.iniciarDescarga();

      reloj += const Duration(seconds: 60);
      await controlador.consultarAutomaticamente();

      expect(consultas, 2);
      expect(controlador.esperaDescargaRestante, const Duration(seconds: 240));

      estadoHttp = 200;
      await controlador.iniciarDescarga();

      expect(solicitudes, 1);

      reloj += const Duration(seconds: 240);
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    test('Nueva publicacion conserva Retry-After', () async {
      await consultar();

      reloj = const Duration(hours: 7);
      estadoHttp = 429;
      retryAfterDescarga = '600';

      await controlador.iniciarDescarga();

      codigoPublicacion = 3;
      reloj += const Duration(seconds: 60);
      await controlador.consultarManualmente();

      expect(controlador.resultado?.ultimaVersion?.codigo, 3);
      expect(controlador.esperaDescargaRestante, const Duration(seconds: 540));

      expect(controlador.puedeIniciarDescarga, isFalse);
      await controlador.iniciarDescarga();
      expect(solicitudes, 1);

      estadoHttp = 200;
      reloj += const Duration(seconds: 540);
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    test('Consulta fallida conserva Retry-After', () async {
      await consultar();

      reloj = const Duration(hours: 7);
      estadoHttp = 503;
      retryAfterDescarga = '300';

      await controlador.iniciarDescarga();

      reloj += const Duration(seconds: 30);
      estadoConsultaHttp = 503;
      await controlador.consultarManualmente();

      expect(controlador.esperaDescargaRestante, const Duration(seconds: 270));
      expect(controlador.esperaRestante, const Duration(seconds: 60));

      reloj += const Duration(seconds: 60);
      estadoConsultaHttp = 200;
      await controlador.consultarManualmente();

      expect(controlador.esperaDescargaRestante, const Duration(seconds: 210));
      expect(controlador.puedeIniciarDescarga, isFalse);

      estadoHttp = 200;
      reloj += const Duration(seconds: 210);
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    test('Segundo error establece nuevo Retry-After', () async {
      await consultar();

      estadoHttp = 429;
      retryAfterDescarga = '120';
      await controlador.iniciarDescarga();

      reloj += const Duration(seconds: 120);
      estadoHttp = 503;
      retryAfterDescarga = '300';
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.esperaDescargaRestante, const Duration(seconds: 300));

      reloj += const Duration(seconds: 299);
      estadoHttp = 200;
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);

      reloj += const Duration(seconds: 1);
      await controlador.iniciarDescarga();

      expect(solicitudes, 3);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    for (final estado in [401, 403, 404]) {
      test('HTTP $estado no permite reintento directo', () async {
        await consultar();

        estadoHttp = estado;
        retryAfterDescarga = '120';
        await controlador.iniciarDescarga();

        expect(solicitudes, 1);
        expect(controlador.esperaDescargaRestante, Duration.zero);
        expect(controlador.puedeIniciarDescarga, isFalse);

        reloj += const Duration(days: 2);
        estadoHttp = 200;
        await controlador.iniciarDescarga();

        expect(solicitudes, 1);
        expect(controlador.puedeIniciarDescarga, isFalse);
        expect(await raiz.list().isEmpty, isTrue);
      });
    }
  });

  group('Clasificacion exhaustiva de errores', () {
    test('Error inesperado de consulta no bloquea el controlador', () async {
      falloConsulta = StateError('INFORMACION_INTERNA_PRIVADA');

      await controlador.consultarManualmente();

      expect(consultas, 1);
      expect(controlador.estado, EstadoControladorActualizaciones.error);
      expect(controlador.consultando, isFalse);
      expect(controlador.resultado, isNull);
      expect(controlador.permiteDescarga, isFalse);
      expect(controlador.errorHttp, isNull);
      expect(controlador.esperaRestante, const Duration(seconds: 60));

      falloConsulta = null;
      reloj += const Duration(seconds: 59);

      await controlador.consultarManualmente();

      expect(consultas, 1);

      reloj += const Duration(seconds: 1);

      await consultar();

      expect(consultas, 2);
      expect(controlador.puedeIniciarDescarga, isTrue);
    });

    for (final tipo in TipoErrorIntegridadApk.values) {
      test('Clasifica integridad: ${tipo.name}', () async {
        await consultar();

        falloIntegridad = IntegridadApkException(tipo);

        await controlador.iniciarDescarga();

        expect(solicitudes, 1);
        expect(controlador.descargaActiva, isFalse);
        expect(descarga.activa, isFalse);
        expect(descarga.pendiente, isNull);
        expect(controlador.tieneArchivoVerificado, isFalse);
        expect(controlador.progresoDescarga, isNull);
        expect(await raiz.list().isEmpty, isTrue);

        if (tipo == TipoErrorIntegridadApk.cancelada) {
          expect(
            controlador.estadoDescarga,
            EstadoControladorDescarga.cancelada,
          );
          expect(controlador.errorDescarga, isNull);
          expect(controlador.puedeIniciarDescarga, isTrue);

          falloIntegridad = null;

          await controlador.iniciarDescarga();

          expect(solicitudes, 2);
          expect(controlador.tieneArchivoVerificado, isTrue);
        } else {
          expect(controlador.estadoDescarga, EstadoControladorDescarga.error);
          expect(
            controlador.errorDescarga,
            TipoErrorControladorDescarga.integridad,
          );
          expect(controlador.puedeIniciarDescarga, isFalse);

          reloj += const Duration(days: 2);

          await controlador.iniciarDescarga();

          expect(solicitudes, 1);
          expect(controlador.puedeIniciarDescarga, isFalse);

          falloIntegridad = null;

          await consultar();
          await controlador.iniciarDescarga();

          expect(solicitudes, 2);
          expect(controlador.tieneArchivoVerificado, isTrue);
        }
      });
    }

    test('Cancelacion de transferencia no se presenta como error', () async {
      await consultar();

      falloTransferencia = const TransferenciaApkException(
        TipoErrorTransferenciaApk.cancelada,
      );

      await controlador.iniciarDescarga();

      expect(controlador.estadoDescarga, EstadoControladorDescarga.cancelada);
      expect(controlador.errorDescarga, isNull);
      expect(controlador.tieneArchivoVerificado, isFalse);
      expect(controlador.puedeIniciarDescarga, isTrue);
      expect(await raiz.list().isEmpty, isTrue);

      falloTransferencia = null;

      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });

    test('Error inesperado de descarga permanece bloqueado', () async {
      await consultar();

      falloTransferencia = StateError('RUTA_INTERNA_PRIVADA');

      await controlador.iniciarDescarga();

      expect(controlador.estadoDescarga, EstadoControladorDescarga.error);
      expect(
        controlador.errorDescarga,
        TipoErrorControladorDescarga.inesperado,
      );
      expect(controlador.descargaActiva, isFalse);
      expect(descarga.activa, isFalse);
      expect(controlador.tieneArchivoVerificado, isFalse);
      expect(controlador.puedeIniciarDescarga, isFalse);
      expect(controlador.progresoDescarga, isNull);
      expect(await raiz.list().isEmpty, isTrue);

      reloj += const Duration(days: 2);

      await controlador.iniciarDescarga();

      expect(solicitudes, 1);

      falloTransferencia = null;

      await consultar();
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);
    });
  });

  test(
    'Fallo simultaneo bloquea reintento directo y conserva archivos',
    () async {
      await consultar();

      falloIntegridad = const IntegridadApkException(
        TipoErrorIntegridadApk.huellaIncorrecta,
      );

      File? protegido;

      void observador() {
        if (controlador.estadoDescarga !=
                EstadoControladorDescarga.verificando ||
            protegido != null) {
          return;
        }

        final directorio = raiz.listSync().whereType<Directory>().single;

        protegido = File(
          '${directorio.path}${Platform.pathSeparator}protegido.txt',
        );

        protegido!.writeAsStringSync('Conservar');
      }

      controlador.addListener(observador);

      try {
        await controlador.iniciarDescarga();
      } finally {
        controlador.removeListener(observador);
      }

      expect(controlador.estadoDescarga, EstadoControladorDescarga.error);

      expect(controlador.errorDescarga, TipoErrorControladorDescarga.limpieza);

      expect(controlador.descargaActiva, isFalse);
      expect(descarga.activa, isFalse);
      expect(descarga.pendiente, isNull);
      expect(controlador.tieneArchivoVerificado, isFalse);
      expect(controlador.puedeIniciarDescarga, isFalse);
      expect(controlador.progresoDescarga, isNull);
      expect(protegido!.readAsStringSync(), 'Conservar');

      reloj += const Duration(days: 2);

      await controlador.iniciarDescarga();

      expect(solicitudes, 1);
      expect(controlador.puedeIniciarDescarga, isFalse);
      expect(protegido!.readAsStringSync(), 'Conservar');

      // Retirar exclusivamente el archivo creado por esta prueba.
      await protegido!.delete();

      expect(await controlador.recuperarDescargasHuerfanas(), 1);

      falloIntegridad = null;

      await consultar();
      await controlador.iniciarDescarga();

      expect(solicitudes, 2);
      expect(controlador.tieneArchivoVerificado, isTrue);

      await controlador.descartarDescarga();

      expect(await raiz.list().isEmpty, isTrue);
    },
  );

  test('HTTP 503 y limpieza fallida conservan plazo de servidor', () async {
    await consultar();

    estadoHttp = 503;
    retryAfterDescarga = '300';

    File? protegido;

    void observador() {
      if (controlador.estadoDescarga != EstadoControladorDescarga.descargando ||
          protegido != null) {
        return;
      }

      final directorio = raiz.listSync().whereType<Directory>().single;

      protegido = File(
        '${directorio.path}${Platform.pathSeparator}protegido.txt',
      );

      protegido!.writeAsStringSync('Conservar');
    }

    controlador.addListener(observador);

    try {
      await controlador.iniciarDescarga();
    } finally {
      controlador.removeListener(observador);
    }

    expect(controlador.errorDescarga, TipoErrorControladorDescarga.limpieza);

    expect(controlador.esperaDescargaRestante, const Duration(seconds: 300));

    expect(controlador.puedeIniciarDescarga, isFalse);
    expect(controlador.descargaActiva, isFalse);
    expect(controlador.tieneArchivoVerificado, isFalse);
    expect(protegido!.readAsStringSync(), 'Conservar');

    await protegido!.delete();

    expect(await controlador.recuperarDescargasHuerfanas(), 1);

    reloj += const Duration(seconds: 30);

    await consultar();

    expect(controlador.esperaDescargaRestante, const Duration(seconds: 270));

    estadoHttp = 200;

    await controlador.iniciarDescarga();

    expect(solicitudes, 1);

    reloj += const Duration(seconds: 270);

    await controlador.iniciarDescarga();

    expect(solicitudes, 2);
    expect(controlador.tieneArchivoVerificado, isTrue);

    await controlador.descartarDescarga();
  });
}
