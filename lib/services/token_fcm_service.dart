import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'autorizacion_sesion_service.dart';
import 'notificaciones_nativas_service.dart';
import 'sesion_paciente_service.dart';

class TokenFcmService {
  TokenFcmService._();

  static final instancia = TokenFcmService._();

  final _sesion = SesionPacienteService();

  final _autorizacion = AutorizacionSesionService.instancia;

  final _notificaciones = NotificacionesNativasService.instancia;

  Future<void> _cola = Future<void>.value();

  StreamSubscription<String>? _suscripcion;

  String? _uid;
  int? _generacionSesion;

  int _generacion = 0;

  bool get compatible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  bool get supervisando => _suscripcion != null;

  Future<T> _serializar<T>(Future<T> Function() operacion) {
    final siguiente = _cola.then((_) => operacion());

    _cola = siguiente.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return siguiente;
  }

  void _verificar(String uid, int generacionSesion, int generacion) {
    if (generacion != _generacion ||
        generacionSesion != _autorizacion.generacionSesion) {
      throw StateError('La operacion FCM ya no esta vigente.');
    }

    _sesion.verificarSesion(uid);
  }

  String _validarToken(String? token) {
    if (token == null ||
        token.isEmpty ||
        token.length > 2048 ||
        !token.codeUnits.every((codigo) => codigo >= 33 && codigo <= 126)) {
      throw const FormatException('Token FCM no valido.');
    }

    return token;
  }

  Future<String> obtenerToken({
    required String uidEsperado,
    required bool consentimiento,
  }) {
    if (!compatible) {
      return Future.error(
        UnsupportedError('FCM no disponible en esta plataforma.'),
      );
    }

    if (!consentimiento) {
      return Future.error(
        StateError('Las notificaciones no fueron autorizadas.'),
      );
    }

    _sesion.verificarSesion(uidEsperado);

    final generacion = _generacion;
    final generacionSesion = _autorizacion.generacionSesion;

    return _serializar(() async {
      _verificar(uidEsperado, generacionSesion, generacion);

      final permitido = await _notificaciones.consultarPermiso(
        uidEsperado: uidEsperado,
      );

      _verificar(uidEsperado, generacionSesion, generacion);

      if (!permitido) {
        throw StateError('Permiso de notificaciones no concedido.');
      }

      // Mantener desactivada la generacion automatica.
      await _fcm.setAutoInitEnabled(false);

      _verificar(uidEsperado, generacionSesion, generacion);

      final token = await _fcm.getToken();

      _verificar(uidEsperado, generacionSesion, generacion);

      return _validarToken(token);
    });
  }

  Future<void> supervisarRenovacion({
    required String uidEsperado,
    required bool consentimiento,
    required Future<void> Function(String token) alRenovar,
  }) {
    if (!compatible || !consentimiento) {
      return Future.error(StateError('Supervision FCM no autorizada.'));
    }

    _sesion.verificarSesion(uidEsperado);

    final generacion = _generacion;
    final generacionSesion = _autorizacion.generacionSesion;

    return _serializar(() async {
      _verificar(uidEsperado, generacionSesion, generacion);

      await _suscripcion?.cancel();
      _suscripcion = null;

      _verificar(uidEsperado, generacionSesion, generacion);

      final permitido = await _notificaciones.consultarPermiso(
        uidEsperado: uidEsperado,
      );

      _verificar(uidEsperado, generacionSesion, generacion);

      if (!permitido) {
        throw StateError('Permiso de notificaciones no concedido.');
      }

      _uid = uidEsperado;
      _generacionSesion = generacionSesion;

      _suscripcion = _fcm.onTokenRefresh.listen(
        (token) {
          unawaited(
            _procesarRenovacion(
              token,
              uidEsperado,
              generacionSesion,
              generacion,
              alRenovar,
            ),
          );
        },
        onError: (Object error, StackTrace stack) {
          debugPrint('No fue posible supervisar el token FCM.');
        },
      );
    });
  }

  Future<void> _procesarRenovacion(
    String token,
    String uid,
    int generacionSesion,
    int generacion,
    Future<void> Function(String token) alRenovar,
  ) async {
    try {
      await _serializar(() async {
        _verificar(uid, generacionSesion, generacion);

        if (_uid != uid || _generacionSesion != generacionSesion) {
          return;
        }

        final permitido = await _notificaciones.consultarPermiso(
          uidEsperado: uid,
        );

        _verificar(uid, generacionSesion, generacion);

        if (!permitido) return;

        await alRenovar(_validarToken(token));

        _verificar(uid, generacionSesion, generacion);
      });
    } catch (_) {
      debugPrint('Renovacion FCM no confirmada.');
    }
  }

  Future<void> detenerSupervision() {
    ++_generacion;

    _uid = null;
    _generacionSesion = null;

    return _serializar(() async {
      await _suscripcion?.cancel();
      _suscripcion = null;
    });
  }

  Future<void> eliminarTokenLocal() {
    ++_generacion;

    _uid = null;
    _generacionSesion = null;

    return _serializar(() async {
      await _suscripcion?.cancel();
      _suscripcion = null;

      if (!compatible) return;

      await _fcm.setAutoInitEnabled(false);

      await _fcm.deleteToken();
    });
  }
}
