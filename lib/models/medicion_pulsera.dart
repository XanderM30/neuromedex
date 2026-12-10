class MedicionPulsera {
  final int version;
  final int indicadores;
  final int secuencia;
  final int tiempoEsp32Ms;
  final double? frecuenciaCardiaca;
  final int? spo2;
  final int estadoMovimiento;
  final double? aceleracion;
  final double? velocidadAngular;
  final DateTime fechaRecepcion;

  const MedicionPulsera({
    required this.version,
    required this.indicadores,
    required this.secuencia,
    required this.tiempoEsp32Ms,
    required this.frecuenciaCardiaca,
    required this.spo2,
    required this.estadoMovimiento,
    required this.aceleracion,
    required this.velocidadAngular,
    required this.fechaRecepcion,
  });

  bool get contactoEstable => (indicadores & 0x01) != 0;

  bool get bpmValida => (indicadores & 0x02) != 0;

  bool get spo2Valida => (indicadores & 0x04) != 0;

  bool get movimientoValido => (indicadores & 0x08) != 0;

  bool get reposoEstable => (indicadores & 0x10) != 0;

  bool get posibleArtefacto => (indicadores & 0x20) != 0;

  bool get calidadOptica => (indicadores & 0x40) != 0;

  bool get datosSimulados => (indicadores & 0x80) != 0;

  String get nombreMovimiento {
    if (!movimientoValido) return 'No disponible';

    switch (estadoMovimiento) {
      case 1:
        return 'Reposo';
      case 2:
        return 'Movimiento leve';
      case 3:
        return 'Movimiento intenso';
      default:
        return 'No disponible';
    }
  }
}
