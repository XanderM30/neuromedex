import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/screens/actualizaciones_screen.dart';
import 'package:neuromedex/widgets/ciclo_vida_actualizaciones.dart';

class ControladorVisual extends ActualizacionesController {
  EstadoControladorActualizaciones estadoSimulado =
      EstadoControladorActualizaciones.inicial;

  ActualizacionAplicacion? resultadoSimulado;

  int consultasManuales = 0;

  Duration esperaSimulada = Duration.zero;

  @override
  EstadoControladorActualizaciones get estado => estadoSimulado;

  @override
  ActualizacionAplicacion? get resultado => resultadoSimulado;

  @override
  bool get consultando =>
      estadoSimulado == EstadoControladorActualizaciones.consultando;

  @override
  bool get permiteDescarga => resultadoSimulado?.permiteDescarga ?? false;

  @override
  bool get puedeConsultarManualmente =>
      !consultando && esperaSimulada == Duration.zero;

  @override
  Duration get esperaRestante => esperaSimulada;

  @override
  Future<void> consultarManualmente() async {
    consultasManuales++;
  }

  void cambiarEstado(EstadoControladorActualizaciones nuevo) {
    estadoSimulado = nuevo;
    notifyListeners();
  }
}

ActualizacionAplicacion crearPublicacion({bool obligatoria = false}) {
  return ActualizacionAplicacion.fromJson(
    {
      'plataforma': 'android',
      'canal': 'beta',
      'estado': obligatoria
          ? 'actualizacion_requerida'
          : 'actualizacion_disponible',
      'version_instalada': 5,
      'actualizacion_disponible': true,
      'actualizacion_obligatoria': obligatoria,
      'ultima_version': {
        'plataforma': 'android',
        'canal': 'beta',
        'version_nombre': '1.1.0',
        'version_codigo': 10,
        'version_minima': obligatoria ? 6 : 5,
        'identificador_paquete': paqueteAndroidOficial,
        'url_descarga':
            'https://descargas.neuromedx.site/android/neuromedx-10.apk',
        'tamano_bytes': 104857600,
        'sha256': List.filled(64, 'a').join(),
        'certificado_sha256': certificadoAndroidOficial,
        'notas_version': 'Mejoras de seguridad.',
        'fecha_publicacion': '2026-12-07T12:00:00Z',
      },
    },
    codigoInstalado: 5,
    canalSolicitado: 'beta',
  );
}

void main() {
  late ControladorVisual controlador;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    controlador = ControladorVisual();
  });

  tearDown(() {
    controlador.dispose();
  });

  Future<void> mostrar(WidgetTester tester) async {
    await tester.pumpWidget(
      AmbitoActualizaciones(
        controlador: controlador,
        child: const MaterialApp(home: ActualizacionesScreen()),
      ),
    );

    await tester.pump();

    // Desmonta la pantalla y cancela su temporizador
    // antes de finalizar cada prueba.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  Future<void> mostrarConfiguracion(
    WidgetTester tester, {
    required bool habilitado,
  }) async {
    await tester.pumpWidget(
      AmbitoActualizaciones(
        controlador: controlador,
        habilitado: habilitado,
        child: const MaterialApp(home: ActualizacionesScreen()),
      ),
    );

    await tester.pump();
  }

  testWidgets('Configuracion efectiva habilita consulta manual', (
    tester,
  ) async {
    await mostrarConfiguracion(tester, habilitado: true);

    final buscador = find.widgetWithText(
      OutlinedButton,
      'Buscar actualizaciones',
    );

    expect(tester.widget<OutlinedButton>(buscador).onPressed, isNotNull);

    await tester.ensureVisible(buscador);
    await tester.tap(buscador);
    await tester.pump();

    expect(controlador.consultasManuales, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Cambio de configuracion actualiza boton', (tester) async {
    await mostrarConfiguracion(tester, habilitado: false);

    final buscador = find.widgetWithText(
      OutlinedButton,
      'Buscar actualizaciones',
    );

    expect(tester.widget<OutlinedButton>(buscador).onPressed, isNull);

    await mostrarConfiguracion(tester, habilitado: true);

    expect(tester.widget<OutlinedButton>(buscador).onPressed, isNotNull);

    await mostrarConfiguracion(tester, habilitado: false);

    expect(tester.widget<OutlinedButton>(buscador).onPressed, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Cuenta regresiva se actualiza y finaliza', (tester) async {
    controlador.esperaSimulada = const Duration(seconds: 2);

    await mostrarConfiguracion(tester, habilitado: true);

    expect(
      find.text('Podr\u00e1s consultar nuevamente en 2 s.'),
      findsOneWidget,
    );

    controlador.esperaSimulada = const Duration(seconds: 1);

    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('Podr\u00e1s consultar nuevamente en 1 s.'),
      findsOneWidget,
    );

    controlador.esperaSimulada = Duration.zero;

    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Podr\u00e1s consultar nuevamente en 1 s.'), findsNothing);

    final buscador = find.widgetWithText(
      OutlinedButton,
      'Buscar actualizaciones',
    );

    expect(tester.widget<OutlinedButton>(buscador).onPressed, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Deshabilitar cancela cuenta regresiva', (tester) async {
    controlador.esperaSimulada = const Duration(seconds: 30);

    await mostrarConfiguracion(tester, habilitado: true);

    expect(
      find.text('Podr\u00e1s consultar nuevamente en 30 s.'),
      findsOneWidget,
    );

    await mostrarConfiguracion(tester, habilitado: false);

    expect(
      find.text('Podr\u00e1s consultar nuevamente en 30 s.'),
      findsNothing,
    );

    await tester.pump(const Duration(seconds: 5));

    expect(controlador.consultasManuales, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  final estados = {
    EstadoControladorActualizaciones.inicial:
        'Consulta si existe una nueva versi\u00f3n.',
    EstadoControladorActualizaciones.consultando: 'Buscando actualizaciones',
    EstadoControladorActualizaciones.sinPublicaciones: 'Sin publicaciones',
    EstadoControladorActualizaciones.actualizado: 'Est\u00e1s al d\u00eda',
    EstadoControladorActualizaciones.disponible:
        'Nueva versi\u00f3n disponible',
    EstadoControladorActualizaciones.requerida: 'Actualizaci\u00f3n requerida',
    EstadoControladorActualizaciones.versionSuperior: 'Versi\u00f3n superior',
    EstadoControladorActualizaciones.noCompatible: 'Plataforma no compatible',
    EstadoControladorActualizaciones.error: 'No fue posible consultar',
  };

  for (final entrada in estados.entries) {
    testWidgets('Estado visual: ${entrada.key.name}', (tester) async {
      controlador.estadoSimulado = entrada.key;

      await mostrar(tester);

      expect(find.text(entrada.value), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Identidad de NeuroMedX Connect', (tester) async {
    await mostrar(tester);

    expect(find.text('NeuroMedX Connect'), findsOneWidget);
  });

  testWidgets('Indicador de consulta activa', (tester) async {
    controlador.estadoSimulado = EstadoControladorActualizaciones.consultando;

    await mostrar(tester);

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Sin publicacion no aparece descarga', (tester) async {
    controlador.estadoSimulado =
        EstadoControladorActualizaciones.sinPublicaciones;

    await mostrar(tester);

    expect(find.text('Descargar actualizaci\u00f3n'), findsNothing);
  });

  testWidgets('Nueva version muestra informacion real', (tester) async {
    controlador.estadoSimulado = EstadoControladorActualizaciones.disponible;

    controlador.resultadoSimulado = crearPublicacion();

    await mostrar(tester);

    expect(find.text('1.1.0'), findsOneWidget);
    expect(find.text('100.00 MiB'), findsOneWidget);

    expect(find.text('Mejoras de seguridad.'), findsOneWidget);
  });

  testWidgets('Descarga permanece deshabilitada', (tester) async {
    controlador.estadoSimulado = EstadoControladorActualizaciones.disponible;

    controlador.resultadoSimulado = crearPublicacion();

    await mostrar(tester);

    final boton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Descargar actualizaci\u00f3n'),
    );

    expect(boton.onPressed, isNull);
  });

  testWidgets('Actualizacion requerida no bloquea la pantalla', (tester) async {
    controlador.estadoSimulado = EstadoControladorActualizaciones.requerida;

    controlador.resultadoSimulado = crearPublicacion(obligatoria: true);

    await mostrar(tester);

    expect(find.text('Actualizaci\u00f3n requerida'), findsOneWidget);

    expect(find.byType(AlertDialog), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Consulta manual deshabilitada por defecto', (tester) async {
    await mostrar(tester);

    final boton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Buscar actualizaciones'),
    );

    expect(boton.onPressed, isNull);
    expect(controlador.consultasManuales, 0);
  });

  testWidgets('Cambio de estado actualiza interfaz', (tester) async {
    await mostrar(tester);

    controlador.cambiarEstado(EstadoControladorActualizaciones.actualizado);

    await tester.pump();

    expect(find.text('Est\u00e1s al d\u00eda'), findsOneWidget);
  });

  testWidgets('Desmontaje cancela temporizador', (tester) async {
    await mostrar(tester);

    await tester.pump(const Duration(seconds: 2));

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pump(const Duration(seconds: 5));

    expect(tester.takeException(), isNull);
  });
}
