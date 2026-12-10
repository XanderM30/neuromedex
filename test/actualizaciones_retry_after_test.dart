import 'dart:io' show HttpDate;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:neuromedex/services/actualizaciones_service.dart';

void main() {
  final ahora = DateTime.utc(2026, 12, 7, 12);

  Future<Duration?> consultar(
    String cabecera, {
    int codigo = 429,
    DateTime? reloj,
  }) async {
    final servicio = ActualizacionesService(
      ahora: () => reloj ?? ahora,
      crearCliente: () => MockClient(
        (_) async =>
            http.Response('{}', codigo, headers: {'retry-after': cabecera}),
      ),
    );

    try {
      await servicio.consultar(versionCodigo: 5);
    } on ActualizacionException catch (error) {
      expect(error.codigoHttp, codigo);

      expect(
        error.tipo,
        codigo == 429
            ? TipoErrorActualizacion.limiteSolicitudes
            : TipoErrorActualizacion.servicioNoDisponible,
      );

      return error.reintentarDespues;
    }

    fail('Se esperaba una excepcion HTTP controlada.');
  }

  test('Retry-After acepta fecha HTTP futura', () async {
    final fecha = HttpDate.format(ahora.add(const Duration(seconds: 120)));

    expect(await consultar(fecha), const Duration(seconds: 120));
  });

  test('Retry-After fecha HTTP funciona con 503', () async {
    final fecha = HttpDate.format(ahora.add(const Duration(minutes: 5)));

    expect(await consultar(fecha, codigo: 503), const Duration(minutes: 5));
  });

  test('Retry-After fecha vencida aplica minimo', () async {
    final fecha = HttpDate.format(ahora.subtract(const Duration(minutes: 1)));

    expect(await consultar(fecha), const Duration(seconds: 1));
  });

  test('Retry-After fecha lejana aplica limite diario', () async {
    final fecha = HttpDate.format(ahora.add(const Duration(days: 10)));

    expect(await consultar(fecha), const Duration(days: 1));
  });

  test('Retry-After fecha invalida aplica valor seguro', () async {
    expect(await consultar('fecha-invalida'), const Duration(seconds: 60));
  });

  test('Retry-After redondea fracciones hacia arriba', () async {
    final fecha = HttpDate.format(ahora.add(const Duration(seconds: 2)));

    expect(
      await consultar(
        fecha,
        reloj: ahora.add(const Duration(milliseconds: 500)),
      ),
      const Duration(seconds: 2),
    );
  });
}
