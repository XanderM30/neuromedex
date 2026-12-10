import 'dart:async';

import '../models/medicion_pulsera.dart';
import 'cola_sincronizacion_pulsera.dart';
import 'sincronizacion_pulsera_service.dart';

enum EstadoSincronizacionPulsera {
  desactivada,
  esperando,
  enviando,
  sincronizada,
  pendiente,
  pausada,
}

class CoordinadorSincronizacionPulsera {
  CoordinadorSincronizacionPulsera({SincronizacionPulseraService? servicio})
    : _servicio = servicio ?? SincronizacionPulseraService();

  final SincronizacionPulseraService _servicio;

  final ColaSincronizacionPulsera _cola = ColaSincronizacionPulsera();

  static const int maximoFallosConsecutivos = 3;

  Timer? _temporizador;

  String? _uidPaciente;
  String? _dispositivoId;

  MedicionPulsera? Function()? _obtenerMedicion;

  bool Function()? _autorizacion;

  void Function()? _notificar;

  MedicionPulsera? _ultimaMuestra;

  bool _activo = false;
  bool _enviando = false;
  bool _cerrado = false;

  int _generacion = 0;
  int _fallosConsecutivos = 0;
  int _eventosConfirmados = 0;
  int _medicionesConfirmadas = 0;

  DateTime? _ultimaSincronizacion;

  EstadoSincronizacionPulsera _estado = EstadoSincronizacionPulsera.desactivada;

  EstadoSincronizacionPulsera get estado => _estado;

  bool get activo => _activo;

  bool get enviando => _enviando;

  int get pendientes => _cola.pendientes;

  int get descartados => _cola.descartados;

  int get fallosConsecutivos => _fallosConsecutivos;

  int get eventosConfirmados => _eventosConfirmados;

  int get medicionesConfirmadas => _medicionesConfirmadas;

  DateTime? get ultimaSincronizacion => _ultimaSincronizacion;

  bool _autorizado(int generacion) {
    if (_cerrado || !_activo || generacion != _generacion) {
      return false;
    }

    try {
      return _autorizacion?.call() == true;
    } catch (_) {
      return false;
    }
  }

  void _actualizar(EstadoSincronizacionPulsera estado) {
    _estado = estado;

    if (!_cerrado) {
      _notificar?.call();
    }
  }

  void iniciar({
    required String uidPaciente,
    required String dispositivoId,
    required MedicionPulsera? Function() obtenerMedicion,
    required bool Function() autorizacion,
    required void Function() notificar,
  }) {
    if (_cerrado) {
      throw StateError('El coordinador est? cerrado.');
    }

    if (!SincronizacionPulseraService.habilitada) {
      throw StateError('La sincronizaci?n todav?a no est? habilitada.');
    }

    if (_activo || _enviando) {
      throw StateError('Existe una sincronizaci?n en curso.');
    }

    if (!autorizacion()) {
      throw StateError('La sincronizaci?n no est? autorizada.');
    }

    final id = dispositivoId.trim().toLowerCase();

    if (!RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
      r'[0-9a-f]{4}-[0-9a-f]{12}$',
    ).hasMatch(id)) {
      throw ArgumentError('Identificador de dispositivo no v?lido.');
    }

    _cola.iniciar(uidPaciente: uidPaciente, dispositivoId: id);

    _uidPaciente = uidPaciente;
    _dispositivoId = id;
    _obtenerMedicion = obtenerMedicion;
    _autorizacion = autorizacion;
    _notificar = notificar;

    _fallosConsecutivos = 0;
    _eventosConfirmados = 0;
    _medicionesConfirmadas = 0;
    _ultimaSincronizacion = null;
    _ultimaMuestra = null;

    _activo = true;

    final generacion = ++_generacion;

    _temporizador = Timer.periodic(SincronizacionPulseraService.intervalo, (_) {
      unawaited(_procesar(generacion));
    });

    _actualizar(EstadoSincronizacionPulsera.esperando);
  }

  Future<void> _procesar(int generacion) async {
    if (generacion != _generacion || !_activo) {
      return;
    }

    if (!_autorizado(generacion)) {
      detener();
      return;
    }

    if (_enviando) {
      return;
    }

    _enviando = true;

    try {
      final muestra = _obtenerMedicion?.call();

      if (muestra != null && !identical(muestra, _ultimaMuestra)) {
        final anterior = _ultimaMuestra;

        final repetida =
            anterior != null &&
            anterior.secuencia == muestra.secuencia &&
            anterior.tiempoEsp32Ms == muestra.tiempoEsp32Ms &&
            anterior.fechaRecepcion == muestra.fechaRecepcion;

        if (!repetida) {
          _ultimaMuestra = muestra;

          final evento = _servicio.preparar(
            uidPaciente: _uidPaciente!,
            dispositivoId: _dispositivoId!,
            medicion: muestra,
          );

          if (evento != null) {
            _cola.agregar(evento);
          }
        }
      }

      if (!_autorizado(generacion)) {
        detener();
        return;
      }

      if (_fallosConsecutivos >= maximoFallosConsecutivos) {
        _actualizar(EstadoSincronizacionPulsera.pausada);
        return;
      }

      final evento = _cola.siguiente;

      if (evento == null) {
        _actualizar(EstadoSincronizacionPulsera.esperando);
        return;
      }

      _actualizar(EstadoSincronizacionPulsera.enviando);

      final confirmacion = await _servicio.enviar(
        evento: evento,
        sigueAutorizado: () => _autorizado(generacion),
      );

      if (generacion != _generacion) {
        return;
      }

      if (!_autorizado(generacion)) {
        detener();
        return;
      }

      if (!_cola.confirmar(confirmacion)) {
        throw StateError('No se pudo confirmar el evento pendiente.');
      }

      _fallosConsecutivos = 0;
      _eventosConfirmados++;
      _medicionesConfirmadas += confirmacion.medicionesRegistradas;

      _ultimaSincronizacion = confirmacion.fechaRegistro;

      _actualizar(
        _cola.vacia
            ? EstadoSincronizacionPulsera.sincronizada
            : EstadoSincronizacionPulsera.pendiente,
      );
    } catch (_) {
      if (generacion != _generacion) {
        return;
      }

      if (!_autorizado(generacion)) {
        detener();
        return;
      }

      _fallosConsecutivos++;

      _actualizar(
        _fallosConsecutivos >= maximoFallosConsecutivos
            ? EstadoSincronizacionPulsera.pausada
            : EstadoSincronizacionPulsera.pendiente,
      );
    } finally {
      _enviando = false;

      if (!_cerrado && generacion == _generacion) {
        _notificar?.call();
      }
    }
  }

  void reanudar() {
    if (!_activo || _enviando || !_autorizado(_generacion)) {
      return;
    }

    _fallosConsecutivos = 0;

    _actualizar(EstadoSincronizacionPulsera.esperando);
  }

  void detener() {
    _generacion++;
    _activo = false;

    _temporizador?.cancel();
    _temporizador = null;

    _cola.limpiar();

    _uidPaciente = null;
    _dispositivoId = null;
    _obtenerMedicion = null;
    _autorizacion = null;
    _ultimaMuestra = null;

    _fallosConsecutivos = 0;
    _eventosConfirmados = 0;
    _medicionesConfirmadas = 0;
    _ultimaSincronizacion = null;

    final notificar = _notificar;
    _notificar = null;

    _estado = EstadoSincronizacionPulsera.desactivada;

    if (!_cerrado) {
      notificar?.call();
    }
  }

  void cerrar() {
    if (_cerrado) return;

    _cerrado = true;
    detener();
  }
}
