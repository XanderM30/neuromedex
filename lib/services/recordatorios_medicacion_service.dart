import 'dart:async';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'autorizacion_sesion_service.dart';
import 'notificaciones_nativas_service.dart';

class RecordatoriosMedicacionService {
  RecordatoriosMedicacionService._();

  static final instancia = RecordatoriosMedicacionService._();

  static const _canal = 'neuromedx_medicamentos_v1';

  static const _clave = 'neuromedx.recordatorios.propietario.v1';

  static const _base = 710000;
  static const _limite = _base + 1440;

  final _notificaciones = AwesomeNotifications();

  final _preferencias = SharedPreferencesAsync();

  final _autorizacion = AutorizacionSesionService.instancia;

  final _nativas = NotificacionesNativasService.instancia;

  Future<void> _cola = Future<void>.value();

  bool get compatible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<T> _serializar<T>(Future<T> Function() operacion) {
    final siguiente = _cola.then((_) => operacion());

    _cola = siguiente.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return siguiente;
  }

  bool _esRecordatorio(int? id) => id != null && id >= _base && id < _limite;

  Future<List<int>> _listarIds() async {
    final programadas = await _notificaciones.listScheduledNotifications();

    final ids = <int>{};

    for (final aviso in programadas) {
      final id = aviso.content?.id;

      if (id != null && _esRecordatorio(id)) {
        ids.add(id);
      }
    }

    return ids.toList()..sort();
  }

  Future<void> _cancelarTodos() async {
    final ids = await _listarIds();

    for (final id in ids) {
      await _notificaciones.cancel(id);
    }

    // Eliminar tambien los avisos ya mostrados.
    await _notificaciones.dismissNotificationsByChannelKey(_canal);

    if ((await _listarIds()).isNotEmpty) {
      throw StateError('Existen recordatorios pendientes.');
    }
  }

  Future<void> _preparar(String uid) async {
    _autorizacion.verificarAutorizacion(uid);

    if (!compatible) {
      throw UnsupportedError('Recordatorios disponibles en Android.');
    }

    await _nativas.inicializar();

    final propietario = await _preferencias.getString(_clave);

    if (propietario != uid) {
      await _cancelarTodos();

      _autorizacion.verificarAutorizacion(uid);

      await _preferencias.setString(_clave, uid);
    }

    _autorizacion.verificarAutorizacion(uid);
  }

  void registrarCierre(String uid) {
    if (!compatible) return;

    _autorizacion.verificarAutorizacion(uid);

    _autorizacion.registrarRecursoCierre(this, () => cerrarSesion(uid));
  }

  Future<void> restaurar(String uid) async {
    if (!compatible) return;

    try {
      registrarCierre(uid);

      await _serializar(() => _preparar(uid));
    } catch (_) {
      debugPrint('Recordatorios pendientes de restauracion.');
    }
  }

  Future<List<int>> listar(String uid) {
    registrarCierre(uid);

    return _serializar(() async {
      await _preparar(uid);

      final ids = await _listarIds();

      _autorizacion.verificarAutorizacion(uid);

      return ids.map((id) => id - _base).toList();
    });
  }

  Future<void> agregar({
    required String uid,
    required int hora,
    required int minuto,
  }) {
    registrarCierre(uid);

    return _serializar(() async {
      if (hora < 0 || hora > 23 || minuto < 0 || minuto > 59) {
        throw ArgumentError('Horario no valido.');
      }

      await _preparar(uid);

      final permiso = await _nativas.solicitarPermiso(uidEsperado: uid);

      if (!permiso) {
        throw StateError('Permiso de notificaciones no concedido.');
      }

      final id = _base + hora * 60 + minuto;

      final existentes = await _listarIds();

      if (existentes.contains(id)) {
        return;
      }

      if (existentes.length >= 20) {
        throw StateError('Limite de recordatorios alcanzado.');
      }

      final zona = await _notificaciones.getLocalTimeZoneIdentifier();

      _autorizacion.verificarAutorizacion(uid);

      final creado = await _notificaciones.createNotification(
        content: NotificationContent(
          id: id,
          channelKey: _canal,
          title: 'NeuroMedX',
          body: 'Tienes un recordatorio programado.',
          notificationLayout: NotificationLayout.Default,
        ),
        schedule: NotificationCalendar(
          hour: hora,
          minute: minuto,
          second: 0,
          millisecond: 0,
          timeZone: zona,
          repeats: true,
          preciseAlarm: false,
          allowWhileIdle: true,
        ),
      );

      if (!creado) {
        throw StateError('No se pudo programar el recordatorio.');
      }

      if (!_autorizacion.permite(uid)) {
        await _notificaciones.cancel(id);

        throw StateError('La sesion ya no esta autorizada.');
      }

      if (!(await _listarIds()).contains(id)) {
        throw StateError('No se pudo confirmar la programacion.');
      }
    });
  }

  Future<void> eliminar({required String uid, required int minutos}) {
    registrarCierre(uid);

    return _serializar(() async {
      await _preparar(uid);

      final id = _base + minutos;

      if (!_esRecordatorio(id)) {
        throw ArgumentError('Recordatorio no valido.');
      }

      await _notificaciones.cancel(id);

      if ((await _listarIds()).contains(id)) {
        throw StateError('No se pudo cancelar el recordatorio.');
      }

      _autorizacion.verificarAutorizacion(uid);
    });
  }

  Future<void> cerrarSesion(String uid) {
    return _serializar(() async {
      final propietario = await _preferencias.getString(_clave);

      if (propietario != null && propietario != uid) {
        throw StateError('Propietario de recordatorios incorrecto.');
      }

      await _cancelarTodos();

      await _preferencias.remove(_clave);

      _autorizacion.retirarRecursoCierre(this);
    });
  }
}
