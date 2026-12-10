import 'dart:collection';

import 'sincronizacion_pulsera_service.dart';

class ColaSincronizacionPulsera {
  static const int capacidadMaxima = 20;

  final Queue<EventoSincronizacionPulsera> _eventos =
      Queue<EventoSincronizacionPulsera>();

  String? _uidPaciente;
  String? _dispositivoId;

  int _descartados = 0;

  int get pendientes => _eventos.length;

  int get descartados => _descartados;

  bool get vacia => _eventos.isEmpty;

  EventoSincronizacionPulsera? get siguiente =>
      _eventos.isEmpty ? null : _eventos.first;

  void iniciar({required String uidPaciente, required String dispositivoId}) {
    if (uidPaciente.trim().isEmpty || dispositivoId.trim().isEmpty) {
      throw ArgumentError('Identidad de sincronizaci?n no v?lida.');
    }

    limpiar();

    _uidPaciente = uidPaciente;
    _dispositivoId = dispositivoId;
  }

  bool agregar(EventoSincronizacionPulsera evento) {
    if (_uidPaciente == null ||
        _dispositivoId == null ||
        evento.uidPaciente != _uidPaciente ||
        evento.dispositivoId != _dispositivoId) {
      throw StateError('El evento no pertenece a la sesi?n autorizada.');
    }

    if (_eventos.any((elemento) => elemento.eventoId == evento.eventoId)) {
      return false;
    }

    if (_eventos.length >= capacidadMaxima) {
      _descartados++;
      return false;
    }

    _eventos.addLast(evento);

    return true;
  }

  bool confirmar(ConfirmacionSincronizacionPulsera confirmacion) {
    final evento = siguiente;

    if (evento == null ||
        confirmacion.eventoId != evento.eventoId ||
        confirmacion.dispositivoId != evento.dispositivoId ||
        confirmacion.medicionesRegistradas != evento.cantidadMediciones) {
      return false;
    }

    _eventos.removeFirst();

    return true;
  }

  void limpiar() {
    _eventos.clear();

    _uidPaciente = null;
    _dispositivoId = null;

    _descartados = 0;
  }
}
