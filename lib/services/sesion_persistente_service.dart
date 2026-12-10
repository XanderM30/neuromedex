import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

import 'api_service.dart';
import 'sesion_paciente_service.dart';

enum EstadoSesionPersistente {
  autorizada,
  sinSesion,
  correoNoVerificado,
  invalida,
  noDisponible,
}

class ResultadoSesionPersistente {
  final EstadoSesionPersistente estado;
  final String? uid;
  final String mensaje;

  const ResultadoSesionPersistente({
    required this.estado,
    required this.mensaje,
    this.uid,
  });

  bool get autorizada => estado == EstadoSesionPersistente.autorizada;
}

class SesionPersistenteService {
  SesionPersistenteService({FirebaseAuth? auth})
    : _auth = auth ?? FirebaseAuth.instance {
    _sesion = SesionPacienteService(auth: _auth, requiereAutorizacion: false);
  }

  final FirebaseAuth _auth;

  late final SesionPacienteService _sesion;

  static const _timeout = Duration(seconds: 20);

  Future<ResultadoSesionPersistente>? _operacion;

  bool get validando => _operacion != null;

  Future<ResultadoSesionPersistente> recuperarSesion() async {
    final pendiente = _operacion;

    if (pendiente != null) {
      return pendiente;
    }

    final operacion = _validarSesion();

    _operacion = operacion;

    try {
      return await operacion;
    } finally {
      if (identical(_operacion, operacion)) {
        _operacion = null;
      }
    }
  }

  ResultadoSesionPersistente _sinSesion() {
    return const ResultadoSesionPersistente(
      estado: EstadoSesionPersistente.sinSesion,
      mensaje: 'Inicia sesi\u00f3n para continuar.',
    );
  }

  ResultadoSesionPersistente _invalida() {
    return const ResultadoSesionPersistente(
      estado: EstadoSesionPersistente.invalida,
      mensaje: 'La sesi\u00f3n ya no es v\u00e1lida.',
    );
  }

  ResultadoSesionPersistente _noDisponible() {
    return const ResultadoSesionPersistente(
      estado: EstadoSesionPersistente.noDisponible,
      mensaje:
          'No fue posible validar tu sesi\u00f3n. '
          'Comprueba tu conexi\u00f3n e int\u00e9ntalo nuevamente.',
    );
  }

  Future<Map<String, dynamic>> _consultarPerfil(String uid) async {
    for (var intento = 0; intento < 2; intento++) {
      _sesion.verificarSesion(uid);

      final token = await _sesion
          .obtenerToken(uidEsperado: uid, actualizar: true)
          .timeout(_timeout);

      _sesion.verificarSesion(uid);

      try {
        final respuesta = await ApiService.solicitarClinica(
          metodo: 'GET',
          ruta: '/pacientes/me',
          idToken: token,
          timeout: _timeout,
        ).timeout(_timeout);

        _sesion.verificarSesion(uid);

        return respuesta;
      } on ApiHttpException catch (error) {
        if (!error.noAutenticado || intento == 1) {
          rethrow;
        }

        _sesion.verificarSesion(uid);
      }
    }

    throw StateError('Validacion de perfil incompleta.');
  }

  Future<ResultadoSesionPersistente> _validarSesion() async {
    String? uidEsperado;

    try {
      // Esperar la restauracion inicial de Firebase.
      final usuario = await _auth.authStateChanges().first.timeout(_timeout);

      if (usuario == null) {
        return _sinSesion();
      }

      final uid = usuario.uid;
      uidEsperado = uid;

      if (_auth.currentUser?.uid != uid) {
        return _invalida();
      }

      // Actualizar el estado de la cuenta.
      await usuario.reload().timeout(_timeout);

      final actualizado = _auth.currentUser;

      if (actualizado == null || actualizado.uid != uid) {
        return _invalida();
      }

      if (!actualizado.emailVerified) {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.correoNoVerificado,
          mensaje: 'Debes verificar tu correo electr\u00f3nico.',
        );
      }

      final respuesta = await _consultarPerfil(uid);

      _sesion.verificarSesion(uid);

      final perfil = respuesta['usuario'];
      final paciente = respuesta['paciente'];

      if (perfil is! Map<String, dynamic>) {
        return _noDisponible();
      }

      if (perfil['rol'] != 'paciente') {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.invalida,
          mensaje:
              'Esta cuenta no est\u00e1 autorizada '
              'para utilizar la aplicaci\u00f3n de pacientes.',
        );
      }

      if (paciente is! Map<String, dynamic>) {
        return _noDisponible();
      }

      final usuarioId = perfil['id'];
      final pacienteId = paciente['id'];

      final formatoUuid = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'
        r'[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
        r'[0-9a-fA-F]{12}$',
      );

      if (usuarioId is! String ||
          !formatoUuid.hasMatch(usuarioId) ||
          pacienteId is! String ||
          !formatoUuid.hasMatch(pacienteId)) {
        return _noDisponible();
      }

      // La identidad y el estado activo son verificados
      // por la dependencia de autenticacion del backend.
      _sesion.verificarSesion(uid);

      return ResultadoSesionPersistente(
        estado: EstadoSesionPersistente.autorizada,
        uid: uid,
        mensaje: 'Sesi\u00f3n recuperada correctamente.',
      );
    } on ApiHttpException catch (error) {
      if (uidEsperado != null && _auth.currentUser?.uid != uidEsperado) {
        return _invalida();
      }

      if (error.noAutenticado) {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.invalida,
          mensaje:
              'No fue posible renovar tu sesi\u00f3n. '
              'Inicia sesi\u00f3n nuevamente.',
        );
      }

      if (error.noAutorizado) {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.invalida,
          mensaje:
              'Tu cuenta no est\u00e1 autorizada '
              'para acceder a este servicio.',
        );
      }

      if (error.codigo == 429) {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.noDisponible,
          mensaje:
              'Demasiadas solicitudes. '
              'Espera unos segundos antes de reintentar.',
        );
      }

      return _noDisponible();
    } on FirebaseAuthException catch (error) {
      if (const {
        'user-disabled',
        'user-not-found',
        'user-token-expired',
        'invalid-user-token',
      }.contains(error.code)) {
        return _invalida();
      }

      return _noDisponible();
    } on TimeoutException {
      return _noDisponible();
    } catch (_) {
      if (uidEsperado != null && _auth.currentUser?.uid != uidEsperado) {
        return _invalida();
      }

      return _noDisponible();
    }
  }
}
