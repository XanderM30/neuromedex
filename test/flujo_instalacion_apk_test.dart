import 'dart:async';
import 'package:flutter/services.dart';
import 'package:neuromedex/services/instalacion_apk_service.dart';
import 'package:neuromedex/services/verificacion_apk_service.dart';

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

const rutaAndroidPrueba =
    '/data/user/0/com.example.neuromedex/cache/'
    'neuromedx_apk_prueba/descarga.part';

class VerificadorPrueba extends VerificacionApkService {
  VerificadorPrueba({
    required Future<Object?> Function(Map<String, Object>) verificar,
  }) : super(esAndroid: () => true, verificarNativo: verificar);

  String? rutaRecibida;

  @override
  Future<IdentidadApkVerificada> verificar({
    required String ruta,
    required int versionEsperada,
    required int tamanoEsperado,
  }) {
    rutaRecibida = ruta;

    return super.verificar(
      ruta: rutaAndroidPrueba,
      versionEsperada: versionEsperada,
      tamanoEsperado: tamanoEsperado,
    );
  }
}

class InstaladorPrueba extends InstalacionApkService {
  InstaladorPrueba({required Future<Object?> Function(String, Object?) invocar})
    : super(esAndroid: () => true, invocarNativo: invocar);

  String? rutaRecibida;

  @override
  Future<EstadoInstalacionApk> instalar({
    required String ruta,
    required int versionCodigo,
    required int tamanoBytes,
    required String sha256,
  }) {
    rutaRecibida = ruta;

    return super.instalar(
      ruta: rutaAndroidPrueba,
      versionCodigo: versionCodigo,
      tamanoBytes: tamanoBytes,
      sha256: sha256,
    );
  }
}

void main() {
  late List<String> llamadas;
  late bool permiso;
  late bool sesionActiva;
  late String? errorFirma;
  late String? errorInstalador;
  late Map<String, Object>? argumentosInstalacion;
  late Completer<Object?>? esperaInstalacion;
  late VerificadorPrueba verificador;
  late InstaladorPrueba instalador;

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

    llamadas = [];
    permiso = true;
    sesionActiva = false;
    errorFirma = null;
    errorInstalador = null;
    argumentosInstalacion = null;
    esperaInstalacion = null;

    verificador = VerificadorPrueba(
      verificar: (argumentos) async {
        llamadas.add('verificar');

        if (errorFirma != null) {
          throw PlatformException(code: errorFirma!);
        }

        return {
          'paquete': paqueteAndroidOficial,
          'certificado_sha256': certificadoAndroidOficial,
          'version_codigo': argumentos['version_codigo'],
          'version_instalada': 1,
          'tamano_bytes': argumentos['tamano_bytes'],
        };
      },
    );

    instalador = InstaladorPrueba(
      invocar: (metodo, argumentos) async {
        llamadas.add(metodo);

        switch (metodo) {
          case 'recuperarEstado':
            return {
              'estado': sesionActiva
                  ? 'PENDIENTE_CONFIRMACION'
                  : 'SIN_OPERACION',
              'sesion_id': sesionActiva ? 15 : -1,
              'version_esperada': sesionActiva ? 2 : 0,
              'version_instalada': 1,
              'puede_reintentar': !sesionActiva,
            };

          case 'consultarPermiso':
            return permiso;

          case 'solicitarPermiso':
            return 'CONFIGURACION_ABIERTA';

          case 'instalar':
            argumentosInstalacion = Map<String, Object>.from(argumentos as Map);

            if (errorInstalador != null) {
              throw PlatformException(code: errorInstalador!);
            }

            if (esperaInstalacion != null) {
              return esperaInstalacion!.future;
            }

            return {
              'estado': 'SOLICITUD_ENVIADA',
              'sesion_id': 15,
              'version_codigo': 2,
            };

          default:
            throw PlatformException(code: 'METODO_NO_ESPERADO');
        }
      },
    );

    controlador = ActualizacionesController(
      instalacionService: instalador,
      verificacionService: verificador,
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

  Future<void> prepararApk() async {
    await consultar();
    await controlador.iniciarDescarga();

    expect(controlador.tieneArchivoVerificado, isTrue);
    expect(controlador.puedeInstalar, isTrue);

    expect(consultas, 1);
    expect(solicitudes, 1);

    llamadas.clear();
  }

  test('FINS-01: no instala sin archivo descargado', () async {
    await controlador.instalarActualizacion();

    expect(llamadas, isEmpty);
    expect(controlador.puedeInstalar, isFalse);
  });

  test('FINS-02: verifica identidad antes de instalar', () async {
    await prepararApk();

    final ruta = descarga.pendiente!.ruta;

    await controlador.instalarActualizacion();

    expect(llamadas, [
      'recuperarEstado',
      'verificar',
      'consultarPermiso',
      'instalar',
    ]);

    expect(verificador.rutaRecibida, ruta);
    expect(instalador.rutaRecibida, ruta);

    expect(argumentosInstalacion, {
      'ruta': rutaAndroidPrueba,
      'version_codigo': 2,
      'tamano_bytes': 3,
      'sha256': hashAbc,
    });

    expect(controlador.errorInstalacion, isNull);
    expect(controlador.instalacionActiva, isTrue);
    expect(controlador.puedeInstalar, isFalse);
    expect(controlador.puedeDescartarDescarga, isFalse);
  });

  test('FINS-03: permiso denegado no instala', () async {
    await prepararApk();

    permiso = false;

    await controlador.instalarActualizacion();

    expect(llamadas, [
      'recuperarEstado',
      'verificar',
      'consultarPermiso',
      'solicitarPermiso',
    ]);

    expect(argumentosInstalacion, isNull);
    expect(controlador.tieneArchivoVerificado, isTrue);
    expect(controlador.puedeInstalar, isTrue);
  });

  test('FINS-04: permiso concedido permite nuevo intento', () async {
    await prepararApk();

    permiso = false;

    await controlador.instalarActualizacion();

    permiso = true;
    llamadas.clear();

    await controlador.instalarActualizacion();

    expect(llamadas, [
      'recuperarEstado',
      'verificar',
      'consultarPermiso',
      'instalar',
    ]);

    expect(controlador.errorInstalacion, isNull);
    expect(controlador.instalacionActiva, isTrue);
  });

  test('FINS-05: certificado incorrecto impide instalar', () async {
    await prepararApk();

    errorFirma = 'CERTIFICADO_INCORRECTO';

    await controlador.instalarActualizacion();

    expect(llamadas, ['recuperarEstado', 'verificar']);

    expect(controlador.errorInstalacion, 'VERIFICACION_certificadoIncorrecto');

    expect(argumentosInstalacion, isNull);
  });

  test('FINS-06: sesion previa impide otra instalacion', () async {
    await prepararApk();

    sesionActiva = true;

    await controlador.instalarActualizacion();

    expect(llamadas, ['recuperarEstado']);

    expect(controlador.errorInstalacion, 'INSTALACION_EN_CURSO');

    expect(controlador.instalacionActiva, isTrue);
    expect(controlador.puedeInstalar, isFalse);
  });

  test('FINS-07: error nativo bloquea nuevos intentos', () async {
    await prepararApk();

    errorInstalador = 'RESULTADO_INCIERTO';

    await controlador.instalarActualizacion();

    expect(controlador.errorInstalacion, 'RESULTADO_INCIERTO');

    expect(controlador.instalacionActiva, isTrue);
    expect(controlador.puedeInstalar, isFalse);
    expect(controlador.puedeDescartarDescarga, isFalse);

    final cantidad = llamadas.length;

    await controlador.instalarActualizacion();

    expect(llamadas.length, cantidad);
  });

  test('FINS-08: bloquea instalaciones simultaneas', () async {
    await prepararApk();

    final pendiente = Completer<Object?>();

    esperaInstalacion = pendiente;

    final primera = controlador.instalarActualizacion();

    try {
      await controlador.instalarActualizacion();

      expect(controlador.puedeInstalar, isFalse);
      expect(controlador.puedeDescartarDescarga, isFalse);
    } finally {
      pendiente.complete({
        'estado': 'SOLICITUD_ENVIADA',
        'sesion_id': 15,
        'version_codigo': 2,
      });

      await primera;
    }

    expect(llamadas.where((metodo) => metodo == 'instalar').length, 1);
  });
}
