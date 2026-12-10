import 'dart:async';

import 'package:neuromedex/services/instalacion_apk_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/controllers/actualizaciones_controller.dart';
import 'package:neuromedex/widgets/ciclo_vida_actualizaciones.dart';

class ControladorSimulado extends ActualizacionesController {
  ControladorSimulado({
    Future<Object?> Function(String, Object?)? invocarInstalacion,
  }) : super(
         instalacionService: InstalacionApkService(
           esAndroid: () => true,
           invocarNativo: invocarInstalacion ?? _respuestaInstalacion,
         ),
       );

  static Future<Object?> _respuestaInstalacion(
    String metodo,
    Object? argumentos,
  ) async {
    if (metodo != 'recuperarEstado' || argumentos != null) {
      throw StateError('Invocacion inesperada: $metodo');
    }

    return {
      'estado_anterior': 'SIN_OPERACION',
      'estado': 'SIN_OPERACION',
      'sesion_id': -1,
      'sesion_existe': false,
      'sesiones_pendientes': 0,
      'sesiones_recuperadas': 0,
      'version_esperada': 0,
      'version_instalada': 1,
      'puede_reintentar': true,
    };
  }

  int consultasAutomaticas = 0;
  int consultasManuales = 0;
  int liberaciones = 0;
  int recuperaciones = 0;

  Future<int> Function()? recuperarSimulado;

  final eventos = <String>[];

  @override
  Future<int> recuperarDescargasHuerfanas() async {
    recuperaciones++;
    eventos.add('recuperacion');

    final recuperar = recuperarSimulado;

    if (recuperar != null) {
      return await recuperar();
    }

    return 0;
  }

  @override
  Future<void> consultarAutomaticamente() async {
    consultasAutomaticas++;
    eventos.add('consulta');
  }

  @override
  Future<void> consultarManualmente() async {
    consultasManuales++;
  }

  @override
  void dispose() {
    liberaciones++;
    super.dispose();
  }
}

Widget aplicacion(
  ControladorSimulado controlador, {
  bool habilitado = true,
  Widget? contenido,
}) {
  return CicloVidaActualizaciones(
    habilitado: habilitado,
    crearControlador: () => controlador,
    child: MaterialApp(
      home: contenido ?? const Scaffold(body: Text('NeuroMedX Connect')),
    ),
  );
}

Future<void> cambiarEstado(
  WidgetTester tester,
  AppLifecycleState estado,
) async {
  tester.binding.handleAppLifecycleStateChanged(estado);
  await tester.pump();
}

void main() {
  late ControladorSimulado controlador;

  setUp(() {
    controlador = ControladorSimulado();
  });

  testWidgets('Recuperacion precede a consulta inicial', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));
    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 1);

    expect(controlador.eventos, ['recuperacion', 'consulta']);
  });

  testWidgets('Configuracion deshabilitada no recupera archivos', (
    tester,
  ) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador, habilitado: false));

    await tester.pump();

    expect(controlador.recuperaciones, 0);
    expect(controlador.consultasAutomaticas, 0);

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.recuperaciones, 0);
    expect(controlador.consultasAutomaticas, 0);
  });

  testWidgets('Recuperacion se ejecuta una vez por controlador', (
    tester,
  ) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));
    await tester.pump();

    for (var i = 0; i < 3; i++) {
      await cambiarEstado(tester, AppLifecycleState.inactive);
      await cambiarEstado(tester, AppLifecycleState.resumed);
    }

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 4);
  });

  testWidgets('Recuperacion pendiente impide consulta concurrente', (
    tester,
  ) async {
    final pendiente = Completer<int>();

    controlador.recuperarSimulado = () => pendiente.future;

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 0);

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 0);

    pendiente.complete(2);

    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Fallo de recuperacion no impide consulta', (tester) async {
    controlador.recuperarSimulado = () async {
      throw StateError('Error simulado de almacenamiento');
    };

    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));
    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Segundo plano durante recuperacion aplaza consulta', (
    tester,
  ) async {
    final pendiente = Completer<int>();

    controlador.recuperarSimulado = () => pendiente.future;

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.hidden);
    await cambiarEstado(tester, AppLifecycleState.paused);

    pendiente.complete(1);

    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 0);

    await cambiarEstado(tester, AppLifecycleState.hidden);
    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Deshabilitar durante recuperacion impide consulta', (
    tester,
  ) async {
    final pendiente = Completer<int>();

    controlador.recuperarSimulado = () => pendiente.future;

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    await tester.pumpWidget(aplicacion(controlador, habilitado: false));

    pendiente.complete(0);

    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 0);

    await tester.pumpWidget(aplicacion(controlador, habilitado: true));

    await tester.pump();

    expect(controlador.recuperaciones, 1);
    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Dispose durante recuperacion impide consulta posterior', (
    tester,
  ) async {
    final pendiente = Completer<int>();

    controlador.recuperarSimulado = () => pendiente.future;

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    expect(controlador.recuperaciones, 1);

    await tester.pumpWidget(const SizedBox.shrink());

    pendiente.complete(0);

    await tester.pump();

    expect(controlador.consultasAutomaticas, 0);
    expect(controlador.liberaciones, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Instalacion activa impide limpieza y consulta', (tester) async {
    final simulado = ControladorSimulado(
      invocarInstalacion: (metodo, argumentos) async {
        expect(metodo, 'recuperarEstado');

        return {
          'estado': 'PENDIENTE_CONFIRMACION',
          'sesion_id': 15,
          'version_esperada': 2,
          'puede_reintentar': false,
        };
      },
    );

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(simulado));
    await tester.pump();

    expect(simulado.instalacionActiva, isTrue);
    expect(simulado.recuperaciones, 0);
    expect(simulado.consultasAutomaticas, 0);
    expect(simulado.puedeInstalar, isFalse);
    expect(simulado.puedeDescartarDescarga, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Recuperacion nativa fallida bloquea operaciones', (
    tester,
  ) async {
    final simulado = ControladorSimulado(
      invocarInstalacion: (metodo, argumentos) async {
        throw const InstalacionApkException('RECUPERACION_NO_DISPONIBLE');
      },
    );

    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(simulado));
    await tester.pump();

    expect(simulado.instalacionActiva, isTrue);
    expect(simulado.errorInstalacion, isNotNull);
    expect(simulado.recuperaciones, 0);
    expect(simulado.consultasAutomaticas, 0);
    expect(simulado.puedeInstalar, isFalse);
    expect(simulado.puedeDescartarDescarga, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Consulta inicial habilitada', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));
    await tester.pump();

    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Consulta inicial deshabilitada', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador, habilitado: false));

    await tester.pump();

    expect(controlador.consultasAutomaticas, 0);
  });

  testWidgets('Regreso del segundo plano', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.hidden);
    await cambiarEstado(tester, AppLifecycleState.paused);

    expect(controlador.consultasAutomaticas, 1);

    await cambiarEstado(tester, AppLifecycleState.hidden);
    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.consultasAutomaticas, 2);
  });

  testWidgets('Estado inactive no consulta', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    await cambiarEstado(tester, AppLifecycleState.inactive);

    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Segundo plano no consulta', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);
    await tester.pumpWidget(aplicacion(controlador));

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.hidden);
    await cambiarEstado(tester, AppLifecycleState.paused);

    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Inicio en segundo plano no consulta', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.paused);

    await tester.pumpWidget(aplicacion(controlador));

    expect(controlador.consultasAutomaticas, 0);

    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Reanudacion deshabilitada', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador, habilitado: false));

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.consultasAutomaticas, 0);
  });

  testWidgets('Controlador disponible globalmente', (tester) async {
    ActualizacionesController? encontrado;

    await tester.pumpWidget(
      aplicacion(
        controlador,
        contenido: Builder(
          builder: (context) {
            encontrado = AmbitoActualizaciones.of(context);

            return const Scaffold(body: Text('Perfil'));
          },
        ),
      ),
    );

    expect(identical(encontrado, controlador), isTrue);
    expect(find.text('Perfil'), findsOneWidget);
  });

  testWidgets('Reconstruccion conserva controlador', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    var creaciones = 0;

    Widget construir() {
      return CicloVidaActualizaciones(
        habilitado: true,
        crearControlador: () {
          creaciones++;
          return controlador;
        },
        child: const MaterialApp(
          home: Scaffold(body: Text('NeuroMedX Connect')),
        ),
      );
    }

    await tester.pumpWidget(construir());
    await tester.pumpWidget(construir());

    expect(creaciones, 1);
    expect(controlador.consultasAutomaticas, 1);
    expect(controlador.liberaciones, 0);
  });

  testWidgets('Activacion posterior permite consultar', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador, habilitado: false));

    expect(controlador.consultasAutomaticas, 0);

    await tester.pumpWidget(aplicacion(controlador, habilitado: true));

    await tester.pump();

    expect(controlador.consultasAutomaticas, 1);
  });

  testWidgets('Dispose libera controlador una sola vez', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));

    await tester.pumpWidget(const SizedBox.shrink());

    expect(controlador.liberaciones, 1);
  });

  testWidgets('Dispose elimina observador del ciclo de vida', (tester) async {
    await cambiarEstado(tester, AppLifecycleState.resumed);

    await tester.pumpWidget(aplicacion(controlador));

    final anteriores = controlador.consultasAutomaticas;

    await tester.pumpWidget(const SizedBox.shrink());

    await cambiarEstado(tester, AppLifecycleState.inactive);
    await cambiarEstado(tester, AppLifecycleState.resumed);

    expect(controlador.consultasAutomaticas, anteriores);
    expect(controlador.liberaciones, 1);
    expect(tester.takeException(), isNull);
  });
}
