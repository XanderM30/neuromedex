import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/models/progreso_descarga_apk.dart';
import 'package:neuromedex/services/actualizaciones_service.dart';
import 'package:neuromedex/services/descarga_apk_service.dart';
import 'package:neuromedex/services/descarga_verificada_apk_service.dart';
import 'package:neuromedex/services/integridad_apk_service.dart';
import 'package:neuromedex/services/limpieza_apk_service.dart';
import 'package:neuromedex/services/transferencia_apk_service.dart';
import 'package:neuromedex/services/version_instalada_service.dart';
import 'package:neuromedex/widgets/panel_descarga_apk.dart';

class DescargaConfidencialidadPrueba extends DescargaVerificadaApkService {
  final Object fallo;

  int solicitudes = 0;

  DescargaConfidencialidadPrueba(this.fallo);

  @override
  Future<ArchivoApkConIntegridad> descargar({
    required Uri url,
    required int tamanoEsperado,
    required String sha256Esperado,
    void Function(ProgresoDescargaApk)? alProgreso,
    void Function()? alVerificar,
  }) async {
    solicitudes++;
    throw fallo;
  }
}

http.Response publicacionPrueba() {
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
        'version_codigo': 2,
        'version_minima': 1,
        'identificador_paquete': paqueteAndroidOficial,
        'url_descarga': 'https://descargas.neuromedx.site/android/prueba.apk',
        'tamano_bytes': 3,
        'sha256': 'a' * 64,
        'certificado_sha256': certificadoAndroidOficial,
        'notas_version': 'Actualizacion de prueba.',
        'fecha_publicacion': '2026-12-03T12:00:00Z',
      },
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  const marcadores = [
    'TOKEN_PRIVADO_FICTICIO',
    'PASSWORD_FICTICIO',
    'RUTA_PRIVADA_FICTICIA',
    'SQL_INTERNO_FICTICIO',
    'StateError',
    'FileSystemException',
    'FormatException',
    'TransferenciaApkException',
    'IntegridadApkException',
    'LimpiezaApkException',
    'DescargaApkException',
  ];

  const claveInicio = ValueKey('iniciar_descarga_apk');

  late ActualizacionesController controlador;
  late DescargaConfidencialidadPrueba descarga;
  late Duration reloj;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    reloj = Duration.zero;
  });

  Future<void> preparar(WidgetTester tester, Object fallo) async {
    descarga = DescargaConfidencialidadPrueba(fallo);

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
        crearCliente: () => MockClient((_) async => publicacionPrueba()),
      ),
    );

    addTearDown(controlador.dispose);

    await controlador.consultarManualmente();

    expect(controlador.puedeIniciarDescarga, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: controlador,
              builder: (_, _) =>
                  PanelDescargaApk(controlador: controlador, habilitado: true),
            ),
          ),
        ),
      ),
    );

    await controlador.iniciarDescarga();
    await tester.pump();

    expect(descarga.solicitudes, 1);
    expect(controlador.descargaActiva, isFalse);
    expect(controlador.tieneArchivoVerificado, isFalse);
  }

  void comprobarConfidencialidad(WidgetTester tester) {
    final textos = tester
        .widgetList<Text>(find.byType(Text))
        .map((texto) => texto.data ?? texto.textSpan?.toPlainText() ?? '')
        .join('\n');

    for (final marcador in marcadores) {
      expect(textos, isNot(contains(marcador)));
    }

    expect(tester.takeException(), isNull);
  }

  final erroresPrivados = <Object>[
    StateError('TOKEN_PRIVADO_FICTICIO'),
    Exception('PASSWORD_FICTICIO'),
    const FileSystemException('Error de escritura', 'RUTA_PRIVADA_FICTICIA'),
    const FormatException('SQL_INTERNO_FICTICIO'),
  ];

  for (var i = 0; i < erroresPrivados.length; i++) {
    testWidgets('Excepcion privada $i no se muestra en interfaz', (
      tester,
    ) async {
      await preparar(tester, erroresPrivados[i]);

      expect(
        controlador.errorDescarga,
        TipoErrorControladorDescarga.inesperado,
      );

      expect(
        find.text(
          'Ocurri\u00f3 un error inesperado durante la operaci\u00f3n.',
        ),
        findsOneWidget,
      );

      expect(
        tester.widget<FilledButton>(find.byKey(claveInicio)).onPressed,
        isNull,
      );

      comprobarConfidencialidad(tester);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  final cancelaciones = <Object>[
    const DescargaApkException(TipoErrorDescargaApk.cancelada),
    const TransferenciaApkException(TipoErrorTransferenciaApk.cancelada),
    const IntegridadApkException(TipoErrorIntegridadApk.cancelada),
  ];

  for (var i = 0; i < cancelaciones.length; i++) {
    testWidgets('Cancelacion tipificada $i tiene mensaje correcto', (
      tester,
    ) async {
      await preparar(tester, cancelaciones[i]);

      expect(controlador.estadoDescarga, EstadoControladorDescarga.cancelada);

      expect(controlador.errorDescarga, isNull);
      expect(find.text('Descarga cancelada'), findsOneWidget);

      expect(find.text('No fue posible completar la descarga'), findsNothing);

      expect(
        tester.widget<FilledButton>(find.byKey(claveInicio)).onPressed,
        isNotNull,
      );

      comprobarConfidencialidad(tester);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  final terminales = <(Object, TipoErrorControladorDescarga)>[
    (
      const IntegridadApkException(TipoErrorIntegridadApk.huellaIncorrecta),
      TipoErrorControladorDescarga.integridad,
    ),
    (const LimpiezaApkException(), TipoErrorControladorDescarga.limpieza),
    (
      const DescargaApkException(TipoErrorDescargaApk.escritura),
      TipoErrorControladorDescarga.escritura,
    ),
    (
      const TransferenciaApkException(
        TipoErrorTransferenciaApk.contenidoInvalido,
      ),
      TipoErrorControladorDescarga.transferencia,
    ),
    (
      const TransferenciaApkException(
        TipoErrorTransferenciaApk.respuestaHttp,
        codigoHttp: 403,
      ),
      TipoErrorControladorDescarga.servidor,
    ),
  ];

  for (var i = 0; i < terminales.length; i++) {
    final (fallo, tipo) = terminales[i];

    testWidgets('Error terminal $i conserva bloqueo visual', (tester) async {
      await preparar(tester, fallo);

      expect(controlador.errorDescarga, tipo);

      expect(
        find.text('Consulta nuevamente las actualizaciones.'),
        findsOneWidget,
      );

      expect(
        tester.widget<FilledButton>(find.byKey(claveInicio)).onPressed,
        isNull,
      );

      reloj += const Duration(days: 2);

      await controlador.iniciarDescarga();
      await tester.pump();

      expect(descarga.solicitudes, 1);
      expect(controlador.puedeIniciarDescarga, isFalse);

      comprobarConfidencialidad(tester);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final estado in [429, 503]) {
    testWidgets('HTTP $estado presenta espera sin detalles internos', (
      tester,
    ) async {
      await preparar(
        tester,
        TransferenciaApkException(
          TipoErrorTransferenciaApk.respuestaHttp,
          codigoHttp: estado,
          reintentarDespues: const Duration(seconds: 120),
        ),
      );

      expect(controlador.errorDescarga, TipoErrorControladorDescarga.servidor);

      expect(
        find.text('El servidor no pudo proporcionar el archivo.'),
        findsOneWidget,
      );

      expect(
        find.text('Podr\u00e1s reintentar la descarga en 120 s.'),
        findsOneWidget,
      );

      expect(
        tester.widget<FilledButton>(find.byKey(claveInicio)).onPressed,
        isNull,
      );

      reloj += const Duration(seconds: 119);

      await controlador.iniciarDescarga();

      expect(descarga.solicitudes, 1);

      comprobarConfidencialidad(tester);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
