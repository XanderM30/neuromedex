import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/notificaciones_service.dart';
import '../services/sesion_paciente_service.dart';

class CampanaNotificaciones extends StatefulWidget {
  const CampanaNotificaciones({super.key});

  @override
  State<CampanaNotificaciones> createState() => _CampanaNotificacionesState();
}

class _CampanaNotificacionesState extends State<CampanaNotificaciones>
    with WidgetsBindingObserver {
  final _servicio = NotificacionesService();
  final _sesion = SesionPacienteService();

  StreamSubscription<User?>? _suscripcion;
  Timer? _temporizador;

  String? _uid;
  String? _usuarioId;

  int? _cantidad;

  bool _ocupado = false;
  bool _abriendo = false;
  bool _activa = true;
  bool _invalidada = false;

  bool get _sesionValida =>
      !_invalidada &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  bool get _visible =>
      mounted &&
      _activa &&
      !_abriendo &&
      TickerMode.valuesOf(context).enabled &&
      ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    try {
      _uid = _sesion.obtenerUid();

      _suscripcion = FirebaseAuth.instance.userChanges().listen((usuario) {
        if (usuario?.uid != _uid || usuario?.emailVerified != true) {
          _invalidar();
        }
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _actualizar();
        }
      });

      _temporizador = Timer.periodic(const Duration(seconds: 30), (_) {
        if (_visible) {
          _actualizar();
        }
      });
    } catch (_) {
      _invalidada = true;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _activa = state == AppLifecycleState.resumed;

    if (!_activa && mounted) {
      setState(() => _cantidad = null);
    }

    if (_visible) {
      _actualizar();
    }
  }

  void _invalidar() {
    if (!mounted || _invalidada) return;

    _temporizador?.cancel();

    setState(() {
      _invalidada = true;
      _cantidad = null;
      _usuarioId = null;
    });
  }

  Future<void> _actualizar() async {
    if (!_visible || !_sesionValida || _ocupado) return;

    _ocupado = true;

    try {
      final usuarioId =
          _usuarioId ?? await _servicio.obtenerUsuarioId(uidEsperado: _uid!);

      if (!_visible || !_sesionValida) return;

      final resultado = await _servicio.contarNoLeidas(
        uidEsperado: _uid!,
        usuarioIdEsperado: usuarioId,
      );

      if (!_visible || !_sesionValida) return;

      setState(() {
        _usuarioId = usuarioId;
        _cantidad = resultado.noLeidas;
      });
    } catch (_) {
      if (mounted && _sesionValida) {
        setState(() => _cantidad = null);
      }
    } finally {
      _ocupado = false;
    }
  }

  Future<void> _abrir() async {
    if (!_sesionValida || _abriendo) return;

    setState(() => _abriendo = true);

    try {
      await Navigator.of(context).pushNamed('/notificaciones');
    } finally {
      if (mounted) {
        setState(() => _abriendo = false);

        if (_sesionValida) {
          await _actualizar();
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _temporizador?.cancel();
    _suscripcion?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_sesionValida) {
      return const SizedBox.shrink();
    }

    final cantidad = _cantidad;

    return IconButton(
      tooltip: cantidad == null
          ? 'Notificaciones'
          : 'Notificaciones: $cantidad sin leer',
      onPressed: _abriendo ? null : _abrir,
      icon: Badge(
        isLabelVisible: cantidad != null && cantidad > 0,
        backgroundColor: Colors.red.shade700,
        label: Text(
          cantidad == null
              ? ''
              : cantidad > 99
              ? '99+'
              : '$cantidad',
        ),
        child: Icon(
          Icons.notifications_outlined,
          color: Colors.teal.shade800,
          size: 28,
        ),
      ),
    );
  }
}
