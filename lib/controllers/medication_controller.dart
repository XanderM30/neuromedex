import 'package:flutter/foundation.dart';

import '../services/api_service.dart';
import '../services/autorizacion_sesion_service.dart';
import '../services/sesion_paciente_service.dart';

class MedicationController extends ChangeNotifier {
  MedicationController() {
    _autorizacion.addListener(_cambioAutorizacion);
  }

  final _sesion = SesionPacienteService();

  final _autorizacion = AutorizacionSesionService.instancia;

  List<Map<String, dynamic>> _resultados = [];

  bool _loading = false;
  bool _hasSearched = false;
  bool _destruido = false;

  String? _error;
  String? _uidBusqueda;

  int _generacion = 0;
  int? _generacionSesion;

  List<Map<String, dynamic>> get resultados => _resultados;
  bool get loading => _loading;
  bool get hasSearched => _hasSearched;
  String? get error => _error;

  bool _vigente(int generacion) {
    return !_destruido && generacion == _generacion;
  }

  void _verificarBusqueda(int generacion, String uid, int generacionSesion) {
    if (!_vigente(generacion) ||
        _autorizacion.generacionSesion != generacionSesion) {
      throw StateError('La operacion ya no esta vigente.');
    }

    _sesion.verificarSesion(uid);
  }

  void _cambioAutorizacion() {
    if (_destruido) return;

    final uid = _uidBusqueda;

    if (uid != null &&
        (!_autorizacion.permite(uid) ||
            _generacionSesion != _autorizacion.generacionSesion)) {
      limpiar();
    }
  }

  Future<void> buscarMedicamento(String texto) async {
    if (_destruido) return;

    texto = texto.trim();

    if (texto.isEmpty) {
      limpiar();
      return;
    }

    final generacion = ++_generacion;

    _loading = true;
    _hasSearched = true;
    _error = null;
    _resultados = [];

    _uidBusqueda = null;
    _generacionSesion = null;

    notifyListeners();

    try {
      if (!_vigente(generacion)) return;

      final uid = _sesion.obtenerUid();
      final generacionSesion = _autorizacion.generacionSesion;

      _uidBusqueda = uid;
      _generacionSesion = generacionSesion;

      _verificarBusqueda(generacion, uid, generacionSesion);

      final idToken = await _sesion.obtenerToken(uidEsperado: uid);

      _verificarBusqueda(generacion, uid, generacionSesion);

      final respuesta = await ApiService.detectarMedicamentos(
        idToken: idToken,
        texto: texto,
        umbralConfianza: 0.50,
      );

      _verificarBusqueda(generacion, uid, generacionSesion);

      final resultado = respuesta['resultado'];

      if (resultado is! Map) {
        throw Exception('La API devolvi\u00f3 una respuesta inesperada.');
      }

      final menciones = resultado['menciones'];

      if (menciones is! List) {
        throw Exception('La respuesta no contiene menciones v\u00e1lidas.');
      }

      _resultados = menciones
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (e) {
      if (_vigente(generacion)) {
        _error = e.toString().replaceFirst('Exception: ', '');
      }
    } finally {
      if (_vigente(generacion)) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void limpiar() {
    if (_destruido) return;

    ++_generacion;

    _resultados = [];
    _error = null;
    _loading = false;
    _hasSearched = false;

    _uidBusqueda = null;
    _generacionSesion = null;

    notifyListeners();
  }

  @override
  void dispose() {
    if (_destruido) return;

    _destruido = true;
    ++_generacion;

    _autorizacion.removeListener(_cambioAutorizacion);

    _resultados = [];
    _error = null;
    _uidBusqueda = null;
    _generacionSesion = null;
    _loading = false;
    _hasSearched = false;

    super.dispose();
  }
}
