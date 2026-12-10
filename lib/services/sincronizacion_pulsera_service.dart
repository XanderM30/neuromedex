import 'dart:math';

import '../models/medicion_pulsera.dart';
import 'api_service.dart';
import 'sesion_paciente_service.dart';

class EventoSincronizacionPulsera {
  final String uidPaciente;
  final String dispositivoId;
  final String eventoId;
  final int cantidadMediciones;

  final Map<String, dynamic> _cuerpo;

  EventoSincronizacionPulsera._({
    required this.uidPaciente,
    required this.dispositivoId,
    required this.eventoId,
    required this.cantidadMediciones,
    required Map<String, dynamic> cuerpo,
  }) : _cuerpo = Map<String, dynamic>.unmodifiable(cuerpo);
}

class ConfirmacionSincronizacionPulsera {
  final String eventoId;
  final String dispositivoId;
  final int medicionesRegistradas;
  final bool duplicado;
  final DateTime fechaRegistro;

  const ConfirmacionSincronizacionPulsera({
    required this.eventoId,
    required this.dispositivoId,
    required this.medicionesRegistradas,
    required this.duplicado,
    required this.fechaRegistro,
  });
}

class SincronizacionPulseraService {
  SincronizacionPulseraService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const intervalo = Duration(seconds: 30);

  static const antiguedadMaxima = Duration(seconds: 5);

  static const habilitada = bool.fromEnvironment(
    'NEUROMEDX_SYNC_PULSERA',
    defaultValue: false,
  );

  static const _ruta = '/pacientes/pulsera/sincronizar';

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-'
    r'[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  static String _generarUuid() {
    final random = Random.secure();

    final bytes = List<int>.generate(16, (_) => random.nextInt(256));

    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    final hexadecimal = bytes
        .map((valor) => valor.toRadixString(16).padLeft(2, '0'))
        .join();

    return '${hexadecimal.substring(0, 8)}-'
        '${hexadecimal.substring(8, 12)}-'
        '${hexadecimal.substring(12, 16)}-'
        '${hexadecimal.substring(16, 20)}-'
        '${hexadecimal.substring(20, 32)}';
  }

  static bool _numeroValido(double? valor, double minimo, double maximo) {
    return valor != null &&
        valor.isFinite &&
        valor >= minimo &&
        valor <= maximo;
  }

  static double _redondear(double valor, int decimales) {
    return double.parse(valor.toStringAsFixed(decimales));
  }

  EventoSincronizacionPulsera? preparar({
    required String uidPaciente,
    required String dispositivoId,
    required MedicionPulsera medicion,
  }) {
    _sesion.verificarSesion(uidPaciente);

    final id = dispositivoId.trim().toLowerCase();

    if (!_uuid.hasMatch(id)) {
      throw ArgumentError('Identificador de dispositivo no v?lido.');
    }

    final fecha = medicion.fechaRecepcion.toUtc();

    final antiguedad = DateTime.now().toUtc().difference(fecha);

    if (antiguedad.isNegative || antiguedad > antiguedadMaxima) {
      return null;
    }

    if (medicion.version != 1 ||
        medicion.datosSimulados ||
        medicion.indicadores < 0 ||
        medicion.indicadores > 127 ||
        medicion.secuencia < 0 ||
        medicion.secuencia > 0xffffffff ||
        medicion.tiempoEsp32Ms < 0 ||
        medicion.tiempoEsp32Ms > 0xffffffff) {
      return null;
    }

    if (!medicion.contactoEstable &&
        (medicion.bpmValida || medicion.spo2Valida || medicion.calidadOptica)) {
      return null;
    }

    final valores = <String, dynamic>{};

    final opticaValida =
        medicion.contactoEstable &&
        medicion.calidadOptica &&
        !medicion.posibleArtefacto;

    if (opticaValida &&
        medicion.bpmValida &&
        _numeroValido(medicion.frecuenciaCardiaca, 1, 300)) {
      valores['frecuencia_cardiaca'] = _redondear(
        medicion.frecuenciaCardiaca!,
        2,
      );
    }

    final spo2 = medicion.spo2;

    if (opticaValida &&
        medicion.spo2Valida &&
        spo2 != null &&
        spo2 >= 1 &&
        spo2 <= 100) {
      valores['spo2'] = spo2;
    }

    if (medicion.movimientoValido) {
      if (medicion.estadoMovimiento < 1 ||
          medicion.estadoMovimiento > 3 ||
          !_numeroValido(medicion.aceleracion, 0, 65.535) ||
          !_numeroValido(medicion.velocidadAngular, 0, 6553.5)) {
        return null;
      }

      valores['estado_movimiento'] = medicion.estadoMovimiento;

      valores['aceleracion'] = _redondear(medicion.aceleracion!, 3);

      valores['velocidad_angular'] = _redondear(medicion.velocidadAngular!, 1);
    }

    if (medicion.reposoEstable &&
        (!medicion.movimientoValido ||
            medicion.posibleArtefacto ||
            medicion.estadoMovimiento != 1)) {
      return null;
    }

    if (valores.isEmpty) {
      return null;
    }

    final eventoId = _generarUuid();

    final cuerpo = <String, dynamic>{
      'evento_id': eventoId,
      'dispositivo_id': id,
      'fecha_medicion': fecha.toIso8601String(),
      'version': medicion.version,
      'indicadores': medicion.indicadores,
      'secuencia': medicion.secuencia,
      'tiempo_esp32_ms': medicion.tiempoEsp32Ms,
      ...valores,
    };

    return EventoSincronizacionPulsera._(
      uidPaciente: uidPaciente,
      dispositivoId: id,
      eventoId: eventoId,
      cantidadMediciones: valores.length,
      cuerpo: cuerpo,
    );
  }

  Future<ConfirmacionSincronizacionPulsera> enviar({
    required EventoSincronizacionPulsera evento,
    required bool Function() sigueAutorizado,
  }) async {
    if (!habilitada) {
      throw StateError('La sincronizaci?n todav?a no est? habilitada.');
    }

    void verificarAutorizacion() {
      _sesion.verificarSesion(evento.uidPaciente);

      if (!sigueAutorizado()) {
        throw StateError('La sincronizaci?n ha sido detenida.');
      }
    }

    verificarAutorizacion();

    final token = await _sesion.obtenerToken(uidEsperado: evento.uidPaciente);

    verificarAutorizacion();

    final respuesta = await ApiService.solicitarClinica(
      metodo: 'POST',
      ruta: _ruta,
      idToken: token,
      cuerpo: evento._cuerpo,
      codigosExitosos: const [200, 201],
      timeout: const Duration(seconds: 20),
    );

    verificarAutorizacion();

    final eventoRecibido = respuesta['evento_id'];
    final dispositivoRecibido = respuesta['dispositivo_id'];
    final cantidad = respuesta['mediciones_registradas'];
    final duplicado = respuesta['duplicado'];
    final fechaTexto = respuesta['fecha_registro'];

    final fecha = fechaTexto is String ? DateTime.tryParse(fechaTexto) : null;

    if (eventoRecibido != evento.eventoId ||
        dispositivoRecibido != evento.dispositivoId ||
        cantidad is! int ||
        cantidad != evento.cantidadMediciones ||
        duplicado is! bool ||
        fecha == null ||
        !fecha.isUtc) {
      throw const FormatException(
        'Confirmaci?n de sincronizaci?n inconsistente.',
      );
    }

    return ConfirmacionSincronizacionPulsera(
      eventoId: evento.eventoId,
      dispositivoId: evento.dispositivoId,
      medicionesRegistradas: cantidad,
      duplicado: duplicado,
      fechaRegistro: fecha,
    );
  }
}
