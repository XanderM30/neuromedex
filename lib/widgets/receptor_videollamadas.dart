import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/videollamada.dart';
import '../services/videollamadas_service.dart';
import '../services/autorizacion_sesion_service.dart';
import '../theme/neuromedx_theme.dart';

class ObservadorVideollamadas extends NavigatorObserver {
  final cambios = ValueNotifier<int>(0);

  String? _rutaActual;
  bool _notificacionProgramada = false;

  String? get rutaActual => _rutaActual;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    super.didChangeTop(topRoute, previousTopRoute);

    _rutaActual = topRoute.settings.name;

    if (_notificacionProgramada) return;

    _notificacionProgramada = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notificacionProgramada = false;
      cambios.value++;
    });
  }
}

class ReceptorVideollamadas extends StatefulWidget {
  const ReceptorVideollamadas({
    super.key,
    required this.navigatorKey,
    required this.observador,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final ObservadorVideollamadas observador;
  final Widget child;

  @override
  State<ReceptorVideollamadas> createState() => _ReceptorVideollamadasState();
}

class _ReceptorVideollamadasState extends State<ReceptorVideollamadas>
    with WidgetsBindingObserver {
  static const _intervalo = Duration(seconds: 5);

  static const _rutasPermitidas = <String>{
    '/main',
    '/home',
    '/profile',
    '/mensajes',
    '/notificaciones',
    '/reportes',
    '/expediente',
    '/mis-medicos',
  };

  final _servicio = VideollamadasService();

  final _autorizacion = AutorizacionSesionService.instancia;

  Timer? _temporizador;
  StreamSubscription<User?>? _suscripcion;

  String? _uid;
  String? _usuarioId;
  String? _error;

  VideollamadaActiva? _entrante;

  bool _visible = false;
  bool _consultando = false;
  bool _operando = false;
  bool _navegando = false;

  int _generacion = 0;

  bool get _rutaPermitida =>
      _rutasPermitidas.contains(widget.observador.rutaActual);

  bool get _habilitado {
    final usuario = FirebaseAuth.instance.currentUser;

    return mounted &&
        _visible &&
        _rutaPermitida &&
        _uid != null &&
        usuario != null &&
        usuario.uid == _uid &&
        usuario.emailVerified &&
        _autorizacion.permite(usuario.uid);
  }

  bool _vigente(int generacion) => _habilitado && generacion == _generacion;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _visible =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

    widget.observador.cambios.addListener(_cambioRuta);

    _autorizacion.addListener(_cambioAutorizacion);

    _suscripcion = FirebaseAuth.instance.userChanges().listen(
      _cambioUsuario,
      onError: (Object error) {
        _cambioUsuario(null);
      },
    );

    _temporizador = Timer.periodic(_intervalo, (_) => unawaited(_consultar()));
  }

  void _cambioAutorizacion() {
    if (!mounted) return;

    _generacion++;

    setState(() {
      _usuarioId = null;
      _entrante = null;
      _error = null;
    });

    if (_habilitado) {
      unawaited(_consultar());
    }
  }

  void _cambioUsuario(User? usuario) {
    if (!mounted) return;

    final nuevoUid = usuario != null && usuario.emailVerified
        ? usuario.uid
        : null;

    if (nuevoUid == _uid) return;

    _generacion++;

    setState(() {
      _uid = nuevoUid;
      _usuarioId = null;
      _entrante = null;
      _error = null;
    });

    unawaited(_consultar());
  }

  void _cambioRuta() {
    if (!mounted) return;

    _generacion++;

    setState(() {
      _entrante = null;
      _error = null;
    });

    unawaited(_consultar());
  }

  Future<void> _consultar() async {
    if (!_habilitado || _consultando || _operando || _navegando) {
      return;
    }

    _consultando = true;

    final generacion = _generacion;
    final uid = _uid!;

    try {
      _servicio.verificarSesion(uid);

      final usuarioId =
          _usuarioId ?? await _servicio.obtenerUsuarioId(uidEsperado: uid);

      if (!_vigente(generacion)) return;

      _usuarioId = usuarioId;

      final resultado = await _servicio.obtenerActivas(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
      );

      if (!_vigente(generacion)) return;

      _servicio.verificarSesion(uid);

      final ahora = DateTime.now().toUtc();

      final pendientes = resultado.videollamadas
          .where(
            (activa) =>
                activa.entrante &&
                activa.llamada.estado == EstadoVideollamada.pendiente &&
                activa.llamada.fechaExpiracion.isAfter(ahora),
          )
          .toList();

      pendientes.sort(
        (a, b) => a.llamada.fechaInicio.compareTo(b.llamada.fechaInicio),
      );

      final anterior = _entrante?.llamada.id;

      VideollamadaActiva? seleccionada;

      for (final activa in pendientes) {
        if (activa.llamada.id == anterior) {
          seleccionada = activa;
          break;
        }
      }

      if (seleccionada == null && pendientes.isNotEmpty) {
        seleccionada = pendientes.first;
      }

      setState(() {
        _entrante = seleccionada;
        _error = null;
      });
    } catch (_) {
      if (_vigente(generacion)) {
        setState(() {
          _entrante = null;
          _usuarioId = null;
          _error = null;
        });
      }
    } finally {
      _consultando = false;
    }
  }

  Future<void> _responder() async {
    if (!_habilitado || _operando || _navegando || _entrante == null) {
      return;
    }

    final navigator = widget.navigatorKey.currentState;

    if (navigator == null || !navigator.mounted) {
      return;
    }

    _generacion++;

    setState(() {
      _navegando = true;
      _entrante = null;
      _error = null;
    });

    try {
      await navigator.pushNamed('/videollamadas');
    } finally {
      if (mounted) {
        setState(() => _navegando = false);

        unawaited(_consultar());
      }
    }
  }

  Future<void> _rechazar() async {
    if (!_habilitado ||
        _operando ||
        _navegando ||
        _consultando ||
        _entrante == null ||
        _usuarioId == null) {
      return;
    }

    final activa = _entrante!;
    final uid = _uid!;
    final usuarioId = _usuarioId!;
    final generacion = ++_generacion;

    setState(() {
      _operando = true;
      _error = null;
    });

    try {
      _servicio.verificarSesion(uid);

      final actual = await _servicio.consultar(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
        contacto: activa.contacto,
        videollamadaId: activa.llamada.id,
      );

      if (!_vigente(generacion)) return;

      if (actual.estado != EstadoVideollamada.pendiente ||
          actual.esIniciador(usuarioId) ||
          !actual.fechaExpiracion.isAfter(DateTime.now().toUtc())) {
        setState(() => _entrante = null);
        return;
      }

      _servicio.verificarSesion(uid);

      await _servicio.cambiarEstado(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
        contacto: activa.contacto,
        llamada: actual,
        accion: AccionVideollamada.rechazar,
      );

      if (!_vigente(generacion)) return;

      setState(() => _entrante = null);
    } catch (_) {
      if (_vigente(generacion)) {
        setState(() {
          _error = 'No se pudo confirmar el rechazo.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _operando = false);

        unawaited(_consultar());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    _generacion++;

    setState(() {
      _visible = state == AppLifecycleState.resumed;
      _entrante = null;
      _error = null;
    });

    if (_visible) {
      unawaited(_consultar());
    }
  }

  Widget _aviso(VideollamadaActiva activa) {
    return Material(
      color: NeuroMedXColors.primary900,
      elevation: 8,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  radius: 24,
                  backgroundColor: NeuroMedXColors.primary700,
                  child: Icon(Icons.video_call_outlined, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Videollamada entrante',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      Text(
                        activa.contacto.nombreCompleto,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Tu cámara y micrófono permanecen desactivados.',
              style: TextStyle(
                color: NeuroMedXColors.secondarySurface,
                fontSize: 12,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Colors.white)),
            ],
            const SizedBox(height: 12),
            if (_operando)
              const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: NeuroMedXColors.error,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _rechazar,
                      icon: const Icon(Icons.call_end),
                      label: const Text('Rechazar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: NeuroMedXColors.primary600,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _responder,
                      icon: const Icon(Icons.videocam_outlined),
                      label: const Text('Responder'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activa = _entrante;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_habilitado && !_navegando && activa != null)
          Positioned(
            top: 0,
            left: 12,
            right: 12,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _aviso(activa),
              ),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _generacion++;

    _temporizador?.cancel();

    unawaited(_suscripcion?.cancel());

    widget.observador.cambios.removeListener(_cambioRuta);

    _autorizacion.removeListener(_cambioAutorizacion);

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }
}
