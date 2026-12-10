import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/pulsera_controller.dart';
import '../services/recordatorios_medicacion_service.dart';
import '../services/vinculacion_fcm_service.dart';
import '../services/autorizacion_sesion_service.dart';

import 'home_screen.dart';
import 'monitoring_screen.dart';
import 'medication_screen.dart';
import 'profile_screen.dart';
import '../widgets/aviso_actualizaciones.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;

  bool _abriendoMensajes = false;

  static const _indiceMensajes = 3;
  static const _indicePerfil = 4;

  late final PulseraController _pulsera;

  bool _liberacionPulseraSolicitada = false;
  bool _pulseraLiberada = false;

  final _autorizacion = AutorizacionSesionService.instancia;

  StreamSubscription<User?>? _suscripcionSesion;

  StreamSubscription<RemoteMessage>? _suscripcionFcm;
  StreamSubscription<RemoteMessage>? _suscripcionAperturaFcm;

  bool _abriendoNotificaciones = false;

  bool get _fcmCompatible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _puedeRecibirFcm {
    final uid = _uidPaciente;

    return mounted && uid != null && _autorizacion.permite(uid);
  }

  late final String? _uidPaciente;

  late final List<Widget> _screens = [
    const HomeScreen(),
    MonitoringScreen(controller: _pulsera),
    const MedicationScreen(),
    const ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();

    final auth = FirebaseAuth.instance;
    final usuario = auth.currentUser;

    _uidPaciente =
        usuario != null &&
            usuario.emailVerified &&
            _autorizacion.permite(usuario.uid)
        ? usuario.uid
        : null;

    _pulsera = PulseraController(uidPaciente: _uidPaciente);

    if (_uidPaciente != null) {
      _autorizacion.registrarRecursoCierre(_pulsera, _cerrarPulseraConfirmada);
    }

    _autorizacion.addListener(_cambioAutorizacion);

    _suscripcionSesion = auth.userChanges().listen(
      (usuario) {
        if (_uidPaciente == null ||
            usuario == null ||
            usuario.uid != _uidPaciente ||
            !usuario.emailVerified) {
          unawaited(_cerrarPulsera());
        }
      },
      onError: (Object error) {
        unawaited(_cerrarPulsera());
      },
    );

    if (_uidPaciente == null) {
      unawaited(_cerrarPulsera());
    } else {
      unawaited(_pulsera.cargarVinculacion());

      _iniciarRecepcionFcm();

      unawaited(
        RecordatoriosMedicacionService.instancia.restaurar(_uidPaciente),
      );

      unawaited(
        VinculacionFcmService.instancia.restaurarSinInterrumpir(_uidPaciente),
      );
    }
  }

  void _iniciarRecepcionFcm() {
    if (!_fcmCompatible || !_puedeRecibirFcm) return;

    _suscripcionFcm = FirebaseMessaging.onMessage.listen(
      _mostrarAvisoFcm,
      onError: (Object error) {
        debugPrint('Recepcion FCM no disponible.');
      },
    );

    _suscripcionAperturaFcm = FirebaseMessaging.onMessageOpenedApp.listen(
      (mensaje) {
        if (_mensajeValido(mensaje)) {
          unawaited(_abrirNotificacionesFcm());
        }
      },
      onError: (Object error) {
        debugPrint('Apertura FCM no disponible.');
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_puedeRecibirFcm) {
        unawaited(_recuperarNotificacionInicial());
      }
    });
  }

  bool _mensajeValido(RemoteMessage mensaje) {
    final id = mensaje.data['notification_id'];

    return id is String &&
        id.length == 36 &&
        RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'
          r'[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
          r'[0-9a-fA-F]{12}$',
        ).hasMatch(id);
  }

  Future<void> _recuperarNotificacionInicial() async {
    try {
      final mensaje = await FirebaseMessaging.instance.getInitialMessage();

      if (!_puedeRecibirFcm || mensaje == null) return;

      if (_mensajeValido(mensaje)) {
        await _abrirNotificacionesFcm();
      }
    } catch (_) {
      debugPrint('Notificacion inicial no disponible.');
    }
  }

  void _mostrarAvisoFcm(RemoteMessage mensaje) {
    if (!_puedeRecibirFcm || !_mensajeValido(mensaje)) {
      return;
    }

    final colores = Theme.of(context).colorScheme;

    final mensajero = ScaffoldMessenger.maybeOf(context);

    if (mensajero == null) return;

    mensajero.hideCurrentSnackBar();

    mensajero.showSnackBar(
      SnackBar(
        backgroundColor: colores.primary,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        content: Row(
          children: [
            Icon(Icons.notifications_outlined, color: colores.onPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Tienes una nueva notificacion.',
                style: TextStyle(color: colores.onPrimary),
              ),
            ),
          ],
        ),
        action: SnackBarAction(
          label: 'Ver',
          textColor: colores.onPrimary,
          onPressed: () {
            unawaited(_abrirNotificacionesFcm());
          },
        ),
      ),
    );
  }

  Future<void> _abrirNotificacionesFcm() async {
    if (!_puedeRecibirFcm || _abriendoNotificaciones) {
      return;
    }

    _abriendoNotificaciones = true;

    try {
      await Navigator.of(context).pushNamed('/notificaciones');
    } finally {
      _abriendoNotificaciones = false;
    }
  }

  void _detenerRecepcionFcm() {
    unawaited(_suscripcionFcm?.cancel());
    unawaited(_suscripcionAperturaFcm?.cancel());

    _suscripcionFcm = null;
    _suscripcionAperturaFcm = null;
  }

  void _cambioAutorizacion() {
    if (!mounted) return;

    setState(() {});

    final uid = _uidPaciente;

    if (uid == null || !_autorizacion.permite(uid)) {
      _detenerRecepcionFcm();
      unawaited(_cerrarPulsera());
    }
  }

  Future<void> _cerrarPulseraConfirmada() async {
    await _pulsera.cerrar();

    _autorizacion.retirarRecursoCierre(_pulsera);

    if (_liberacionPulseraSolicitada && !_pulseraLiberada) {
      _pulseraLiberada = true;
      _pulsera.dispose();
    }
  }

  Future<void> _cerrarPulsera() async {
    try {
      await _cerrarPulseraConfirmada();
    } catch (_) {
      debugPrint('No se pudo completar el cierre BLE.');
    }
  }

  Future<void> _liberarPulsera() async {
    _liberacionPulseraSolicitada = true;

    try {
      await _cerrarPulseraConfirmada();
    } catch (_) {
      debugPrint('Liberacion BLE pendiente de reintento.');
    }
  }

  @override
  void dispose() {
    _autorizacion.removeListener(_cambioAutorizacion);

    _detenerRecepcionFcm();

    unawaited(_suscripcionSesion?.cancel());
    unawaited(_liberarPulsera());
    super.dispose();
  }

  int get _indicePantalla => _currentIndex == _indicePerfil ? 3 : _currentIndex;

  bool get _permiteActualizaciones {
    final uid = _uidPaciente;
    return mounted && uid != null && _autorizacion.permite(uid);
  }

  Future<void> _seleccionar(int index) async {
    if (_abriendoMensajes) return;

    if (index == _indiceMensajes) {
      setState(() => _abriendoMensajes = true);

      try {
        await Navigator.of(context).pushNamed('/mensajes');
      } finally {
        if (mounted) {
          setState(() => _abriendoMensajes = false);
        }
      }

      return;
    }

    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(index: _indicePantalla, children: _screens),
          ),
          if (_currentIndex == 0)
            AvisoActualizaciones(permiteAcceso: () => _permiteActualizaciones),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _seleccionar,
        selectedItemColor: Colors.teal,
        unselectedItemColor: Colors.grey,
        type: BottomNavigationBarType.fixed,
        selectedFontSize: 11,
        unselectedFontSize: 10,
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.home),
            label: 'Inicio',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.favorite),
            label: 'Monitoreo',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.medication),
            label: 'Medicaci\u00f3n',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_outline),
            label: 'Mensajes',
          ),
          BottomNavigationBarItem(
            icon: IndicadorActualizacionesPerfil(
              accesoPermitido: _permiteActualizaciones,
            ),
            label: 'Perfil',
          ),
        ],
      ),
    );
  }
}
