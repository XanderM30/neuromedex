import 'package:firebase_auth/firebase_auth.dart';

import '../services/api_service.dart';
import '../services/autorizacion_sesion_service.dart';
import '../services/sesion_paciente_service.dart';

class SintomasController {
  SintomasController({FirebaseAuth? auth})
    : _sesion = SesionPacienteService(auth: auth);

  final SesionPacienteService _sesion;

  final _autorizacion = AutorizacionSesionService.instancia;

  void _verificarVigencia(String uid, int generacionSesion) {
    if (_autorizacion.generacionSesion != generacionSesion) {
      throw Exception('La sesi\u00f3n cambi\u00f3 durante la operaci\u00f3n.');
    }

    _sesion.verificarSesion(uid);
  }

  Future<Map<String, dynamic>> analizarSintomas(String texto) async {
    final textoLimpio = texto.trim();

    if (textoLimpio.isEmpty) {
      throw Exception('Introduce tus s\u00edntomas.');
    }

    if (textoLimpio.length > 2000) {
      throw Exception(
        'La descripci\u00f3n no debe superar los 2000 caracteres.',
      );
    }

    final uid = _sesion.obtenerUid();

    final generacionSesion = _autorizacion.generacionSesion;

    _verificarVigencia(uid, generacionSesion);

    final idToken = await _sesion.obtenerToken(uidEsperado: uid);

    _verificarVigencia(uid, generacionSesion);

    final respuesta = await ApiService.analizarSintomas(
      idToken: idToken,
      texto: textoLimpio,
    );

    _verificarVigencia(uid, generacionSesion);

    final resultado = respuesta['resultado'];

    if (resultado is! Map<String, dynamic>) {
      throw Exception('Respuesta incorrecta del servidor.');
    }

    return resultado;
  }
}
