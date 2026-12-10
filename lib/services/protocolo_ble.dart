import 'dart:typed_data';

import '../models/medicion_pulsera.dart';

class ProtocoloBLE {
  static const int version = 1;
  static const int tamano = 20;

  static int calcularCRC(List<int> datos) {
    int crc = 0xFFFF;

    for (final byte in datos) {
      crc ^= byte << 8;

      for (int i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }

    return crc;
  }

  static MedicionPulsera decodificar(
    List<int> paquete, {
    bool permitirSimulados = false,
  }) {
    if (paquete.length != tamano) {
      throw const FormatException('Longitud BLE incorrecta');
    }

    if (paquete.any((b) => b < 0 || b > 255)) {
      throw const FormatException('Byte fuera de rango');
    }

    final datos = ByteData.sublistView(Uint8List.fromList(paquete));

    final v = datos.getUint8(0);

    if (v != version) {
      throw const FormatException('Version BLE incompatible');
    }

    final crcRecibido = datos.getUint16(18, Endian.little);

    final crcCalculado = calcularCRC(paquete.sublist(0, 18));

    if (crcRecibido != crcCalculado) {
      throw const FormatException('CRC BLE incorrecto');
    }

    final flags = datos.getUint8(1);

    if (!permitirSimulados && (flags & 0x80) != 0) {
      throw const FormatException('Datos simulados rechazados');
    }

    final secuencia = datos.getUint32(2, Endian.little);
    final tiempoMs = datos.getUint32(6, Endian.little);
    final bpm = datos.getUint16(10, Endian.little);
    final spo2 = datos.getUint8(12);
    final movimiento = datos.getUint8(13);
    final aceleracion = datos.getUint16(14, Endian.little);
    final angular = datos.getUint16(16, Endian.little);

    final contacto = (flags & 0x01) != 0;
    final bpmValida = (flags & 0x02) != 0;
    final spo2Valida = (flags & 0x04) != 0;
    final mpuValido = (flags & 0x08) != 0;
    final reposo = (flags & 0x10) != 0;
    final artefacto = (flags & 0x20) != 0;
    final calidad = (flags & 0x40) != 0;

    final coherente =
        (bpmValida ? bpm > 0 : bpm == 0) &&
        (spo2Valida ? spo2 >= 1 && spo2 <= 100 : spo2 == 0) &&
        (mpuValido ? movimiento >= 1 && movimiento <= 3 : movimiento == 0) &&
        (mpuValido || (aceleracion == 0 && angular == 0)) &&
        (contacto || !(bpmValida || spo2Valida || calidad)) &&
        (!reposo || (mpuValido && movimiento == 1 && !artefacto));

    if (!coherente) {
      throw const FormatException('Indicadores BLE incoherentes');
    }

    return MedicionPulsera(
      version: v,
      indicadores: flags,
      secuencia: secuencia,
      tiempoEsp32Ms: tiempoMs,
      frecuenciaCardiaca: bpmValida ? bpm / 100.0 : null,
      spo2: spo2Valida ? spo2 : null,
      estadoMovimiento: movimiento,
      aceleracion: mpuValido ? aceleracion / 1000.0 : null,
      velocidadAngular: mpuValido ? angular / 10.0 : null,
      fechaRecepcion: DateTime.now(),
    );
  }
}
