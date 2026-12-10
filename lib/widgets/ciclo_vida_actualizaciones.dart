import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/actualizaciones_controller.dart';

class AmbitoActualizaciones
    extends InheritedNotifier<ActualizacionesController> {
  final bool habilitado;
  const AmbitoActualizaciones({
    super.key,
    required ActualizacionesController controlador,
    required super.child,
    this.habilitado = CicloVidaActualizaciones.habilitadoPorConfiguracion,
  }) : super(notifier: controlador);

  static bool estaHabilitado(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<AmbitoActualizaciones>()
            ?.habilitado ??
        false;
  }

  @override
  bool updateShouldNotify(covariant AmbitoActualizaciones oldWidget) {
    return habilitado != oldWidget.habilitado ||
        super.updateShouldNotify(oldWidget);
  }

  static ActualizacionesController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<AmbitoActualizaciones>()
        ?.notifier;
  }

  static ActualizacionesController of(BuildContext context) {
    final controlador = maybeOf(context);

    if (controlador == null) {
      throw StateError('Controlador de actualizaciones no disponible.');
    }

    return controlador;
  }
}

class CicloVidaActualizaciones extends StatefulWidget {
  static const habilitadoPorConfiguracion = bool.fromEnvironment(
    'NEUROMEDX_ACTUALIZACIONES_AUTOMATICAS',
    defaultValue: false,
  );

  final Widget child;
  final bool habilitado;

  final ActualizacionesController Function()? crearControlador;

  const CicloVidaActualizaciones({
    super.key,
    required this.child,
    this.habilitado = habilitadoPorConfiguracion,
    this.crearControlador,
  });

  @override
  State<CicloVidaActualizaciones> createState() =>
      _CicloVidaActualizacionesState();
}

class _CicloVidaActualizacionesState extends State<CicloVidaActualizaciones>
    with WidgetsBindingObserver {
  late final ActualizacionesController _controlador;

  bool _recuperacionIntentada = false;
  bool _recuperacionEnCurso = false;

  @override
  void initState() {
    super.initState();

    _controlador =
        widget.crearControlador?.call() ?? ActualizacionesController();

    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _consultarSiCorresponde();
    });
  }

  bool get _puedeConsultar {
    if (!mounted || !widget.habilitado) {
      return false;
    }

    final estado = WidgetsBinding.instance.lifecycleState;

    return estado == null || estado == AppLifecycleState.resumed;
  }

  void _consultarSiCorresponde() {
    if (!_puedeConsultar || _recuperacionEnCurso) {
      return;
    }

    unawaited(_prepararYConsultar());
  }

  Future<void> _prepararYConsultar() async {
    if (!_puedeConsultar || _recuperacionEnCurso) {
      return;
    }

    _recuperacionEnCurso = true;

    try {
      await _controlador.recuperarInstalacion();
    } catch (_) {
      debugPrint('NeuroMedX: recuperacion de instalacion no completada.');
    } finally {
      _recuperacionEnCurso = false;
    }

    if (!_puedeConsultar || _controlador.instalacionActiva) {
      return;
    }

    if (!_recuperacionIntentada) {
      _recuperacionIntentada = true;
      _recuperacionEnCurso = true;

      try {
        await _controlador.recuperarDescargasHuerfanas();
      } catch (_) {
        debugPrint(
          'NeuroMedX: recuperacion de archivos temporales no completada.',
        );
      } finally {
        _recuperacionEnCurso = false;
      }
    }

    // La aplicacion pudo cerrarse, pasar a segundo plano
    // o deshabilitar el actualizador durante la recuperacion.
    if (!_puedeConsultar) {
      return;
    }

    try {
      await _controlador.consultarAutomaticamente();
    } catch (_) {
      debugPrint('NeuroMedX: consulta automatica no completada.');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _consultarSiCorresponde();
    }
  }

  @override
  void didUpdateWidget(covariant CicloVidaActualizaciones oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!oldWidget.habilitado && widget.habilitado) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        _consultarSiCorresponde();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AmbitoActualizaciones(
      controlador: _controlador,
      habilitado: widget.habilitado,
      child: widget.child,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _controlador.dispose();

    super.dispose();
  }
}
