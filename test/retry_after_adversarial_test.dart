import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:neuromedex/services/retry_after_service.dart';

void main() {
  final referencia = DateTime.utc(2026, 12, 7, 12);

  Duration interpretar(
    String? valor, {
    int predeterminado = 30,
    DateTime? ahora,
  }) {
    return RetryAfterService.interpretar(
      valor,
      predeterminado: Duration(seconds: predeterminado),
      ahora: () => ahora ?? referencia,
    );
  }

  group('Retry-After adversarial', () {
    test('Acepta ceros iniciales', () {
      expect(interpretar('000120'), const Duration(seconds: 120));
    });

    test('Acepta exactamente el limite numerico inferior', () {
      expect(interpretar('1'), const Duration(seconds: 1));
    });

    test('Acepta exactamente 30 segundos', () {
      expect(interpretar('30'), const Duration(seconds: 30));
    });

    test('Acepta exactamente el limite superior', () {
      expect(interpretar('86400'), const Duration(days: 1));
    });

    test('Conserva un segundo por debajo del limite superior', () {
      expect(interpretar('86399'), const Duration(seconds: 86399));
    });

    test('Limita un segundo por encima del maximo', () {
      expect(interpretar('86401'), const Duration(days: 1));
    });

    test('Rechaza signo positivo', () {
      expect(interpretar('+120'), const Duration(seconds: 30));
    });

    test('Rechaza notacion cientifica', () {
      expect(interpretar('1e3'), const Duration(seconds: 30));
    });

    test('Rechaza digitos Unicode no ASCII', () {
      expect(interpretar('\u0661\u0662\u0660'), const Duration(seconds: 30));
    });

    test('Rechaza caracter nulo incrustado', () {
      expect(interpretar('12\u00000'), const Duration(seconds: 30));
    });

    test('Rechaza salto de linea incrustado', () {
      expect(interpretar('12\n0'), const Duration(seconds: 30));
    });

    test('Rechaza encabezados concatenados', () {
      expect(interpretar('120, 300'), const Duration(seconds: 30));
    });

    test('Procesa desbordamiento dentro de longitud permitida', () {
      expect(
        interpretar(List.filled(128, '9').join()),
        const Duration(days: 1),
      );
    });

    test('Rechaza longitud superior a 128 caracteres', () {
      expect(
        interpretar(List.filled(129, '9').join()),
        const Duration(seconds: 30),
      );
    });

    test('Redondea diferencia inferior a un segundo', () {
      final fecha = HttpDate.format(referencia.add(const Duration(seconds: 1)));

      expect(
        interpretar(
          fecha,
          ahora: referencia.add(const Duration(milliseconds: 999)),
        ),
        const Duration(seconds: 1),
      );
    });

    test('Fecha exactamente igual al reloj', () {
      expect(
        interpretar(HttpDate.format(referencia)),
        const Duration(seconds: 1),
      );
    });

    test('Fecha exactamente a 24 horas', () {
      final fecha = HttpDate.format(referencia.add(const Duration(days: 1)));

      expect(interpretar(fecha), const Duration(days: 1));
    });

    test('Valor numerico independiente del reloj UTC', () {
      expect(
        interpretar(
          '120',
          ahora: referencia.subtract(const Duration(days: 365)),
        ),
        const Duration(seconds: 120),
      );

      expect(
        interpretar('120', ahora: referencia.add(const Duration(days: 365))),
        const Duration(seconds: 120),
      );
    });

    test('Respeta predeterminados de cada consumidor', () {
      for (final valor in [null, '', 'invalido']) {
        expect(
          interpretar(valor, predeterminado: 30),
          const Duration(seconds: 30),
        );

        expect(
          interpretar(valor, predeterminado: 60),
          const Duration(seconds: 60),
        );
      }
    });

    test('Valores validos independientes del predeterminado', () {
      for (final valor in ['1', '30', '120', '86400']) {
        expect(
          interpretar(valor, predeterminado: 30),
          interpretar(valor, predeterminado: 60),
        );
      }
    });
  });
}
