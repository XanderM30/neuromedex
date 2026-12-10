import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'api_fcm_service.dart';
import 'autorizacion_sesion_service.dart';
import 'instalacion_fcm_service.dart';
import 'notificaciones_nativas_service.dart';
import 'token_fcm_service.dart';

class VinculacionFcmService {
  VinculacionFcmService._();

  static final instancia = VinculacionFcmService._();

  static const _clave = 'neuromedx.fcm.vinculacion.v1';

  final _preferencias = SharedPreferencesAsync();
  final _autorizacion = AutorizacionSesionService.instancia;
  final _tokens = TokenFcmService.instancia;
  final _api = ApiFcmService.instancia;
  final _nativas = NotificacionesNativasService.instancia;

  Future<void> _cola = Future<void>.value();

  Future<T> _serializar<T>(Future<T> Function() operacion) {
    final siguiente = _cola.then((_) => operacion());

    _cola = siguiente.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return siguiente;
  }

  Future<Map<String, dynamic>?> _leer() async {
    final texto = await _preferencias.getString(_clave);

    if (texto == null) return null;

    final datos = jsonDecode(texto);

    if (datos is! Map<String, dynamic> ||
        datos['uid'] is! String ||
        datos['instalacion_id'] is! String ||
        !InstalacionFcmService.esValido(datos['instalacion_id'] as String)) {
      throw const FormatException('Vinculacion FCM no valida.');
    }

    return datos;
  }

  void _registrarCierre(String uid) {
    _autorizacion.verificarAutorizacion(uid);

    _autorizacion.registrarRecursoCierre(this, () => desactivar(uid));
  }

  Future<void> activar(String uid) {
    _registrarCierre(uid);

    return _serializar(() async {
      _autorizacion.verificarAutorizacion(uid);

      final anterior = await _leer();

      if (anterior != null && anterior['uid'] != uid) {
        throw StateError('Existe una vinculacion de otra cuenta.');
      }

      final permitido = await _nativas.solicitarPermiso(uidEsperado: uid);

      if (!permitido) {
        throw StateError('Permiso de notificaciones no concedido.');
      }

      await _vincular(uid);
    });
  }

  Future<void> restaurar(String uid) {
    _registrarCierre(uid);

    return _serializar(() async {
      final datos = await _leer();

      if (datos == null) {
        _autorizacion.retirarRecursoCierre(this);
        return;
      }

      if (datos['uid'] != uid) {
        throw StateError('La vinculacion pertenece a otra cuenta.');
      }

      if (!await _nativas.consultarPermiso(uidEsperado: uid)) {
        await _desactivarInternamente(uid);
        return;
      }

      await _vincular(uid);
    });
  }

  Future<void> _vincular(String uid) async {
    _autorizacion.verificarAutorizacion(uid);

    await _tokens.detenerSupervision();

    final existente = await _leer();

    if (existente != null && existente['uid'] != uid) {
      throw StateError('Propietario FCM incorrecto.');
    }

    final id =
        existente?['instalacion_id'] as String? ??
        InstalacionFcmService.instancia.generarIdentificador();

    await _preferencias.setString(
      _clave,
      jsonEncode({'uid': uid, 'instalacion_id': id}),
    );

    final token = await _tokens.obtenerToken(
      uidEsperado: uid,
      consentimiento: true,
    );

    EstadoInstalacionFcm? estado;

    try {
      estado = await _api.consultarEstado(uidEsperado: uid, instalacionId: id);
    } on ApiHttpException catch (error) {
      if (error.codigo != 404) rethrow;
    }

    if (estado == null) {
      await _api.registrar(
        uidEsperado: uid,
        instalacionId: id,
        token: token,
        consentimiento: true,
      );
    } else {
      if (!estado.activa) {
        throw StateError('Desactiva y vuelve a activar las notificaciones.');
      }

      await _api.renovar(
        uidEsperado: uid,
        instalacionId: id,
        versionVinculacion: estado.versionVinculacion,
        token: token,
      );
    }

    _autorizacion.verificarAutorizacion(uid);

    await _tokens.supervisarRenovacion(
      uidEsperado: uid,
      consentimiento: true,
      alRenovar: (nuevoToken) async {
        final actual = await _api.consultarEstado(
          uidEsperado: uid,
          instalacionId: id,
        );

        if (!actual.activa) {
          throw StateError('Vinculacion FCM no vigente.');
        }

        await _api.renovar(
          uidEsperado: uid,
          instalacionId: id,
          versionVinculacion: actual.versionVinculacion,
          token: nuevoToken,
        );
      },
    );
  }

  Future<Map<String, dynamic>> _solicitarCierre({
    required String uid,
    required String metodo,
    required String ruta,
    Map<String, String>? parametros,
    Map<String, dynamic>? cuerpo,
  }) async {
    final usuario = FirebaseAuth.instance.currentUser;

    if (usuario == null || usuario.uid != uid || !usuario.emailVerified) {
      throw StateError('Identidad FCM no disponible.');
    }

    final token = await usuario.getIdToken();

    if (token == null ||
        token.isEmpty ||
        FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Identidad FCM no confirmada.');
    }

    final respuesta = await ApiService.solicitarClinica(
      metodo: metodo,
      ruta: ruta,
      idToken: token,
      parametros: parametros,
      cuerpo: cuerpo,
    );

    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('La identidad cambio.');
    }

    return respuesta;
  }

  Future<void> desactivar(String uid) {
    return _serializar(() => _desactivarInternamente(uid));
  }

  Future<void> _desactivarInternamente(String uid) async {
    await _tokens.detenerSupervision();

    final datos = await _leer();

    if (datos == null) {
      _autorizacion.retirarRecursoCierre(this);
      return;
    }

    if (datos['uid'] != uid || FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Propietario FCM incorrecto.');
    }

    final id = datos['instalacion_id'] as String;

    // Invalidar primero el token del dispositivo.
    await _tokens.eliminarTokenLocal();

    Map<String, dynamic>? respuesta;

    try {
      respuesta = await _solicitarCierre(
        uid: uid,
        metodo: 'GET',
        ruta: '/notificaciones/fcm/estado',
        parametros: {'instalacion_id': id},
      );
    } on ApiHttpException catch (error) {
      if (error.codigo != 404) rethrow;
    }

    if (respuesta != null) {
      final estado = EstadoInstalacionFcm.fromJson(respuesta, id);

      if (estado.estado != 'revocada') {
        final resultado = await _solicitarCierre(
          uid: uid,
          metodo: 'POST',
          ruta: '/notificaciones/fcm/desvincular',
          cuerpo: {
            'instalacion_id': id,
            'version_vinculacion': estado.versionVinculacion,
          },
        );

        final confirmado = EstadoInstalacionFcm.fromJson(resultado, id);

        if (confirmado.estado != 'revocada' || confirmado.vigente) {
          throw StateError('Desvinculacion FCM no confirmada.');
        }
      }
    }

    await _preferencias.remove(_clave);

    if (await _preferencias.getString(_clave) != null) {
      throw StateError('No fue posible eliminar la vinculacion.');
    }

    _autorizacion.retirarRecursoCierre(this);
  }

  Future<void> restaurarSinInterrumpir(String uid) async {
    try {
      if (!_tokens.compatible) return;

      await restaurar(uid);
    } catch (_) {
      debugPrint('Notificaciones FCM pendientes de sincronizacion.');
    }
  }
}
