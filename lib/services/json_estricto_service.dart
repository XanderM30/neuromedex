import 'dart:convert';

/// Decodifica JSON sin permitir claves duplicadas en ningun objeto.
class JsonEstrictoService {
  static const maximoCaracteres = 65536;
  static const maximaProfundidad = 32;

  const JsonEstrictoService._();

  static Object? decodificar(String texto) {
    if (texto.isEmpty || texto.length > maximoCaracteres) {
      throw const FormatException('Longitud JSON invalida.');
    }

    _InspectorJson(texto).validar();

    return jsonDecode(texto);
  }
}

class _InspectorJson {
  final String texto;
  int _posicion = 0;

  static final _numero = RegExp(
    r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?',
  );

  _InspectorJson(this.texto);

  int get _actual =>
      _posicion < texto.length ? texto.codeUnitAt(_posicion) : -1;

  Never _error() {
    throw const FormatException('Estructura JSON invalida.');
  }

  void validar() {
    _espacios();
    _valor(0);
    _espacios();

    if (_posicion != texto.length) {
      _error();
    }
  }

  void _espacios() {
    while (true) {
      final caracter = _actual;

      if (caracter != 32 && caracter != 9 && caracter != 10 && caracter != 13) {
        return;
      }

      _posicion++;
    }
  }

  bool _consumir(int caracter) {
    if (_actual != caracter) return false;

    _posicion++;
    return true;
  }

  void _exigir(int caracter) {
    if (!_consumir(caracter)) {
      _error();
    }
  }

  void _valor(int profundidad) {
    _espacios();

    switch (_actual) {
      case 123:
        _objeto(profundidad + 1);
        return;
      case 91:
        _arreglo(profundidad + 1);
        return;
      case 34:
        _cadena();
        return;
      case 116:
        _literal('true');
        return;
      case 102:
        _literal('false');
        return;
      case 110:
        _literal('null');
        return;
      default:
        final coincidencia = _numero.matchAsPrefix(texto, _posicion);

        if (coincidencia == null) {
          _error();
        }

        _posicion = coincidencia.end;
    }
  }

  void _literal(String esperado) {
    if (!texto.startsWith(esperado, _posicion)) {
      _error();
    }

    _posicion += esperado.length;
  }

  void _comprobarProfundidad(int profundidad) {
    if (profundidad > JsonEstrictoService.maximaProfundidad) {
      throw const FormatException('Profundidad JSON excedida.');
    }
  }

  void _objeto(int profundidad) {
    _comprobarProfundidad(profundidad);

    _exigir(123);
    _espacios();

    if (_consumir(125)) return;

    final claves = <String>{};

    while (true) {
      _espacios();

      final clave = _cadena();

      if (!claves.add(clave)) {
        throw const FormatException('Clave JSON duplicada.');
      }

      _espacios();
      _exigir(58);

      _valor(profundidad);
      _espacios();

      if (_consumir(125)) return;

      _exigir(44);
    }
  }

  void _arreglo(int profundidad) {
    _comprobarProfundidad(profundidad);

    _exigir(91);
    _espacios();

    if (_consumir(93)) return;

    while (true) {
      _valor(profundidad);
      _espacios();

      if (_consumir(93)) return;

      _exigir(44);
    }
  }

  String _cadena() {
    final inicio = _posicion;

    _exigir(34);

    while (_posicion < texto.length) {
      final caracter = texto.codeUnitAt(_posicion++);

      if (caracter == 34) {
        final fragmento = texto.substring(inicio, _posicion);

        return jsonDecode(fragmento) as String;
      }

      if (caracter == 92) {
        if (_posicion >= texto.length) {
          _error();
        }

        _posicion++;
      } else if (caracter < 32) {
        _error();
      }
    }

    _error();
  }
}
