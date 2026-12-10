import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class VinculoPulseraService {
  static const _clave = 'neuromedx.pulsera.vinculo.v1';

  final SharedPreferencesAsync _preferencias = SharedPreferencesAsync();

  static String validarIdentificador(String identificador) {
    final valor = identificador.trim().toUpperCase();

    if (!RegExp(r'^[0-9A-F]{2}(:[0-9A-F]{2}){5}$').hasMatch(valor)) {
      throw const FormatException('Identificador Bluetooth no válido');
    }

    return valor;
  }

  Future<Map<String, dynamic>?> _leer() async {
    final texto = await _preferencias.getString(_clave);

    if (texto == null) return null;

    final datos = jsonDecode(texto);

    if (datos is! Map<String, dynamic> ||
        datos['version'] != 1 ||
        datos['uid'] is! String ||
        (datos['uid'] as String).isEmpty ||
        datos['dispositivo'] is! String) {
      throw const FormatException('Vinculación local no válida');
    }

    validarIdentificador(datos['dispositivo'] as String);

    return datos;
  }

  Future<String?> recuperar(String uid) async {
    if (uid.isEmpty) {
      throw StateError('Sesión no válida');
    }

    final datos = await _leer();

    if (datos == null) return null;

    if (datos['uid'] != uid) {
      throw StateError(
        'Existe una pulsera vinculada a otra cuenta. '
        'Utiliza la cuenta original para olvidarla.',
      );
    }

    return validarIdentificador(datos['dispositivo'] as String);
  }

  Future<void> guardar({
    required String uid,
    required String dispositivo,
  }) async {
    final anterior = await recuperar(uid);
    final identificador = validarIdentificador(dispositivo);

    if (anterior != null && anterior != identificador) {
      throw StateError('Primero debes olvidar la pulsera anterior.');
    }

    await _preferencias.setString(
      _clave,
      jsonEncode({'version': 1, 'uid': uid, 'dispositivo': identificador}),
    );
  }

  Future<void> olvidar(String uid) async {
    final anterior = await recuperar(uid);

    if (anterior != null) {
      await _preferencias.remove(_clave);
    }
  }
}
