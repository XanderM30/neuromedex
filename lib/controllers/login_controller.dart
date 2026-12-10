import 'package:firebase_auth/firebase_auth.dart';

import '../services/api_service.dart';
import '../services/autorizacion_sesion_service.dart';

class LoginController {
  final FirebaseAuth _auth;

  LoginController({FirebaseAuth? auth}) : _auth = auth ?? FirebaseAuth.instance;

  // ============================================================
  // INICIAR SESIÓN
  // ============================================================

  Future<Map<String, dynamic>> iniciarSesion({
    required String correo,
    required String password,
  }) async {
    final correoLimpio = correo.trim();

    if (correoLimpio.isEmpty || password.isEmpty) {
      throw Exception('Introduce tu correo y contraseña.');
    }

    try {
      // 1. Autenticar mediante Firebase.
      final credencial = await _auth.signInWithEmailAndPassword(
        email: correoLimpio,
        password: password,
      );

      final usuario = credencial.user;

      if (usuario == null) {
        throw Exception('No fue posible obtener el usuario.');
      }

      // 2. Actualizar la información de Firebase.
      await usuario.reload();

      final usuarioActualizado = _auth.currentUser;

      if (usuarioActualizado == null) {
        throw Exception('No fue posible actualizar la sesión.');
      }

      // 3. Comprobar la verificación del correo.
      if (!usuarioActualizado.emailVerified) {
        await _auth.signOut();

        return {
          'estado': 'correo_no_verificado',
          'mensaje': 'Debes verificar tu correo electrónico.',
        };
      }

      // 4. Obtener un token actualizado.
      final token = await usuarioActualizado.getIdToken(true);

      if (token == null || token.isEmpty) {
        throw Exception('No fue posible obtener la autenticación.');
      }

      // 5. Consultar el perfil en PostgreSQL.
      final respuesta = await ApiService.obtenerMiPerfil(token);

      final perfil = respuesta['usuario'];

      if (perfil is! Map<String, dynamic>) {
        throw Exception('No fue posible obtener el perfil.');
      }

      // 6. Permitir únicamente pacientes en la aplicación móvil.
      if (perfil['rol'] != 'paciente') {
        throw Exception('Esta aplicación está destinada a pacientes.');
      }

      // 7. Devolver el resultado.
      return {
        'estado': 'correcto',
        'mensaje': 'Inicio de sesión exitoso.',
        'usuario': perfil,
      };
    } on FirebaseAuthException catch (error) {
      await _auth.signOut();

      throw Exception(_traducirErrorFirebase(error));
    } catch (_) {
      await _auth.signOut();
      rethrow;
    }
  }

  // ============================================================
  // REENVIAR CORREO DE VERIFICACIÓN
  // ============================================================

  Future<void> reenviarVerificacion({
    required String correo,
    required String password,
  }) async {
    if (correo.trim().isEmpty || password.isEmpty) {
      throw Exception('Introduce tu correo y contraseña.');
    }

    try {
      final credencial = await _auth.signInWithEmailAndPassword(
        email: correo.trim(),
        password: password,
      );

      final usuario = credencial.user;

      if (usuario == null) {
        throw Exception('No fue posible obtener el usuario.');
      }

      await usuario.reload();

      final usuarioActualizado = _auth.currentUser;

      if (usuarioActualizado == null) {
        throw Exception('No fue posible actualizar el usuario.');
      }

      if (usuarioActualizado.emailVerified) {
        throw Exception('Tu correo ya está verificado. Inicia sesión.');
      }

      await usuarioActualizado.sendEmailVerification();
    } on FirebaseAuthException catch (error) {
      throw Exception(_traducirErrorFirebase(error));
    } finally {
      await _auth.signOut();
    }
  }

  // ============================================================
  // RECUPERAR CONTRASEÑA
  // ============================================================

  Future<void> recuperarPassword(String correo) async {
    final correoLimpio = correo.trim();

    if (correoLimpio.isEmpty) {
      throw Exception('Introduce tu correo electrónico.');
    }

    try {
      await _auth.sendPasswordResetEmail(email: correoLimpio);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found') {
        return;
      }

      throw Exception(_traducirErrorFirebase(error));
    }
  }

  // ============================================================
  // TRADUCCIÓN DE ERRORES
  // ============================================================

  String _traducirErrorFirebase(FirebaseAuthException error) {
    switch (error.code) {
      case 'network-request-failed':
        return 'No hay conexión a Internet.';

      case 'invalid-email':
        return 'El correo electrónico no es válido.';

      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'El correo o la contraseña son incorrectos.';

      case 'user-disabled':
        return 'Esta cuenta está desactivada.';

      case 'too-many-requests':
        return 'Demasiados intentos. Intenta más tarde.';

      case 'user-token-expired':
      case 'invalid-user-token':
        return 'La sesión ha expirado. Inicia sesión nuevamente.';

      case 'operation-not-allowed':
        return 'Este método de autenticación no está disponible.';

      default:
        return 'No fue posible completar la autenticación.';
    }
  }
  // ============================================================
  // CERRAR SESIÓN
  // ============================================================

  Future<void> cerrarSesion() async {
    if (!identical(_auth, FirebaseAuth.instance)) {
      throw StateError(
        'El cierre requiere la instancia principal de Firebase.',
      );
    }

    await AutorizacionSesionService.instancia.cerrarSesion();
  }
}
