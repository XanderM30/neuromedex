import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'autorizacion_sesion_service.dart';
import 'sesion_paciente_service.dart';

class CanalesNotificaciones {
  CanalesNotificaciones._();

  static const mensajes = 'neuromedx_mensajes_v1';
  static const solicitudes = 'neuromedx_solicitudes_v1';
  static const documentos = 'neuromedx_documentos_v1';
  static const videollamadas = 'neuromedx_videollamadas_v1';
  static const medicamentos = 'neuromedx_medicamentos_v1';
  static const pulsera = 'neuromedx_pulsera_avisos_v1';
  static const generales = 'neuromedx_generales_v1';

  static const todos = <String>{
    mensajes,
    solicitudes,
    documentos,
    videollamadas,
    medicamentos,
    pulsera,
    generales,
  };
}

class NotificacionesNativasService {
  NotificacionesNativasService._();

  static final instancia = NotificacionesNativasService._();

  final _notificaciones = AwesomeNotifications();
  final _sesion = SesionPacienteService();

  final _autorizacion = AutorizacionSesionService.instancia;

  bool _inicializado = false;

  Future<void>? _inicializacion;

  Future<bool>? _solicitudPermiso;

  bool get inicializado => _inicializado;

  bool get compatible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  NotificationChannel _canal({
    required String clave,
    required String nombre,
    required String descripcion,
    required NotificationImportance importancia,
    required bool sonido,
    bool vibracion = false,
  }) {
    return NotificationChannel(
      channelKey: clave,
      channelName: nombre,
      channelDescription: descripcion,
      importance: importancia,
      playSound: sonido,
      enableVibration: vibracion,
      enableLights: false,
      channelShowBadge: true,
      defaultColor: const Color(0xFF009688),
      defaultPrivacy: NotificationPrivacy.Secret,
    );
  }

  Future<void> inicializar() {
    if (!compatible || _inicializado) {
      return Future<void>.value();
    }

    return _inicializacion ??= _inicializarInternamente();
  }

  Future<void> _inicializarInternamente() async {
    try {
      final resultado = await _notificaciones.initialize(null, [
        _canal(
          clave: CanalesNotificaciones.mensajes,
          nombre: 'Mensajes',
          descripcion: 'Avisos de nuevos mensajes.',
          importancia: NotificationImportance.High,
          sonido: true,
          vibracion: true,
        ),
        _canal(
          clave: CanalesNotificaciones.solicitudes,
          nombre: 'Solicitudes',
          descripcion: 'Avisos de solicitudes de vinculacion.',
          importancia: NotificationImportance.Default,
          sonido: true,
        ),
        _canal(
          clave: CanalesNotificaciones.documentos,
          nombre: 'Reportes y documentos',
          descripcion: 'Avisos de nuevos documentos.',
          importancia: NotificationImportance.Default,
          sonido: true,
        ),
        _canal(
          clave: CanalesNotificaciones.videollamadas,
          nombre: 'Videollamadas',
          descripcion: 'Avisos de videollamadas entrantes.',
          importancia: NotificationImportance.High,
          sonido: true,
          vibracion: true,
        ),
        _canal(
          clave: CanalesNotificaciones.medicamentos,
          nombre: 'Recordatorios',
          descripcion: 'Recordatorios personales programados.',
          importancia: NotificationImportance.High,
          sonido: true,
          vibracion: true,
        ),
        _canal(
          clave: CanalesNotificaciones.pulsera,
          nombre: 'Avisos de pulsera',
          descripcion: 'Cambios de estado del dispositivo.',
          importancia: NotificationImportance.Default,
          sonido: false,
        ),
        _canal(
          clave: CanalesNotificaciones.generales,
          nombre: 'Notificaciones generales',
          descripcion: 'Avisos generales de NeuroMedX.',
          importancia: NotificationImportance.Default,
          sonido: false,
        ),
      ], debug: false);

      if (!resultado) {
        throw StateError('No se pudieron inicializar las notificaciones.');
      }

      _inicializado = true;
    } finally {
      _inicializacion = null;
    }
  }

  void _verificarSesion(String uid, int generacion) {
    if (_autorizacion.generacionSesion != generacion) {
      throw StateError('La sesion ya no esta vigente.');
    }

    _sesion.verificarSesion(uid);
  }

  Future<bool> consultarPermiso({required String uidEsperado}) async {
    _sesion.verificarSesion(uidEsperado);

    if (!compatible) return false;

    final generacion = _autorizacion.generacionSesion;

    await inicializar();

    _verificarSesion(uidEsperado, generacion);

    final permitido = await _notificaciones.isNotificationAllowed();

    _verificarSesion(uidEsperado, generacion);

    return permitido;
  }

  Future<bool> solicitarPermiso({required String uidEsperado}) async {
    _sesion.verificarSesion(uidEsperado);

    if (!compatible) return false;

    if (_solicitudPermiso != null) {
      throw StateError('Ya existe una solicitud de permiso en curso.');
    }

    final generacion = _autorizacion.generacionSesion;

    final operacion = _solicitarPermisoInternamente(uidEsperado, generacion);

    _solicitudPermiso = operacion;

    try {
      return await operacion;
    } finally {
      _solicitudPermiso = null;
    }
  }

  Future<bool> _solicitarPermisoInternamente(String uid, int generacion) async {
    await inicializar();

    _verificarSesion(uid, generacion);

    final permitido = await _notificaciones.isNotificationAllowed();

    _verificarSesion(uid, generacion);

    if (permitido) return true;

    await _notificaciones.requestPermissionToSendNotifications(
      permissions: [
        NotificationPermission.Alert,
        NotificationPermission.Sound,
        NotificationPermission.Vibration,
      ],
    );

    _verificarSesion(uid, generacion);

    final confirmado = await _notificaciones.isNotificationAllowed();

    _verificarSesion(uid, generacion);

    return confirmado;
  }
}
