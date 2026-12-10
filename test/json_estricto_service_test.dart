import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:neuromedex/services/actualizaciones_service.dart';
import 'package:neuromedex/services/json_estricto_service.dart';

void main() {
  Object? decodificar(String texto) {
    return JsonEstrictoService.decodificar(texto);
  }

  group('JSON estricto', () {
    test('Objeto valido', () {
      expect(decodificar('{"version_codigo":10,"canal":"beta"}'), {
        'version_codigo': 10,
        'canal': 'beta',
      });
    });

    test('Rechaza clave duplicada en raiz', () {
      expect(
        () => decodificar('{"codigo":10,"codigo":20}'),
        throwsFormatException,
      );
    });

    test('Rechaza duplicado aunque los valores sean iguales', () {
      expect(
        () => decodificar('{"codigo":10,"codigo":10}'),
        throwsFormatException,
      );
    });

    test('Rechaza clave duplicada en objeto interno', () {
      expect(
        () => decodificar('{"ultima_version":{"sha256":"a","sha256":"b"}}'),
        throwsFormatException,
      );
    });

    test('Rechaza clave duplicada dentro de arreglo', () {
      expect(
        () => decodificar('{"versiones":[{"codigo":1,"codigo":2}]}'),
        throwsFormatException,
      );
    });

    test('Rechaza claves equivalentes por escape Unicode', () {
      expect(
        () => decodificar(r'{"codigo":1,"\u0063odigo":2}'),
        throwsFormatException,
      );
    });

    test('Rechaza claves equivalentes con caracteres escapados', () {
      expect(
        () => decodificar(r'{"a\"b":1,"a\u0022b":2}'),
        throwsFormatException,
      );
    });

    test('Acepta claves iguales en objetos independientes', () {
      expect(decodificar('{"a":{"codigo":1},"b":{"codigo":2}}'), {
        'a': {'codigo': 1},
        'b': {'codigo': 2},
      });
    });

    test('Acepta claves iguales en objetos de un arreglo', () {
      expect(decodificar('[{"codigo":1},{"codigo":2}]'), [
        {'codigo': 1},
        {'codigo': 2},
      ]);
    });

    test('Distingue mayusculas y minusculas', () {
      expect(decodificar('{"codigo":1,"Codigo":2}'), {
        'codigo': 1,
        'Codigo': 2,
      });
    });

    test('No confunde texto escapado con claves JSON', () {
      const texto = r'{"notas":"{\"codigo\":1,\"codigo\":2}"}';

      expect(decodificar(texto), jsonDecode(texto));
    });

    test('Acepta numeros, booleanos y valores nulos', () {
      const texto = '''
        {
          "a": -12.5e2,
          "b": true,
          "c": false,
          "d": null,
          "e": [],
          "f": {}
        }
      ''';

      expect(decodificar(texto), jsonDecode(texto));
    });

    test('Rechaza coma final en objeto', () {
      expect(() => decodificar('{"a":1,}'), throwsFormatException);
    });

    test('Rechaza coma final en arreglo', () {
      expect(() => decodificar('[1,2,]'), throwsFormatException);
    });

    test('Rechaza cadena sin cerrar', () {
      expect(() => decodificar('{"a":"texto}'), throwsFormatException);
    });

    test('Rechaza escape JSON invalido', () {
      expect(() => decodificar(r'{"a":"\q"}'), throwsFormatException);
    });

    test('Rechaza contenido adicional', () {
      expect(() => decodificar('{"a":1}{"b":2}'), throwsFormatException);
    });

    test('Acepta profundidad maxima', () {
      final texto =
          '${List.filled(32, '[').join()}'
          '0'
          '${List.filled(32, ']').join()}';

      expect(decodificar(texto), jsonDecode(texto));
    });

    test('Rechaza profundidad excesiva', () {
      final texto =
          '${List.filled(33, '[').join()}'
          '0'
          '${List.filled(33, ']').join()}';

      expect(() => decodificar(texto), throwsFormatException);
    });

    test('Rechaza longitud excesiva', () {
      final texto = List.filled(65537, ' ').join();

      expect(() => decodificar(texto), throwsFormatException);
    });
  });

  group('Integracion HTTP', () {
    Future<void> comprobarRechazo(String cuerpo) async {
      final servicio = ActualizacionesService(
        crearCliente: () => MockClient(
          (_) async => http.Response(
            cuerpo,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );

      await expectLater(
        servicio.consultar(versionCodigo: 5),
        throwsA(
          isA<ActualizacionException>().having(
            (error) => error.tipo,
            'tipo',
            TipoErrorActualizacion.respuestaInvalida,
          ),
        ),
      );
    }

    test('HTTP rechaza claves duplicadas', () async {
      await comprobarRechazo('{"version_instalada":5,"version_instalada":10}');
    });

    test('HTTP rechaza duplicados en metadatos internos', () async {
      await comprobarRechazo('{"ultima_version":{"sha256":"a","sha256":"b"}}');
    });

    test('HTTP rechaza duplicados con escape Unicode', () async {
      await comprobarRechazo(r'{"canal":"beta","\u0063anal":"estable"}');
    });

    test('HTTP rechaza profundidad excesiva', () async {
      final cuerpo =
          '${List.filled(33, '[').join()}'
          '0'
          '${List.filled(33, ']').join()}';

      await comprobarRechazo(cuerpo);
    });
  });
}
