import 'package:flutter_test/flutter_test.dart';

import 'package:neuromedex/models/actualizacion_aplicacion.dart';
import 'package:neuromedex/models/progreso_descarga_apk.dart';

void main() {
  late Duration tiempo;

  setUp(() {
    tiempo = Duration.zero;
  });

  CalculadorProgresoDescargaApk crear({int total = 1000}) {
    return CalculadorProgresoDescargaApk(
      bytesTotales: total,
      reloj: () => tiempo,
    );
  }

  test('Estado inicial sin estimacion de velocidad', () {
    final progreso = crear().actual;

    expect(progreso.bytesRecibidos, 0);
    expect(progreso.bytesPendientes, 1000);
    expect(progreso.porcentaje, 0);
    expect(progreso.fraccion, 0);
    expect(progreso.bytesPorSegundo, isNull);
    expect(progreso.segundosRestantes, isNull);
    expect(progreso.transferenciaCompleta, isFalse);
  });

  for (final total in [0, -1, maximoTamanoApk + 1]) {
    test('Rechaza total invalido $total', () {
      expect(() => crear(total: total), throwsArgumentError);
    });
  }

  test('Acepta el maximo permitido de APK', () {
    final calculador = crear(total: maximoTamanoApk);

    expect(calculador.actual.mebibytesTotales, 512);
  });

  test('Calcula porcentaje y fraccion', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 1);

    final progreso = calculador.registrarBloque(250)!;

    expect(progreso.bytesRecibidos, 250);
    expect(progreso.bytesPendientes, 750);
    expect(progreso.porcentaje, 25);
    expect(progreso.fraccion, 0.25);
  });

  test('Calcula velocidad promedio en bytes por segundo', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 2);

    final progreso = calculador.registrarBloque(500)!;

    expect(progreso.bytesPorSegundo, 250);
    expect(progreso.tiempoTranscurrido, tiempo);
  });

  test('Calcula tiempo restante', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 2);

    final progreso = calculador.registrarBloque(200)!;

    expect(progreso.bytesPorSegundo, 100);
    expect(progreso.segundosRestantes, 8);
  });

  test('Convierte bytes a MiB correctamente', () {
    const mib = 1024 * 1024;

    final calculador = crear(total: 100 * mib);

    tiempo = const Duration(seconds: 2);

    final progreso = calculador.registrarBloque(4 * mib)!;

    expect(progreso.mebibytesRecibidos, 4);
    expect(progreso.mebibytesTotales, 100);
    expect(progreso.mebibytesPorSegundo, 2);
    expect(progreso.segundosRestantes, 48);
  });

  test('Evita division entre cero', () {
    final calculador = crear();

    expect(calculador.registrarBloque(100), isNull);

    expect(calculador.actual.bytesRecibidos, 100);
    expect(calculador.actual.bytesPorSegundo, isNull);
    expect(calculador.actual.segundosRestantes, isNull);
  });

  test('Limita notificaciones a intervalos de 250 ms', () {
    final calculador = crear();

    tiempo = const Duration(milliseconds: 100);

    expect(calculador.registrarBloque(100), isNull);

    tiempo = const Duration(milliseconds: 249);

    expect(calculador.registrarBloque(100), isNull);

    tiempo = const Duration(milliseconds: 250);

    final progreso = calculador.registrarBloque(100)!;

    expect(progreso.bytesRecibidos, 300);

    tiempo = const Duration(milliseconds: 499);

    expect(calculador.registrarBloque(100), isNull);

    tiempo = const Duration(milliseconds: 500);

    expect(calculador.registrarBloque(100)!.bytesRecibidos, 500);
  });

  test('Notifica inmediatamente al recibir todos los bytes', () {
    final calculador = crear();

    tiempo = const Duration(milliseconds: 10);

    final progreso = calculador.registrarBloque(1000)!;

    expect(progreso.porcentaje, 100);
    expect(progreso.bytesPendientes, 0);
    expect(progreso.segundosRestantes, 0);
    expect(progreso.transferenciaCompleta, isTrue);
  });

  for (final bloque in [0, -1]) {
    test('Rechaza bloque invalido $bloque', () {
      final calculador = crear();

      expect(() => calculador.registrarBloque(bloque), throwsArgumentError);

      expect(calculador.actual.bytesRecibidos, 0);
    });
  }

  test('Rechaza exceso sin modificar el progreso', () {
    final calculador = crear();

    calculador.registrarBloque(800);

    expect(() => calculador.registrarBloque(201), throwsStateError);

    expect(calculador.actual.bytesRecibidos, 800);
  });

  test('Rechaza bloques despues del total', () {
    final calculador = crear();

    calculador.registrarBloque(1000);

    expect(() => calculador.registrarBloque(1), throwsStateError);

    expect(calculador.actual.porcentaje, 100);
  });

  test('Conserva instantaneas anteriores inmutables', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 1);

    final primero = calculador.registrarBloque(100)!;

    tiempo = const Duration(seconds: 2);

    final segundo = calculador.registrarBloque(200)!;

    expect(primero.bytesRecibidos, 100);
    expect(segundo.bytesRecibidos, 300);
    expect(calculador.actual.bytesRecibidos, 300);
  });

  test('Detecta retroceso del reloj sin perder estado', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 2);

    calculador.registrarBloque(100);

    tiempo = const Duration(seconds: 1);

    expect(() => calculador.registrarBloque(100), throwsStateError);

    expect(calculador.actual.bytesRecibidos, 100);
  });

  test('Utiliza tiempo relativo al inicio', () {
    tiempo = const Duration(seconds: 20);

    final calculador = crear();

    tiempo = const Duration(seconds: 22);

    final progreso = calculador.registrarBloque(500)!;

    expect(progreso.tiempoTranscurrido, const Duration(seconds: 2));

    expect(progreso.bytesPorSegundo, 250);
  });

  test('Actualiza velocidad promedio con nuevos bloques', () {
    final calculador = crear();

    tiempo = const Duration(seconds: 1);

    final primero = calculador.registrarBloque(100)!;

    tiempo = const Duration(seconds: 2);

    final segundo = calculador.registrarBloque(300)!;

    expect(primero.bytesPorSegundo, 100);
    expect(segundo.bytesPorSegundo, 200);
    expect(segundo.segundosRestantes, 3);
  });

  test('Admite una transferencia de un byte', () {
    final calculador = crear(total: 1);

    final progreso = calculador.registrarBloque(1)!;

    expect(progreso.porcentaje, 100);
    expect(progreso.bytesPorSegundo, isNull);
    expect(progreso.segundosRestantes, 0);
  });

  test('Reloj monotono predeterminado operativo', () {
    final calculador = CalculadorProgresoDescargaApk(bytesTotales: 100);

    final progreso = calculador.registrarBloque(100)!;

    expect(progreso.transferenciaCompleta, isTrue);
    expect(progreso.tiempoTranscurrido.isNegative, isFalse);
  });
}
