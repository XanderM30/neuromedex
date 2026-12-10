import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'sesion_persistente_service.dart';

class AutorizacionSesionService extends ChangeNotifier {
  AutorizacionSesionService._() {
    _uidObservado = _auth.currentUser?.uid;

    _suscripcion = _auth.userChanges().listen(
      _cambioUsuario,
      onError: (Object error) {
        if (!_identidadInicial.isCompleted) {
          _identidadInicial.complete(false);
          _identidadInicial = Completer<bool>();
        }

        invalidar();
      },
    );
  }

  static final AutorizacionSesionService instancia =
      AutorizacionSesionService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  late final StreamSubscription<User?> _suscripcion;

  Completer<bool> _identidadInicial = Completer<bool>();

  static const _timeoutIdentidad = Duration(seconds: 20);

  String? _uidObservado;
  String? _uidAutorizado;

  int _generacion = 0;

  int get generacionSesion => _generacion;

  bool _cerrado = false;

  bool _bloqueoCierre = false;

  Future<void>? _operacionCierre;

  final Map<Object, Future<void> Function()> _recursosCierre = {};

  void registrarRecursoCierre(Object recurso, Future<void> Function() cerrar) {
    if (_cerrado || _bloqueoCierre || !autorizada) {
      throw StateError('La sesion no admite nuevos recursos.');
    }

    _recursosCierre[recurso] = cerrar;
  }

  void retirarRecursoCierre(Object recurso) {
    _recursosCierre.remove(recurso);
  }

  Future<void> _liberarRecursosSesion() async {
    final recursos = Map<Object, Future<void> Function()>.of(_recursosCierre);

    await Future.wait<void>(
      recursos.entries.map((entrada) async {
        await entrada.value();

        if (identical(_recursosCierre[entrada.key], entrada.value)) {
          _recursosCierre.remove(entrada.key);
        }
      }),
    );
  }

  bool get cerrandoSesion => _operacionCierre != null;

  bool get cierrePendiente => _bloqueoCierre;

  Future<ResultadoSesionPersistente>? _operacion;

  bool get validando => _operacion != null;

  String? get uidAutorizado => autorizada ? _uidAutorizado : null;

  bool get autorizada {
    final usuario = _auth.currentUser;

    return !_cerrado &&
        !_bloqueoCierre &&
        _uidAutorizado != null &&
        usuario != null &&
        usuario.uid == _uidAutorizado &&
        usuario.emailVerified;
  }

  bool permite(String uid) {
    return autorizada && _uidAutorizado == uid;
  }

  void verificarAutorizacion(String uid) {
    if (!permite(uid)) {
      throw StateError('La sesi\u00f3n no est\u00e1 autorizada.');
    }
  }

  void _cambioUsuario(User? usuario) {
    if (_cerrado) return;

    final uid = usuario?.uid;

    if (!_identidadInicial.isCompleted) {
      _uidObservado = uid;
      _identidadInicial.complete(true);
      return;
    }

    final cambioIdentidad = uid != _uidObservado;

    _uidObservado = uid;

    if (cambioIdentidad ||
        (_uidAutorizado != null &&
            (usuario == null || !usuario.emailVerified))) {
      invalidar();
    }
  }

  void invalidar() {
    if (_cerrado) return;

    if (_recursosCierre.isNotEmpty) {
      _bloqueoCierre = true;
    }

    _generacion++;
    _uidAutorizado = null;
    _operacion = null;

    notifyListeners();
  }

  ResultadoSesionPersistente _resultadoObsoleto() {
    return const ResultadoSesionPersistente(
      estado: EstadoSesionPersistente.invalida,
      mensaje: 'La sesi\u00f3n cambi\u00f3 durante la validaci\u00f3n.',
    );
  }

  Future<ResultadoSesionPersistente> validar() async {
    if (_bloqueoCierre || (!autorizada && _recursosCierre.isNotEmpty)) {
      return const ResultadoSesionPersistente(
        estado: EstadoSesionPersistente.invalida,
        mensaje: 'Debes completar el cierre de sesi\u00f3n.',
      );
    }

    if (_cerrado) {
      return _resultadoObsoleto();
    }

    final pendiente = _operacion;

    if (pendiente != null) {
      return pendiente;
    }

    if (autorizada) {
      return ResultadoSesionPersistente(
        estado: EstadoSesionPersistente.autorizada,
        uid: _uidAutorizado,
        mensaje: 'Sesi\u00f3n autorizada.',
      );
    }

    _uidAutorizado = null;

    final generacion = ++_generacion;

    final operacion = _validar(generacion);

    _operacion = operacion;

    notifyListeners();

    try {
      return await operacion;
    } finally {
      if (identical(_operacion, operacion)) {
        _operacion = null;

        if (!_cerrado) {
          notifyListeners();
        }
      }
    }
  }

  Future<ResultadoSesionPersistente> _validar(int generacion) async {
    try {
      final identidadDisponible = await _identidadInicial.future.timeout(
        _timeoutIdentidad,
      );

      if (!identidadDisponible) {
        return const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.noDisponible,
          mensaje: 'No fue posible observar la identidad inicial.',
        );
      }
    } on TimeoutException {
      return const ResultadoSesionPersistente(
        estado: EstadoSesionPersistente.noDisponible,
        mensaje: 'No fue posible recuperar la sesi\u00f3n a tiempo.',
      );
    }

    if (_cerrado || _bloqueoCierre || generacion != _generacion) {
      return _resultadoObsoleto();
    }

    final servicio = SesionPersistenteService(auth: _auth);

    final resultado = await servicio.recuperarSesion();

    if (_cerrado || _bloqueoCierre || generacion != _generacion) {
      return _resultadoObsoleto();
    }

    if (!resultado.autorizada) {
      return resultado;
    }

    final usuario = _auth.currentUser;

    if (usuario == null ||
        !usuario.emailVerified ||
        resultado.uid == null ||
        usuario.uid != resultado.uid) {
      return _resultadoObsoleto();
    }

    _uidObservado = usuario.uid;
    _uidAutorizado = usuario.uid;

    return resultado;
  }

  Future<void> cerrarSesion() {
    if (_cerrado) {
      return Future<void>.error(
        StateError('El servicio de autorizaci\u00f3n est\u00e1 cerrado.'),
      );
    }

    final pendiente = _operacionCierre;

    if (pendiente != null) {
      return pendiente;
    }

    final completer = Completer<void>();

    _operacionCierre = completer.future;
    _bloqueoCierre = true;

    invalidar();

    unawaited(_ejecutarCierreSesion(completer));

    return completer.future;
  }

  Future<void> _ejecutarCierreSesion(Completer<void> completer) async {
    try {
      await _liberarRecursosSesion();

      await _auth.signOut();

      if (_auth.currentUser != null) {
        throw StateError('La sesi\u00f3n contin\u00faa activa.');
      }

      _uidObservado = null;
      _uidAutorizado = null;
      _bloqueoCierre = false;

      completer.complete();
    } catch (_) {
      // Mantener bloqueado el acceso hasta completar
      // correctamente el cierre de la cuenta.
      _bloqueoCierre = true;

      completer.completeError(
        StateError(
          'No fue posible cerrar la sesi\u00f3n. '
          'Int\u00e9ntalo nuevamente.',
        ),
      );
    } finally {
      _operacionCierre = null;

      if (!_cerrado) {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    if (_cerrado) return;

    _cerrado = true;
    _generacion++;

    _uidAutorizado = null;
    _operacion = null;

    unawaited(_suscripcion.cancel());

    super.dispose();
  }
}
