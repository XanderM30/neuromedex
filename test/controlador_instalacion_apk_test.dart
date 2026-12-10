import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/services/instalacion_apk_service.dart';
import 'package:neuromedex/widgets/panel_descarga_apk.dart';

class EntornoInstalacion {
  late ActualizacionesController controlador;

  String estado = 'PENDIENTE_CONFIRMACION';
  int sesion = 15;
  int version = 3;
  bool reintentar = false;

  int confirmaciones = 0;
  int cancelaciones = 0;
  int recuperaciones = 0;

  String? errorConfirmacion;
  String? errorCancelacion;
  String? errorRecuperacion;

  Completer<Object?>? confirmacionPendiente;

  Map<String, Object> respuesta() => {
    'estado': estado,
    'sesion_id': sesion,
    'version_esperada': version,
    'version_instalada': 2,
    'puede_reintentar': reintentar,
  };

  EntornoInstalacion() {
    controlador = ActualizacionesController(
      instalacionService: InstalacionApkService(
        esAndroid: () => true,
        invocarNativo: (metodo, argumentos) async {
          switch (metodo) {
            case 'recuperarEstado':
              recuperaciones++;

              if (errorRecuperacion != null) {
                throw PlatformException(code: errorRecuperacion!);
              }

              return respuesta();

            case 'confirmarInstalacion':
              confirmaciones++;

              if (errorConfirmacion != null) {
                throw PlatformException(code: errorConfirmacion!);
              }

              if (confirmacionPendiente != null) {
                return confirmacionPendiente!.future;
              }

              return 'CONFIRMACION_SOLICITADA';

            case 'cancelarInstalacion':
              cancelaciones++;

              if (errorCancelacion != null) {
                throw PlatformException(code: errorCancelacion!);
              }

              estado = 'INSTALACION_CANCELADA';
              reintentar = true;

              return respuesta();

            default:
              throw PlatformException(code: 'METODO_NO_ESPERADO');
          }
        },
      ),
    );
  }
}

void main() {
  late EntornoInstalacion entorno;
  late ActualizacionesController controlador;

  const claveConfirmar = ValueKey('confirmar_instalacion_apk');

  const claveCancelar = ValueKey('cancelar_instalacion_apk');

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;

    entorno = EntornoInstalacion();
    controlador = entorno.controlador;
  });

  tearDown(() {
    controlador.dispose();
  });

  Future<void> mostrar(WidgetTester tester, {bool habilitado = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: controlador,
              builder: (context, child) {
                return PanelDescargaApk(
                  controlador: controlador,
                  habilitado: habilitado,
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.pump();
  }

  Future<void> pulsar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  group('Controlador de instalacion', () {
    test('CINS-01: recupera confirmacion pendiente', () async {
      await controlador.recuperarInstalacion();

      expect(controlador.instalacionActiva, isTrue);
      expect(controlador.puedeConfirmarInstalacion, isTrue);
      expect(controlador.puedeCancelarInstalacion, isTrue);
      expect(controlador.puedeInstalar, isFalse);
      expect(controlador.puedeDescartarDescarga, isFalse);
    });

    test('CINS-02: solicita confirmacion', () async {
      await controlador.recuperarInstalacion();
      await controlador.confirmarInstalacion();

      expect(entorno.confirmaciones, 1);
      expect(controlador.errorInstalacion, isNull);
      expect(controlador.instalacionActiva, isTrue);
    });

    test('CINS-03: bloquea confirmaciones simultaneas', () async {
      await controlador.recuperarInstalacion();

      final pendiente = Completer<Object?>();

      entorno.confirmacionPendiente = pendiente;

      final primera = controlador.confirmarInstalacion();

      try {
        expect(controlador.puedeConfirmarInstalacion, isFalse);
        expect(controlador.puedeCancelarInstalacion, isFalse);

        await controlador.confirmarInstalacion();
        await controlador.cancelarInstalacion();

        expect(entorno.confirmaciones, 1);
        expect(entorno.cancelaciones, 0);
      } finally {
        pendiente.complete('CONFIRMACION_SOLICITADA');
        await primera;
      }
    });

    test('CINS-04: conserva error de confirmacion', () async {
      await controlador.recuperarInstalacion();

      entorno.errorConfirmacion = 'CONFIRMACION_YA_SOLICITADA';

      await controlador.confirmarInstalacion();

      expect(controlador.errorInstalacion, 'CONFIRMACION_YA_SOLICITADA');

      expect(controlador.instalacionActiva, isTrue);
      expect(controlador.puedeInstalar, isFalse);
    });

    test('CINS-05: recupera cancelacion confirmada', () async {
      await controlador.recuperarInstalacion();
      await controlador.cancelarInstalacion();

      expect(entorno.cancelaciones, 1);
      expect(controlador.instalacionActiva, isFalse);
      expect(controlador.puedeConfirmarInstalacion, isFalse);
      expect(controlador.puedeCancelarInstalacion, isFalse);
      expect(controlador.errorInstalacion, isNull);
    });

    test('CINS-06: cancelacion incierta bloquea instalacion', () async {
      await controlador.recuperarInstalacion();

      entorno.errorCancelacion = 'CANCELACION_NO_CONFIRMADA';

      await controlador.cancelarInstalacion();

      expect(controlador.instalacionActiva, isTrue);
      expect(controlador.puedeInstalar, isFalse);

      expect(controlador.errorInstalacion, 'CANCELACION_NO_CONFIRMADA');
    });

    test('CINS-07: recuperacion fallida bloquea operaciones', () async {
      entorno.errorRecuperacion = 'VERIFICACION_NO_DISPONIBLE';

      await controlador.recuperarInstalacion();

      expect(controlador.instalacionActiva, isTrue);
      expect(controlador.puedeInstalar, isFalse);
      expect(controlador.puedeIniciarDescarga, isFalse);
      expect(controlador.puedeConfirmarInstalacion, isFalse);
    });

    test('CINS-08: recupera version instalada', () async {
      entorno.estado = 'VERSION_INSTALADA_CONFIRMADA';
      entorno.reintentar = true;

      await controlador.recuperarInstalacion();

      expect(controlador.instalacionActiva, isFalse);
      expect(controlador.puedeCancelarInstalacion, isFalse);
      expect(controlador.puedeConfirmarInstalacion, isFalse);

      expect(
        controlador.mensajeInstalacion,
        'Actualizacion instalada y verificada.',
      );
    });
  });

  group('Interfaz de instalacion', () {
    testWidgets('VINS-01: muestra confirmacion pendiente', (tester) async {
      await controlador.recuperarInstalacion();
      await mostrar(tester);

      expect(find.byKey(claveConfirmar), findsOneWidget);

      await pulsar(tester, find.byKey(claveConfirmar));

      expect(entorno.confirmaciones, 1);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('VINS-02: rechazar cancelacion conserva sesion', (
      tester,
    ) async {
      await controlador.recuperarInstalacion();
      await mostrar(tester);

      await pulsar(tester, find.byKey(claveCancelar));

      expect(find.byType(AlertDialog), findsOneWidget);

      await pulsar(
        tester,
        find.widgetWithText(TextButton, 'Continuar instalacion'),
      );

      expect(entorno.cancelaciones, 0);
      expect(controlador.instalacionActiva, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('VINS-03: aceptar cancelacion invoca servicio', (tester) async {
      await controlador.recuperarInstalacion();
      await mostrar(tester);

      await pulsar(tester, find.byKey(claveCancelar));

      await pulsar(
        tester,
        find.widgetWithText(FilledButton, 'Cancelar instalacion'),
      );

      expect(entorno.cancelaciones, 1);
      expect(controlador.instalacionActiva, isFalse);
      expect(find.byKey(claveCancelar), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('VINS-04: interfaz deshabilitada bloquea botones', (
      tester,
    ) async {
      await controlador.recuperarInstalacion();
      await mostrar(tester, habilitado: false);

      final confirmar = tester.widget<FilledButton>(find.byKey(claveConfirmar));

      final cancelar = tester.widget<OutlinedButton>(find.byKey(claveCancelar));

      expect(confirmar.onPressed, isNull);
      expect(cancelar.onPressed, isNull);
      expect(entorno.confirmaciones, 0);
      expect(entorno.cancelaciones, 0);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
