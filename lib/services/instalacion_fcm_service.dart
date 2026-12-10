import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

class InstalacionFcmService {
  InstalacionFcmService._();

  static final instancia = InstalacionFcmService._();

  static const _clave = 'neuromedx.fcm.instalacion.v1';

  static final _formatoUuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
    r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final _preferencias = SharedPreferencesAsync();

  Future<String>? _operacion;

  String generarIdentificador() => _generarUuid();

  String _generarUuid() {
    final aleatorio = Random.secure();

    final bytes = List<int>.generate(16, (_) => aleatorio.nextInt(256));

    // UUID version 4.
    bytes[6] = (bytes[6] & 0x0f) | 0x40;

    // Variante RFC 4122 / RFC 9562.
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    final hexadecimal = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

    return '${hexadecimal.substring(0, 8)}-'
        '${hexadecimal.substring(8, 12)}-'
        '${hexadecimal.substring(12, 16)}-'
        '${hexadecimal.substring(16, 20)}-'
        '${hexadecimal.substring(20, 32)}';
  }

  static bool esValido(String valor) {
    return valor.length == 36 && _formatoUuid.hasMatch(valor);
  }

  Future<String> obtenerIdentificador() {
    return _operacion ??= _obtenerInternamente();
  }

  Future<String> _obtenerInternamente() async {
    try {
      final existente = await _preferencias.getString(_clave);

      if (existente != null) {
        if (!esValido(existente)) {
          throw const FormatException(
            'Identificador de instalacion no valido.',
          );
        }

        return existente;
      }

      final nuevo = _generarUuid();

      if (!esValido(nuevo)) {
        throw StateError('No fue posible generar el identificador.');
      }

      await _preferencias.setString(_clave, nuevo);

      final confirmado = await _preferencias.getString(_clave);

      if (confirmado != nuevo) {
        throw StateError('No se pudo confirmar la instalacion.');
      }

      return nuevo;
    } finally {
      _operacion = null;
    }
  }
}
