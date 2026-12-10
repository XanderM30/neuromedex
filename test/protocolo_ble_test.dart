import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neuromedex/services/protocolo_ble.dart';

List<int> crearPaquete({
  int version = 1,
  int flags = 0x5F,
  int secuencia = 32,
  int tiempo = 104773,
  int bpm = 7250,
  int spo2 = 98,
  int movimiento = 1,
  int aceleracion = 1005,
  int angular = 15,
}) {
  final datos = ByteData(20);

  datos.setUint8(0, version);
  datos.setUint8(1, flags);
  datos.setUint32(2, secuencia, Endian.little);
  datos.setUint32(6, tiempo, Endian.little);
  datos.setUint16(10, bpm, Endian.little);
  datos.setUint8(12, spo2);
  datos.setUint8(13, movimiento);
  datos.setUint16(14, aceleracion, Endian.little);
  datos.setUint16(16, angular, Endian.little);

  final bytes = datos.buffer.asUint8List();

  datos.setUint16(
    18,
    ProtocoloBLE.calcularCRC(bytes.sublist(0, 18)),
    Endian.little,
  );

  return bytes.toList();
}

void main() {
  group('Protocolo BLE NeuroMedX v1', () {
    test('01 CRC de referencia CCITT-FALSE', () {
      expect(ProtocoloBLE.calcularCRC('123456789'.codeUnits), 0x29B1);
    });

    test('02 CRC de entrada vacia', () {
      expect(ProtocoloBLE.calcularCRC([]), 0xFFFF);
    });

    test('03 Paquete de referencia ESP32', () {
      const hex = '01DF2000000045990100521C6201ED030F001021';

      final paquete = [
        for (int i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ];

      final m = ProtocoloBLE.decodificar(paquete, permitirSimulados: true);

      expect(m.secuencia, 32);
      expect(m.tiempoEsp32Ms, 104773);
      expect(m.frecuenciaCardiaca, 72.50);
      expect(m.spo2, 98);
      expect(m.aceleracion, 1.005);
      expect(m.velocidadAngular, 1.5);
      expect(m.datosSimulados, isTrue);
    });

    test('04 Paquete real completo', () {
      final m = ProtocoloBLE.decodificar(crearPaquete());

      expect(m.frecuenciaCardiaca, 72.5);
      expect(m.spo2, 98);
      expect(m.datosSimulados, isFalse);
      expect(m.contactoEstable, isTrue);
      expect(m.calidadOptica, isTrue);
      expect(m.reposoEstable, isTrue);
    });

    test('05 Longitud inferior', () {
      expect(
        () => ProtocoloBLE.decodificar(List.filled(19, 0)),
        throwsFormatException,
      );
    });

    test('06 Longitud superior', () {
      expect(
        () => ProtocoloBLE.decodificar(List.filled(21, 0)),
        throwsFormatException,
      );
    });

    test('07 Paquete vacio', () {
      expect(() => ProtocoloBLE.decodificar([]), throwsFormatException);
    });

    test('08 Byte negativo', () {
      final p = crearPaquete();
      p[2] = -1;

      expect(() => ProtocoloBLE.decodificar(p), throwsFormatException);
    });

    test('09 Byte superior a 255', () {
      final p = crearPaquete();
      p[2] = 256;

      expect(() => ProtocoloBLE.decodificar(p), throwsFormatException);
    });

    test('10 Version incompatible', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(version: 2)),
        throwsFormatException,
      );
    });

    test('11 CRC alterado', () {
      final p = crearPaquete();
      p[18] ^= 1;

      expect(() => ProtocoloBLE.decodificar(p), throwsFormatException);
    });

    test('12 Contenido alterado', () {
      final p = crearPaquete();
      p[10] ^= 1;

      expect(() => ProtocoloBLE.decodificar(p), throwsFormatException);
    });

    test('13 Datos simulados rechazados', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(flags: 0xDF)),
        throwsFormatException,
      );
    });

    test('14 Datos simulados autorizados para pruebas', () {
      final m = ProtocoloBLE.decodificar(
        crearPaquete(flags: 0xDF),
        permitirSimulados: true,
      );

      expect(m.datosSimulados, isTrue);
    });

    test('15 BPM valida con valor cero', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(bpm: 0)),
        throwsFormatException,
      );
    });

    test('16 SpO2 superior a 100', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(spo2: 101)),
        throwsFormatException,
      );
    });

    test('17 SpO2 valida con valor cero', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(spo2: 0)),
        throwsFormatException,
      );
    });

    test('18 Movimiento fuera de rango', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(movimiento: 4)),
        throwsFormatException,
      );
    });

    test('19 Reposo incompatible con artefacto', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(flags: 0x7F)),
        throwsFormatException,
      );
    });

    test('20 Sin contacto y sin mediciones opticas', () {
      final m = ProtocoloBLE.decodificar(
        crearPaquete(flags: 0x18, bpm: 0, spo2: 0),
      );

      expect(m.contactoEstable, isFalse);
      expect(m.frecuenciaCardiaca, isNull);
      expect(m.spo2, isNull);
      expect(m.movimientoValido, isTrue);
    });

    test('21 Sin sensores validos', () {
      final m = ProtocoloBLE.decodificar(
        crearPaquete(
          flags: 0x20,
          bpm: 0,
          spo2: 0,
          movimiento: 0,
          aceleracion: 0,
          angular: 0,
        ),
      );

      expect(m.frecuenciaCardiaca, isNull);
      expect(m.spo2, isNull);
      expect(m.aceleracion, isNull);
      expect(m.velocidadAngular, isNull);
      expect(m.posibleArtefacto, isTrue);
    });

    test('22 BPM sin indicador de validez', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(flags: 0x5D)),
        throwsFormatException,
      );
    });

    test('23 Mediciones opticas sin contacto', () {
      expect(
        () => ProtocoloBLE.decodificar(crearPaquete(flags: 0x5E)),
        throwsFormatException,
      );
    });

    test('24 Movimiento intenso', () {
      final m = ProtocoloBLE.decodificar(
        crearPaquete(flags: 0x6F, movimiento: 3, angular: 1068),
      );

      expect(m.nombreMovimiento, 'Movimiento intenso');
      expect(m.velocidadAngular, 106.8);
      expect(m.posibleArtefacto, isTrue);
      expect(m.reposoEstable, isFalse);
    });

    test('25 Limites uint32', () {
      final m = ProtocoloBLE.decodificar(
        crearPaquete(secuencia: 0xFFFFFFFF, tiempo: 0xFFFFFFFF),
      );

      expect(m.secuencia, 4294967295);
      expect(m.tiempoEsp32Ms, 4294967295);
    });
  });
}
