import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/screens/profile_screen.dart';
import 'package:neuromedex/widgets/aviso_actualizaciones.dart';
import 'package:neuromedex/widgets/ciclo_vida_actualizaciones.dart';

class _ControladorPrueba extends ActualizacionesController {
  EstadoControladorActualizaciones estadoActual =
      EstadoControladorActualizaciones.inicial;

  int consultas = 0;

  @override
  EstadoControladorActualizaciones get estado => estadoActual;

  void cambiar(EstadoControladorActualizaciones nuevo) {
    estadoActual = nuevo;
    notifyListeners();
  }

  @override
  Future<void> consultarAutomaticamente() async {
    consultas++;
  }

  @override
  Future<void> consultarManualmente() async {
    consultas++;
  }
}

class _Observador extends NavigatorObserver {
  int aperturas = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route.settings.name == '/actualizaciones') {
      aperturas++;
    }
    super.didPush(route, previousRoute);
  }
}

void main() {
  late _ControladorPrueba controlador;
  late _Observador observador;
  late bool autorizado;

  const aviso = ValueKey('aviso_actualizaciones');
  const indicador = ValueKey('indicador_actualizaciones_perfil');
  const opcion = ValueKey('perfil_actualizaciones');

  setUp(() {
    controlador = _ControladorPrueba();
    observador = _Observador();
    autorizado = true;
  });

  tearDown(() {
    controlador.dispose();
  });

  Future<void> montar(
    WidgetTester tester, {
    bool habilitado = true,
    bool acceso = true,
  }) async {
    autorizado = acceso;

    await tester.pumpWidget(
      AmbitoActualizaciones(
        controlador: controlador,
        habilitado: habilitado,
        child: MaterialApp(
          navigatorObservers: [observador],
          routes: {
            '/actualizaciones': (_) => Scaffold(
              appBar: AppBar(title: const Text('Actualizaciones')),
              body: const Center(child: Text('Destino de actualizaciones')),
            ),
          },
          home: Scaffold(
            body: Column(
              children: [
                AvisoActualizaciones(permiteAcceso: () => autorizado),
                IndicadorActualizacionesPerfil(accesoPermitido: autorizado),
                const OpcionActualizaciones(),
                const Text('Contenido clinico'),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.pump();
  }

  testWidgets('Estado inicial sin aviso ni indicador', (tester) async {
    await montar(tester);

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);
    expect(find.byKey(opcion), findsOneWidget);
  });

  testWidgets('Version disponible muestra ambos indicadores', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester);

    expect(find.byKey(aviso), findsOneWidget);
    expect(find.byKey(indicador), findsOneWidget);
    expect(find.byKey(opcion), findsOneWidget);
  });

  testWidgets('Version requerida no bloquea contenido clinico', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.requerida);

    await montar(tester);

    expect(find.byKey(aviso), findsOneWidget);
    expect(find.byKey(indicador), findsOneWidget);
    expect(find.text('Contenido clinico'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('Configuracion desactivada oculta indicadores', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester, habilitado: false);

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);
    expect(find.text('Pr\u00f3ximamente disponible'), findsOneWidget);
  });

  testWidgets('Acceso no autorizado oculta aviso e indicador', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester, acceso: false);

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);
  });

  testWidgets('Cambio reactivo de estado', (tester) async {
    await montar(tester);

    controlador.cambiar(EstadoControladorActualizaciones.disponible);
    await tester.pump();

    expect(find.byKey(aviso), findsOneWidget);
    expect(find.byKey(indicador), findsOneWidget);

    controlador.cambiar(EstadoControladorActualizaciones.actualizado);
    await tester.pump();

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);
  });

  testWidgets('Aviso abre ruta de actualizaciones', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester);
    await tester.tap(find.byKey(aviso));
    await tester.pumpAndSettle();

    expect(find.text('Destino de actualizaciones'), findsOneWidget);
    expect(observador.aperturas, 1);
    expect(controlador.consultas, 0);
  });

  testWidgets('Perfil abre la misma ruta', (tester) async {
    await montar(tester);

    await tester.tap(find.byKey(opcion));
    await tester.pumpAndSettle();

    expect(find.text('Destino de actualizaciones'), findsOneWidget);
    expect(observador.aperturas, 1);
    expect(controlador.consultas, 0);
  });

  testWidgets('Revocacion antes del toque impide apertura', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester);

    autorizado = false;

    await tester.tap(find.byKey(aviso));
    await tester.pumpAndSettle();

    expect(observador.aperturas, 0);
    expect(find.text('Destino de actualizaciones'), findsNothing);
  });

  testWidgets('Navegacion conserva controlador sin consultas', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester);

    await tester.tap(find.byKey(aviso));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byKey(aviso), findsOneWidget);
    expect(find.byKey(indicador), findsOneWidget);

    final contexto = tester.element(find.byKey(aviso));

    expect(identical(AmbitoActualizaciones.of(contexto), controlador), isTrue);

    expect(controlador.consultas, 0);
  });

  testWidgets('Sin ambito no se ofrecen indicadores', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AvisoActualizaciones(permiteAcceso: () => true),
              const IndicadorActualizacionesPerfil(accesoPermitido: true),
              const OpcionActualizaciones(),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);

    final elemento = tester.widget<ListTile>(find.byKey(opcion));

    expect(elemento.onTap, isNull);
  });

  testWidgets('Error elimina avisos anteriores', (tester) async {
    controlador.cambiar(EstadoControladorActualizaciones.disponible);

    await montar(tester);

    expect(find.byKey(aviso), findsOneWidget);

    controlador.cambiar(EstadoControladorActualizaciones.error);
    await tester.pump();

    expect(find.byKey(aviso), findsNothing);
    expect(find.byKey(indicador), findsNothing);
  });
}
