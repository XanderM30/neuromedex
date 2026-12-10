import 'package:flutter/material.dart';

import '../services/autorizacion_sesion_service.dart';

class ProteccionRutaPrivada extends StatefulWidget {
  const ProteccionRutaPrivada({
    super.key,
    required this.builder,
    required this.alBloquear,
    this.uidEsperado,
  });

  final WidgetBuilder builder;

  final VoidCallback alBloquear;

  final String? uidEsperado;

  @override
  State<ProteccionRutaPrivada> createState() => _ProteccionRutaPrivadaState();
}

class _ProteccionRutaPrivadaState extends State<ProteccionRutaPrivada> {
  final _autorizacion = AutorizacionSesionService.instancia;

  bool _redireccionPendiente = false;

  bool get _permitida {
    final uid = _autorizacion.uidAutorizado;

    return uid != null &&
        _autorizacion.permite(uid) &&
        (widget.uidEsperado == null || widget.uidEsperado == uid);
  }

  void _programarRedireccion() {
    if (_redireccionPendiente ||
        _autorizacion.cierrePendiente ||
        _autorizacion.validando ||
        _permitida) {
      return;
    }

    _redireccionPendiente = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _redireccionPendiente = false;

      if (!mounted ||
          _autorizacion.cierrePendiente ||
          _autorizacion.validando ||
          _permitida) {
        return;
      }

      if (ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      widget.alBloquear();
    });
  }

  Widget _pantallaBloqueada() {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFE0F2F1),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_autorizacion.validando)
                    const CircularProgressIndicator(color: Color(0xFF009688))
                  else
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 48,
                      color: Color(0xFF00796B),
                    ),
                  const SizedBox(height: 20),
                  Text(
                    _autorizacion.validando
                        ? 'Validando sesi\u00f3n...'
                        : 'Acceso protegido',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF004D40),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Debemos comprobar tu identidad '
                    'antes de continuar.',
                    textAlign: TextAlign.center,
                  ),
                  if (!_autorizacion.validando) ...[
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _programarRedireccion,
                      child: const Text('Continuar'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _autorizacion,
      builder: (context, _) {
        final uid = _autorizacion.uidAutorizado;

        if (uid == null || !_permitida) {
          _programarRedireccion();

          return _pantallaBloqueada();
        }

        return PopScope(
          canPop: !_autorizacion.cierrePendiente,
          child: KeyedSubtree(
            key: ValueKey<String>(uid),
            child: Builder(builder: widget.builder),
          ),
        );
      },
    );
  }
}
