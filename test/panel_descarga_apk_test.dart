import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/models/progreso_descarga_apk.dart';
import 'package:neuromedex/widgets/panel_descarga_apk.dart';

class ControladorPanelPrueba extends ActualizacionesController {
  EstadoControladorDescarga estadoSimulado = EstadoControladorDescarga.inicial;

  TipoErrorControladorDescarga? errorSimulado;

  ProgresoDescargaApk? progresoSimulado;

  Duration esperaSimulada = Duration.zero;

  bool publicacionDisponible = true;
  bool archivoPendiente = false;
  bool reintentoPermitido = true;

  int inicios = 0;
  int cancelaciones = 0;
  int descartes = 0;

  @override
  EstadoControladorDescarga get estadoDescarga => estadoSimulado;

  @override
  TipoErrorControladorDescarga? get errorDescarga => errorSimulado;

  @override
  ProgresoDescargaApk? get progresoDescarga => progresoSimulado;

  @override
  Duration get esperaDescargaRestante => esperaSimulada;

  @override
  bool get permiteDescarga => publicacionDisponible;

  @override
  bool get descargaActiva => switch (estadoSimulado) {
    EstadoControladorDescarga.preparando ||
    EstadoControladorDescarga.descargando ||
    EstadoControladorDescarga.verificando ||
    EstadoControladorDescarga.cancelando ||
    EstadoControladorDescarga.limpiando => true,
    _ => false,
  };

  @override
  bool get tieneArchivoVerificado => archivoPendiente;

  @override
  bool get puedeIniciarDescarga =>
      publicacionDisponible &&
      !descargaActiva &&
      !archivoPendiente &&
      esperaSimulada == Duration.zero &&
      (estadoSimulado != EstadoControladorDescarga.error || reintentoPermitido);

  @override
  bool get puedeCancelarDescarga => switch (estadoSimulado) {
    EstadoControladorDescarga.preparando ||
    EstadoControladorDescarga.descargando ||
    EstadoControladorDescarga.verificando => true,
    _ => false,
  };

  @override
  bool get puedeDescartarDescarga => archivoPendiente && !descargaActiva;

  @override
  Future<void> iniciarDescarga() async {
    if (!puedeIniciarDescarga) return;

    inicios++;
    cambiarEstado(EstadoControladorDescarga.preparando);
  }

  @override
  bool cancelarDescarga() {
    if (!puedeCancelarDescarga) return false;

    cancelaciones++;
    cambiarEstado(EstadoControladorDescarga.cancelando);
    return true;
  }

  @override
  Future<void> descartarDescarga() async {
    if (!puedeDescartarDescarga) return;

    descartes++;
    archivoPendiente = false;
    cambiarEstado(EstadoControladorDescarga.inicial);
  }

  void cambiarEstado(EstadoControladorDescarga estado) {
    estadoSimulado = estado;
    notifyListeners();
  }

  void actualizar() {
    notifyListeners();
  }
}

void main() {
  const mib = 1024 * 1024;

  const claveInicio = ValueKey('iniciar_descarga_apk');
  const claveCancelar = ValueKey('cancelar_descarga_apk');
  const claveDescartar = ValueKey('descartar_descarga_apk');
  const claveProgreso = ValueKey('progreso_descarga_apk');

  late ControladorPanelPrueba controlador;
  late Duration tiempo;
  late CalculadorProgresoDescargaApk calculador;

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;

    controlador = ControladorPanelPrueba();
    tiempo = Duration.zero;

    calculador = CalculadorProgresoDescargaApk(
      bytesTotales: 100 * mib,
      reloj: () => tiempo,
    );
  });

  tearDown(() {
    controlador.dispose();
  });

  Future<void> mostrar(
    WidgetTester tester, {
    bool habilitado = true,
    double escalaTexto = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(escalaTexto)),
                child: SingleChildScrollView(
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
              );
            },
          ),
        ),
      ),
    );

    await tester.pump();
  }

  Future<void> pulsar(WidgetTester tester, Finder boton) async {
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pump();
  }

  void prepararProgreso({required int recibidosMiB, required int segundos}) {
    tiempo = Duration(seconds: segundos);

    if (recibidosMiB > 0) {
      calculador.registrarBloque(recibidosMiB * mib);
    }

    controlador.progresoSimulado = calculador.actual;
    controlador.estadoSimulado = EstadoControladorDescarga.descargando;
  }

  void prepararVerificado() {
    controlador.archivoPendiente = true;
    controlador.estadoSimulado = EstadoControladorDescarga.integridadVerificada;
  }

  // 01
  testWidgets('Descarga habilitada ejecuta controlador', (tester) async {
    await mostrar(tester);

    final boton = find.byKey(claveInicio);

    expect(tester.widget<FilledButton>(boton).onPressed, isNotNull);

    await pulsar(tester, boton);

    expect(controlador.inicios, 1);
    expect(find.text('Preparando descarga'), findsOneWidget);
    expect(boton, findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 02
  testWidgets('Configuracion deshabilitada impide descarga', (tester) async {
    await mostrar(tester, habilitado: false);

    final boton = find.byKey(claveInicio);

    expect(tester.widget<FilledButton>(boton).onPressed, isNull);

    await pulsar(tester, boton);

    expect(controlador.inicios, 0);

    expect(
      find.text('La descarga segura a\u00fan no est\u00e1 habilitada.'),
      findsOneWidget,
    );
  });

  // 03
  testWidgets('Preparacion comprueba almacenamiento', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.preparando;

    await mostrar(tester);

    expect(find.text('Preparando descarga'), findsOneWidget);
    expect(
      find.text('Comprobando el almacenamiento disponible.'),
      findsOneWidget,
    );

    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );

    expect(find.byKey(claveInicio), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 04
  testWidgets('Progreso inicial muestra cero por ciento', (tester) async {
    prepararProgreso(recibidosMiB: 0, segundos: 0);

    await mostrar(tester);

    expect(find.text('0.0 %'), findsOneWidget);
    expect(find.text('0.00 de 100.00 MiB'), findsOneWidget);

    expect(
      tester.widget<LinearProgressIndicator>(find.byKey(claveProgreso)).value,
      0,
    );
  });

  // 05
  testWidgets('Progreso al cincuenta por ciento', (tester) async {
    prepararProgreso(recibidosMiB: 50, segundos: 10);

    await mostrar(tester);

    expect(find.text('50.0 %'), findsOneWidget);
    expect(find.text('50.00 de 100.00 MiB'), findsOneWidget);

    final indicador = tester.widget<LinearProgressIndicator>(
      find.byKey(claveProgreso),
    );

    expect(indicador.value, 0.5);
    expect(indicador.semanticsLabel, 'Progreso de descarga');
    expect(indicador.semanticsValue, '50.0 %');
  });

  // 06
  testWidgets('Transferencia completa no implica instalacion', (tester) async {
    prepararProgreso(recibidosMiB: 100, segundos: 20);

    await mostrar(tester);

    expect(find.text('100.0 %'), findsOneWidget);
    expect(find.text('100.00 de 100.00 MiB'), findsOneWidget);

    expect(
      tester.widget<LinearProgressIndicator>(find.byKey(claveProgreso)).value,
      1,
    );

    expect(find.text('Tiempo restante aproximado: 0 s'), findsOneWidget);

    expect(find.text('Integridad verificada'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  // 07
  testWidgets('Velocidad muestra MiB por segundo', (tester) async {
    prepararProgreso(recibidosMiB: 50, segundos: 10);

    await mostrar(tester);

    expect(find.text('5.00 MiB/s'), findsOneWidget);
  });

  // 08
  testWidgets('Tiempo restante se calcula correctamente', (tester) async {
    prepararProgreso(recibidosMiB: 20, segundos: 10);

    await mostrar(tester);

    expect(find.text('2.00 MiB/s'), findsOneWidget);

    expect(find.text('Tiempo restante aproximado: 40 s'), findsOneWidget);
  });

  // 09
  testWidgets('Velocidad desconocida evita estimaciones falsas', (
    tester,
  ) async {
    prepararProgreso(recibidosMiB: 1, segundos: 0);

    await mostrar(tester);

    expect(find.text('Calculando velocidad...'), findsOneWidget);
    expect(find.text('Calculando tiempo restante...'), findsOneWidget);
    expect(find.text('1.0 %'), findsOneWidget);
  });

  // 10
  testWidgets('Cancelacion ejecuta controlador una sola vez', (tester) async {
    prepararProgreso(recibidosMiB: 50, segundos: 10);

    await mostrar(tester);

    await pulsar(tester, find.byKey(claveCancelar));

    expect(controlador.cancelaciones, 1);
    expect(find.text('Cancelando descarga'), findsOneWidget);
    expect(find.byKey(claveCancelar), findsNothing);
    expect(find.byKey(claveInicio), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 11
  testWidgets('Cancelacion en curso impide nuevas operaciones', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.cancelando;

    await mostrar(tester);

    expect(find.text('Cancelando descarga'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(claveInicio), findsNothing);
    expect(find.byKey(claveCancelar), findsNothing);
    expect(find.byKey(claveDescartar), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 12
  testWidgets('Descarga cancelada permite comenzar nuevamente', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.cancelada;

    await mostrar(tester);

    expect(find.text('Descarga cancelada'), findsOneWidget);
    expect(find.text('Descargar nuevamente'), findsOneWidget);

    await pulsar(tester, find.byKey(claveInicio));

    expect(controlador.inicios, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 13
  testWidgets('Verificacion SHA256 muestra actividad', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.verificando;

    await mostrar(tester);

    expect(find.text('Verificando integridad'), findsOneWidget);

    expect(
      find.text('Comprobando la huella SHA-256 del archivo.'),
      findsOneWidget,
    );

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(claveCancelar), findsOneWidget);
    expect(find.byKey(claveInicio), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 14
  testWidgets('Integridad verificada muestra resultado', (tester) async {
    prepararVerificado();

    await mostrar(tester);

    expect(find.text('Integridad verificada'), findsOneWidget);

    expect(
      find.text('El archivo coincide con la huella SHA-256 publicada.'),
      findsOneWidget,
    );

    expect(find.byKey(claveInicio), findsNothing);
    expect(find.byKey(claveCancelar), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  // 15
  testWidgets('Instalacion permanece deshabilitada', (tester) async {
    prepararVerificado();

    await mostrar(tester);

    final boton = find.byKey(const ValueKey('instalar_actualizacion_apk'));

    expect(tester.widget<FilledButton>(boton).onPressed, isNull);

    expect(
      find.text(
        'Se comprobara la identidad y la integridad del APK '
        'antes de solicitar la instalacion a Android.',
      ),
      findsOneWidget,
    );
  });

  // 16
  testWidgets('Descarte elimina pendiente y habilita descarga', (tester) async {
    prepararVerificado();

    await mostrar(tester);

    await pulsar(tester, find.byKey(claveDescartar));

    expect(controlador.descartes, 1);
    expect(controlador.archivoPendiente, isFalse);
    expect(find.byKey(claveDescartar), findsNothing);
    expect(find.byKey(claveInicio), findsOneWidget);

    expect(
      tester.widget<FilledButton>(find.byKey(claveInicio)).onPressed,
      isNotNull,
    );
  });

  // 17
  testWidgets('Limpieza bloquea operaciones concurrentes', (tester) async {
    controlador.archivoPendiente = true;

    controlador.estadoSimulado = EstadoControladorDescarga.limpiando;

    await mostrar(tester);

    expect(find.text('Limpiando archivos'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byKey(claveInicio), findsNothing);
    expect(find.byKey(claveCancelar), findsNothing);

    expect(
      tester.widget<OutlinedButton>(find.byKey(claveDescartar)).onPressed,
      isNull,
    );

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 18-28: diez errores tipados y un error sin clasificacion.
  final errores = <TipoErrorControladorDescarga?, String>{
    TipoErrorControladorDescarga.almacenamiento:
        'No fue posible consultar el almacenamiento.',
    TipoErrorControladorDescarga.espacioInsuficiente:
        'No hay espacio suficiente. Libera almacenamiento e int\u00e9ntalo nuevamente.',
    TipoErrorControladorDescarga.conexion:
        'No fue posible conectar con el servidor.',
    TipoErrorControladorDescarga.tiempoAgotado:
        'Se agot\u00f3 el tiempo de espera de la descarga.',
    TipoErrorControladorDescarga.servidor:
        'El servidor no pudo proporcionar el archivo.',
    TipoErrorControladorDescarga.transferencia:
        'La transferencia no cumple las condiciones de seguridad.',
    TipoErrorControladorDescarga.escritura:
        'No fue posible guardar el archivo temporal.',
    TipoErrorControladorDescarga.integridad:
        'El archivo no super\u00f3 la comprobaci\u00f3n de integridad.',
    TipoErrorControladorDescarga.limpieza:
        'No fue posible completar la limpieza de archivos temporales.',
    TipoErrorControladorDescarga.inesperado:
        'Ocurri\u00f3 un error inesperado durante la operaci\u00f3n.',
    null: 'Ocurri\u00f3 un error inesperado durante la operaci\u00f3n.',
  };

  for (final entrada in errores.entries) {
    testWidgets('Mensaje seguro de error: ${entrada.key?.name ?? "sin_tipo"}', (
      tester,
    ) async {
      controlador.estadoSimulado = EstadoControladorDescarga.error;

      controlador.errorSimulado = entrada.key;

      controlador.reintentoPermitido = {
        TipoErrorControladorDescarga.almacenamiento,
        TipoErrorControladorDescarga.espacioInsuficiente,
        TipoErrorControladorDescarga.conexion,
        TipoErrorControladorDescarga.tiempoAgotado,
        TipoErrorControladorDescarga.servidor,
      }.contains(entrada.key);

      await mostrar(tester);

      expect(find.text('No fue posible completar la descarga'), findsOneWidget);

      expect(find.text(entrada.value), findsOneWidget);
      expect(find.text('Reintentar descarga'), findsOneWidget);

      final boton = tester.widget<FilledButton>(find.byKey(claveInicio));

      expect(boton.onPressed != null, controlador.reintentoPermitido);

      if (!controlador.reintentoPermitido) {
        expect(
          find.text('Consulta nuevamente las actualizaciones.'),
          findsOneWidget,
        );
      }

      expect(find.byKey(claveCancelar), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  // 29
  testWidgets('Reintento bloqueado muestra cuenta regresiva', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.error;

    controlador.errorSimulado = TipoErrorControladorDescarga.conexion;

    controlador.esperaSimulada = const Duration(seconds: 30);

    await mostrar(tester);

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 30 s.'),
      findsOneWidget,
    );

    final boton = find.byKey(claveInicio);

    expect(tester.widget<FilledButton>(boton).onPressed, isNull);

    await pulsar(tester, boton);

    expect(controlador.inicios, 0);
  });

  // 30
  testWidgets('Reintento se habilita al terminar la espera', (tester) async {
    controlador.estadoSimulado = EstadoControladorDescarga.error;

    controlador.errorSimulado = TipoErrorControladorDescarga.conexion;

    controlador.esperaSimulada = const Duration(seconds: 2);

    await mostrar(tester);

    final boton = find.byKey(claveInicio);

    expect(tester.widget<FilledButton>(boton).onPressed, isNull);

    controlador.esperaSimulada = const Duration(seconds: 1);
    controlador.actualizar();

    await tester.pump();

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 1 s.'),
      findsOneWidget,
    );

    controlador.esperaSimulada = Duration.zero;
    controlador.actualizar();

    await tester.pump();

    expect(tester.widget<FilledButton>(boton).onPressed, isNotNull);

    expect(
      find.text('Podr\u00e1s reintentar la descarga en 1 s.'),
      findsNothing,
    );

    await pulsar(tester, boton);

    expect(controlador.inicios, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 31
  testWidgets('Pantalla pequena conserva controles accesibles', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    prepararProgreso(recibidosMiB: 50, segundos: 10);

    await mostrar(tester);

    expect(find.text('50.0 %'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pulsar(tester, find.byKey(claveCancelar));

    expect(controlador.cancelaciones, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // 32
  testWidgets('Texto ampliado permite descartar archivo', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    prepararVerificado();

    await mostrar(tester, escalaTexto: 2);

    expect(find.text('Integridad verificada'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await pulsar(tester, find.byKey(claveDescartar));

    expect(controlador.descartes, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
