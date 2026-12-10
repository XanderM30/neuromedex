import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/models/progreso_descarga_apk.dart';
import 'package:neuromedex/screens/actualizaciones_screen.dart';
import 'package:neuromedex/widgets/ciclo_vida_actualizaciones.dart';

import 'actualizaciones_screen_test.dart' show crearPublicacion;
import 'panel_descarga_apk_test.dart' show ControladorPanelPrueba;

class ControladorIntegracion extends ControladorPanelPrueba {
  EstadoControladorActualizaciones estadoConsulta =
      EstadoControladorActualizaciones.inicial;

  ActualizacionAplicacion? publicacion;

  DateTime Function()? reloj;
  DateTime? reintentarDesde;

  int consultasManuales = 0;

  @override
  EstadoControladorActualizaciones get estado => estadoConsulta;

  @override
  ActualizacionAplicacion? get resultado => publicacion;

  @override
  bool get permiteDescarga => publicacion?.permiteDescarga ?? false;

  @override
  bool get consultando =>
      estadoConsulta == EstadoControladorActualizaciones.consultando;

  @override
  bool get puedeConsultarManualmente =>
      !consultando && !descargaActiva && !tieneArchivoVerificado;

  @override
  Future<void> consultarManualmente() async {
    if (puedeConsultarManualmente) {
      consultasManuales++;
    }
  }

  @override
  Duration get esperaDescargaRestante {
    final limite = reintentarDesde;
    final ahora = reloj;

    if (limite == null || ahora == null) {
      return Duration.zero;
    }

    final restante = limite.difference(ahora());

    return restante.isNegative ? Duration.zero : restante;
  }

  @override
  bool get puedeIniciarDescarga =>
      permiteDescarga &&
      !consultando &&
      !descargaActiva &&
      !tieneArchivoVerificado &&
      esperaDescargaRestante == Duration.zero &&
      (estadoSimulado != EstadoControladorDescarga.error || reintentoPermitido);

  void publicar() {
    publicacion = crearPublicacion();
    estadoConsulta = EstadoControladorActualizaciones.disponible;
    actualizar();
  }

  void verificarArchivo() {
    archivoPendiente = true;
    cambiarEstado(EstadoControladorDescarga.integridadVerificada);
  }

  void errorTemporal(Duration espera) {
    errorSimulado = TipoErrorControladorDescarga.conexion;
    reintentarDesde = reloj!().add(espera);
    cambiarEstado(EstadoControladorDescarga.error);
  }
}

void main() {
  const mib = 1024 * 1024;

  final panel = find.byKey(const ValueKey('panel_descarga_apk'));
  final iniciar = find.byKey(const ValueKey('iniciar_descarga_apk'));
  final cancelar = find.byKey(const ValueKey('cancelar_descarga_apk'));
  final descartar = find.byKey(const ValueKey('descartar_descarga_apk'));
  final progreso = find.byKey(const ValueKey('progreso_descarga_apk'));

  final consultar = find.widgetWithText(
    OutlinedButton,
    'Buscar actualizaciones',
  );

  late ControladorIntegracion controlador;
  late Duration tiempo;
  late CalculadorProgresoDescargaApk calculador;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;

    controlador = ControladorIntegracion();
    tiempo = Duration.zero;

    calculador = CalculadorProgresoDescargaApk(
      bytesTotales: 100 * mib,
      reloj: () => tiempo,
    );
  });

  tearDown(() {
    controlador.dispose();
  });

  Future<void> mostrar(WidgetTester tester, {bool habilitado = true}) async {
    controlador.reloj = () => tester.binding.clock.now();

    await tester.pumpWidget(
      AmbitoActualizaciones(
        controlador: controlador,
        habilitado: habilitado,
        child: const MaterialApp(home: ActualizacionesScreen()),
      ),
    );

    await tester.pump();
  }

  Future<void> pulsar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pump();
  }

  void avanzar(int cantidadMiB, int segundos) {
    tiempo = Duration(seconds: segundos);

    calculador.registrarBloque(cantidadMiB * mib);

    controlador.progresoSimulado = calculador.actual;

    controlador.cambiarEstado(EstadoControladorDescarga.descargando);
  }

  void prueba(String nombre, Future<void> Function(WidgetTester) ejecutar) {
    testWidgets(nombre, (tester) async {
      try {
        await ejecutar(tester);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    });
  }

  // 01
  prueba('Publicacion aparece reactivamente en pantalla', (tester) async {
    await mostrar(tester);

    expect(panel, findsNothing);

    controlador.publicar();

    await tester.pump();

    expect(panel, findsOneWidget);
    expect(iniciar, findsOneWidget);
    expect(find.text('1.1.0'), findsOneWidget);
  });

  // 02
  prueba('Pantalla inicia descarga desde boton real', (tester) async {
    controlador.publicar();

    await mostrar(tester);
    await pulsar(tester, iniciar);

    expect(controlador.inicios, 1);
    expect(find.text('Preparando descarga'), findsOneWidget);
    expect(iniciar, findsNothing);
    expect(cancelar, findsOneWidget);
  });

  // 03
  prueba('Porcentaje cambia mediante notificaciones', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    avanzar(20, 10);
    await tester.pump();

    expect(find.text('20.0 %'), findsOneWidget);

    avanzar(30, 20);
    await tester.pump();

    expect(find.text('20.0 %'), findsNothing);
    expect(find.text('50.0 %'), findsOneWidget);

    expect(tester.widget<LinearProgressIndicator>(progreso).value, 0.5);
  });

  // 04
  prueba('Velocidad cambia durante transferencia', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    avanzar(20, 10);
    await tester.pump();

    expect(find.text('2.00 MiB/s'), findsOneWidget);

    avanzar(40, 20);
    await tester.pump();

    expect(find.text('3.00 MiB/s'), findsOneWidget);
    expect(find.text('2.00 MiB/s'), findsNothing);
  });

  // 05
  prueba('Tiempo restante se actualiza reactivamente', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    avanzar(20, 10);
    await tester.pump();

    expect(find.text('Tiempo restante aproximado: 40 s'), findsOneWidget);

    avanzar(30, 20);
    await tester.pump();

    expect(find.text('Tiempo restante aproximado: 20 s'), findsOneWidget);
  });

  // 06
  prueba('Consulta queda bloqueada durante descarga', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    expect(tester.widget<OutlinedButton>(consultar).onPressed, isNotNull);

    await pulsar(tester, iniciar);

    expect(tester.widget<OutlinedButton>(consultar).onPressed, isNull);

    await pulsar(tester, consultar);

    expect(controlador.consultasManuales, 0);
  });

  // 07
  prueba('Cancelacion reactiva desde pantalla completa', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    avanzar(20, 10);
    await tester.pump();

    await pulsar(tester, cancelar);

    expect(controlador.cancelaciones, 1);
    expect(find.text('Cancelando descarga'), findsOneWidget);
    expect(cancelar, findsNothing);
    expect(iniciar, findsNothing);

    controlador.cambiarEstado(EstadoControladorDescarga.cancelada);

    await tester.pump();

    expect(find.text('Descarga cancelada'), findsOneWidget);
    expect(iniciar, findsOneWidget);
  });

  // 08
  prueba('Transferencia completa cambia a verificacion', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    avanzar(100, 20);
    await tester.pump();

    expect(find.text('100.0 %'), findsOneWidget);
    expect(find.text('Integridad verificada'), findsNothing);

    controlador.cambiarEstado(EstadoControladorDescarga.verificando);

    await tester.pump();

    expect(find.text('Verificando integridad'), findsOneWidget);
    expect(find.text('100.0 %'), findsNothing);
    expect(cancelar, findsOneWidget);
    expect(iniciar, findsNothing);
  });

  // 09
  prueba('Archivo verificado aparece sin reconstruccion manual', (
    tester,
  ) async {
    controlador.publicar();

    await mostrar(tester);

    controlador.verificarArchivo();

    await tester.pump();

    expect(find.text('Integridad verificada'), findsOneWidget);
    expect(descartar, findsOneWidget);
    expect(iniciar, findsNothing);

    expect(tester.widget<OutlinedButton>(consultar).onPressed, isNull);
  });

  // 10
  prueba('Instalacion permanece bloqueada con archivo verificado', (
    tester,
  ) async {
    controlador.publicar();

    await mostrar(tester);

    controlador.verificarArchivo();

    await tester.pump();

    final boton = find.byKey(const ValueKey('instalar_actualizacion_apk'));

    expect(boton, findsOneWidget);

    expect(tester.widget<FilledButton>(boton).onPressed, isNull);

    await pulsar(tester, boton);

    expect(controlador.tieneArchivoVerificado, isTrue);
  });

  // 11
  prueba('Descarte restablece controles de pantalla', (tester) async {
    controlador.publicar();
    controlador.verificarArchivo();

    await mostrar(tester);
    await pulsar(tester, descartar);

    expect(controlador.descartes, 1);
    expect(controlador.tieneArchivoVerificado, isFalse);
    expect(descartar, findsNothing);

    expect(tester.widget<FilledButton>(iniciar).onPressed, isNotNull);

    expect(tester.widget<OutlinedButton>(consultar).onPressed, isNotNull);
  });

  // 12
  prueba('Temporizador actualiza espera sin notificar controlador', (
    tester,
  ) async {
    controlador.publicar();

    await mostrar(tester);

    controlador.errorTemporal(const Duration(seconds: 3));

    await tester.pump();

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 3 s.'),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 2 s.'),
      findsOneWidget,
    );

    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 1 s.'),
      findsOneWidget,
    );
  });

  // 13
  prueba('Reintento se habilita al finalizar temporizador', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    controlador.errorTemporal(const Duration(seconds: 2));

    await tester.pump();

    expect(tester.widget<FilledButton>(iniciar).onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));

    expect(tester.widget<FilledButton>(iniciar).onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));

    expect(tester.widget<FilledButton>(iniciar).onPressed, isNotNull);

    await pulsar(tester, iniciar);

    expect(controlador.inicios, 1);
    expect(find.text('Preparando descarga'), findsOneWidget);
  });

  // 14
  prueba('Deshabilitar descarga activa conserva cancelacion', (tester) async {
    controlador.publicar();

    await mostrar(tester);
    await pulsar(tester, iniciar);

    await mostrar(tester, habilitado: false);

    expect(cancelar, findsOneWidget);

    expect(tester.widget<OutlinedButton>(cancelar).onPressed, isNotNull);

    await pulsar(tester, cancelar);

    expect(controlador.cancelaciones, 1);

    controlador.cambiarEstado(EstadoControladorDescarga.cancelada);

    await tester.pump();

    expect(tester.widget<FilledButton>(iniciar).onPressed, isNull);
  });

  // 15
  prueba('Desmontaje cancela temporizador de descarga', (tester) async {
    controlador.publicar();

    await mostrar(tester);

    controlador.errorTemporal(const Duration(seconds: 30));

    await tester.pump();

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 30 s.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pump(const Duration(seconds: 1));

    await tester.pump(const Duration(seconds: 35));

    expect(tester.takeException(), isNull);
    expect(controlador.inicios, 0);
  });

  // 16
  prueba('Navegacion conserva controlador y progreso', (tester) async {
    controlador.publicar();

    await tester.pumpWidget(
      AmbitoActualizaciones(
        controlador: controlador,
        habilitado: true,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ActualizacionesScreen(),
                      ),
                    );
                  },
                  child: const Text('Abrir actualizaciones'),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir actualizaciones'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    avanzar(20, 10);
    await tester.pump();

    expect(find.text('20.0 %'), findsOneWidget);

    final contexto = tester.element(find.byType(ActualizacionesScreen));

    expect(identical(AmbitoActualizaciones.of(contexto), controlador), isTrue);

    Navigator.of(contexto).pop();

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    avanzar(30, 20);

    await tester.tap(find.text('Abrir actualizaciones'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('50.0 %'), findsOneWidget);

    final nuevoContexto = tester.element(find.byType(ActualizacionesScreen));

    expect(
      identical(AmbitoActualizaciones.of(nuevoContexto), controlador),
      isTrue,
    );
  });
}
