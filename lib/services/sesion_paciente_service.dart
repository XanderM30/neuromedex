import 'package:firebase_auth/firebase_auth.dart';

import 'api_service.dart';
import 'autorizacion_sesion_service.dart';

class SesionPacienteService {
  SesionPacienteService({FirebaseAuth? auth, bool requiereAutorizacion = true})
    : _auth = auth ?? FirebaseAuth.instance,
      _requiereAutorizacion = requiereAutorizacion;

  final FirebaseAuth _auth;

  final bool _requiereAutorizacion;

  String obtenerUid() {
    final usuario = _auth.currentUser;

    if (usuario == null) {
      throw Exception('Debes iniciar sesión para utilizar este servicio.');
    }

    if (!usuario.emailVerified) {
      throw Exception('Debes verificar tu correo electrónico.');
    }

    if (_requiereAutorizacion) {
      AutorizacionSesionService.instancia.verificarAutorizacion(usuario.uid);
    }

    return usuario.uid;
  }

  void verificarSesion(String uidEsperado) {
    if (obtenerUid() != uidEsperado) {
      throw Exception('La sesión cambió durante la operación.');
    }
  }

  Future<String> obtenerToken({
    required String uidEsperado,
    bool actualizar = false,
  }) async {
    verificarSesion(uidEsperado);

    final usuario = _auth.currentUser!;

    final token = await usuario.getIdToken(actualizar);

    verificarSesion(uidEsperado);

    if (token == null || token.trim().isEmpty) {
      throw Exception('No fue posible autenticar la sesión.');
    }

    return token;
  }

  Future<Map<String, dynamic>> obtenerPerfil() async {
    final uid = obtenerUid();

    final token = await obtenerToken(uidEsperado: uid);

    final respuesta = await ApiService.obtenerMiPerfil(token);

    verificarSesion(uid);

    final usuario = respuesta['usuario'];

    if (usuario is! Map<String, dynamic>) {
      throw Exception('El perfil recibido no es válido.');
    }

    if (usuario['rol'] != 'paciente') {
      throw Exception('Esta aplicación está destinada a pacientes.');
    }

    return usuario;
  }

  Future<Map<String, dynamic>> solicitar({
    required String metodo,
    required String ruta,
    required String uidEsperado,
    Map<String, dynamic>? cuerpo,
    Map<String, String>? parametros,
    List<int> codigosExitosos = const [200],
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final token = await obtenerToken(uidEsperado: uidEsperado);

    verificarSesion(uidEsperado);

    final respuesta = await ApiService.solicitarClinica(
      metodo: metodo,
      ruta: ruta,
      idToken: token,
      cuerpo: cuerpo,
      parametros: parametros,
      codigosExitosos: codigosExitosos,
      timeout: timeout,
    );

    verificarSesion(uidEsperado);

    return respuesta;
  }
}
