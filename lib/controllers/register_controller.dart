import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/api_service.dart';

class RegisterController {
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  RegisterController({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  // ============================================================
  // 1. CREAR CUENTA Y ENVIAR VERIFICACION
  // ============================================================

  Future<Map<String, dynamic>> registrarPaciente({
    required String nombre,
    required String apellido,
    required String correo,
    required String password,
  }) async {
    final nombreLimpio = nombre.trim();
    final apellidoLimpio = apellido.trim();
    final correoLimpio = correo.trim();

    if (nombreLimpio.isEmpty ||
        apellidoLimpio.isEmpty ||
        correoLimpio.isEmpty ||
        password.isEmpty) {
      throw Exception('Todos los campos son obligatorios.');
    }

    UserCredential credencial;

    try {
      credencial = await _auth.createUserWithEmailAndPassword(
        email: correoLimpio,
        password: password,
      );
    } on FirebaseAuthException catch (error) {
      if (error.code != 'email-already-in-use') {
        throw Exception(_traducirErrorFirebase(error));
      }

      // Recuperar una cuenta existente para completar
      // un registro que pudo quedar pendiente.
      try {
        credencial = await _auth.signInWithEmailAndPassword(
          email: correoLimpio,
          password: password,
        );
      } on FirebaseAuthException catch (loginError) {
        throw Exception(_traducirErrorFirebase(loginError));
      }
    }

    final usuario = credencial.user;

    if (usuario == null) {
      throw Exception('No fue posible obtener la cuenta de Firebase.');
    }

    await usuario.reload();

    final usuarioActualizado = _auth.currentUser;

    if (usuarioActualizado == null) {
      throw Exception('No fue posible actualizar la cuenta.');
    }

    // Si el correo ya estaba verificado, se puede
    // completar un registro que quedó interrumpido.
    if (usuarioActualizado.emailVerified) {
      return _finalizarRegistro(
        usuario: usuarioActualizado,
        nombre: nombreLimpio,
        apellido: apellidoLimpio,
      );
    }

    // Enviar correo de verificación.
    await usuarioActualizado.sendEmailVerification();

    return {
      'estado': 'verificacion_pendiente',
      'mensaje': 'Te enviamos un correo para verificar tu cuenta.',
      'correo': correoLimpio,
    };
  }

  // ============================================================
  // 2. REENVIAR CORREO DE VERIFICACION
  // ============================================================

  Future<void> reenviarVerificacion() async {
    final usuario = _auth.currentUser;

    if (usuario == null) {
      throw Exception(
        'No existe una sesión de registro. Vuelve a iniciar el registro.',
      );
    }

    await usuario.reload();

    final usuarioActualizado = _auth.currentUser;

    if (usuarioActualizado == null) {
      throw Exception('No fue posible actualizar la cuenta.');
    }

    if (usuarioActualizado.emailVerified) {
      throw Exception('Tu correo ya está verificado. Puedes continuar.');
    }

    try {
      await usuarioActualizado.sendEmailVerification();
    } on FirebaseAuthException catch (error) {
      throw Exception(_traducirErrorFirebase(error));
    }
  }

  // ============================================================
  // 3. CONFIRMAR VERIFICACION Y REGISTRAR EN POSTGRESQL
  // ============================================================

  Future<Map<String, dynamic>> confirmarVerificacion({
    required String nombre,
    required String apellido,
  }) async {
    final usuario = _auth.currentUser;

    if (usuario == null) {
      throw Exception('La sesión de registro expiró. Vuelve a iniciar sesión.');
    }

    // Consultar el estado actualizado en Firebase.
    await usuario.reload();

    final usuarioActualizado = _auth.currentUser;

    if (usuarioActualizado == null) {
      throw Exception('No fue posible actualizar la cuenta.');
    }

    if (!usuarioActualizado.emailVerified) {
      return {
        'estado': 'verificacion_pendiente',
        'mensaje': 'Todavía no hemos recibido la verificación del correo.',
      };
    }

    return _finalizarRegistro(
      usuario: usuarioActualizado,
      nombre: nombre.trim(),
      apellido: apellido.trim(),
    );
  }

  // ============================================================
  // 4. REGISTRO DEFINITIVO EN FASTAPI Y FIRESTORE
  // ============================================================

  Future<Map<String, dynamic>> _finalizarRegistro({
    required User usuario,
    required String nombre,
    required String apellido,
  }) async {
    if (!usuario.emailVerified) {
      throw Exception('El correo electrónico no está verificado.');
    }

    // Obtener token actualizado de Firebase.
    final token = await usuario.getIdToken(true);

    if (token == null || token.isEmpty) {
      throw Exception('No fue posible obtener el token de Firebase.');
    }

    // Registrar paciente en PostgreSQL.
    final resultado = await ApiService.registrarPaciente(
      idToken: token,
      nombre: nombre,
      apellido: apellido,
    );

    // Guardar información complementaria en Firestore.
    await _firestore.collection('users').doc(usuario.uid).set({
      'uid': usuario.uid,
      'nombre': nombre,
      'apellido': apellido,
      'correo': usuario.email,
      'rol': 'paciente',
      'fecha_registro': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // Cerrar sesión únicamente después de completar el registro.
    await _auth.signOut();

    return resultado;
  }

  // ============================================================
  // 5. TRADUCIR ERRORES DE FIREBASE
  // ============================================================

  String _traducirErrorFirebase(FirebaseAuthException error) {
    switch (error.code) {
      case 'network-request-failed':
        return 'No hay conexión a Internet.';

      case 'email-already-in-use':
        return 'Este correo ya está registrado.';

      case 'invalid-email':
        return 'El correo electrónico no es válido.';

      case 'weak-password':
        return 'La contraseña es demasiado débil.';

      case 'wrong-password':
      case 'invalid-credential':
        return 'El correo o la contraseña son incorrectos.';

      case 'user-disabled':
        return 'Esta cuenta está desactivada.';

      case 'too-many-requests':
        return 'Demasiados intentos. Intenta más tarde.';

      default:
        return error.message ?? 'Error al registrar el usuario.';
    }
  }
}
