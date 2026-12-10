import 'package:flutter_test/flutter_test.dart';
import 'package:neuromedex/models/actualizacion_aplicacion.dart';

Map<String, dynamic> versionValida() => {
  'plataforma': 'android',
  'canal': 'beta',
  'version_nombre': '1.1.0',
  'version_codigo': 10,
  'version_minima': 5,
  'identificador_paquete': paqueteAndroidOficial,
  'url_descarga': 'https://descargas.neuromedx.site/android/neuromedx-10.apk',
  'tamano_bytes': 100000000,
  'sha256': List.filled(64, 'a').join(),
  'certificado_sha256': certificadoAndroidOficial,
  'notas_version': 'Mejoras de seguridad y estabilidad.',
  'fecha_publicacion': '2026-12-03T12:00:00Z',
};

Map<String, dynamic> respuesta({
  int instalada = 5,
  String estado = 'actualizacion_disponible',
  bool disponible = true,
  bool obligatoria = false,
  bool publicada = true,
}) => {
  'plataforma': 'android',
  'canal': 'beta',
  'estado': estado,
  'version_instalada': instalada,
  'actualizacion_disponible': disponible,
  'actualizacion_obligatoria': obligatoria,
  'ultima_version': publicada ? versionValida() : null,
};

ActualizacionAplicacion interpretar(
  Map<String, dynamic> datos, {
  int instalada = 5,
}) => ActualizacionAplicacion.fromJson(
  datos,
  codigoInstalado: instalada,
  canalSolicitado: 'beta',
);

void main() {
  group('Contrato canonico de canales', () {
    test('Identificador no autorizado en respuesta rechazado', () {
      final datos = respuesta();
      datos['canal'] = 'stable';

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Identificador no autorizado en publicacion rechazado', () {
      final datos = respuesta();
      datos['ultima_version']['canal'] = 'stable';

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Publicacion completa del canal estable aceptada', () {
      final datos = respuesta();
      datos['canal'] = 'estable';
      datos['ultima_version']['canal'] = 'estable';

      final resultado = ActualizacionAplicacion.fromJson(
        datos,
        codigoInstalado: datos['version_instalada'] as int,
        canalSolicitado: 'estable',
      );

      expect(resultado.canal, 'estable');
      expect(resultado.ultimaVersion?.canal, 'estable');
    });
  });

  group('Contrato estricto', () {
    test('Rechaza campo adicional en respuesta', () {
      final datos = respuesta();
      datos['desconocido'] = true;

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Rechaza campo adicional en metadatos', () {
      final datos = versionValida();
      datos['desconocido'] = true;

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });

    test('Rechaza campo obligatorio ausente', () {
      final datos = versionValida();
      datos.remove('sha256');

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });
  });

  group('Calendario estricto', () {
    final fechasInvalidas = {
      'Febrero inexistente': '2026-02-30T12:00:00Z',
      'Bisiesto incorrecto': '2026-02-29T12:00:00Z',
      'Mes trece': '2026-13-01T12:00:00Z',
      'Dia cero': '2026-12-00T12:00:00Z',
      'Hora veinticuatro': '2026-12-03T24:00:00Z',
      'Minuto sesenta': '2026-12-03T12:60:00Z',
      'Segundo sesenta': '2026-12-03T12:00:60Z',
      'Zona horaria incorrecta': '2026-12-03T12:00:00+24:00',
      'Minuto de zona incorrecto': '2026-12-03T12:00:00+01:60',
      'Anio cero': '0000-12-03T12:00:00Z',
      'Separador incorrecto': '2026-12-03 12:00:00Z',
      'Contenido adicional': '2026-12-03T12:00:00Z ',
    };

    for (final caso in fechasInvalidas.entries) {
      test(caso.key, () {
        final datos = versionValida();
        datos['fecha_publicacion'] = caso.value;

        expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
      });
    }

    test('Acepta fecha bisiesta valida', () {
      final datos = versionValida();
      datos['fecha_publicacion'] = '2028-02-29T12:00:00Z';

      final version = VersionAplicacion.fromJson(datos);

      expect(version.fechaPublicacion, DateTime.utc(2028, 2, 29, 12));
    });

    test('Normaliza zona horaria negativa', () {
      final datos = versionValida();
      datos['fecha_publicacion'] = '2026-12-03T06:00:00-06:00';

      final version = VersionAplicacion.fromJson(datos);

      expect(version.fechaPublicacion, DateTime.utc(2026, 12, 3, 12));
    });

    test('Acepta precision de microsegundos', () {
      final datos = versionValida();
      datos['fecha_publicacion'] = '2026-12-03T12:00:00.123456Z';

      final version = VersionAplicacion.fromJson(datos);

      expect(version.fechaPublicacion.millisecond, 123);
      expect(version.fechaPublicacion.microsecond, 456);
    });
  });

  group('Longitud Unicode', () {
    test('Acepta 5000 puntos de codigo Unicode', () {
      final datos = versionValida();
      datos['notas_version'] = List.filled(5000, '\u{1F600}').join();

      final version = VersionAplicacion.fromJson(datos);

      expect(version.notas.runes.length, 5000);
    });

    test('Rechaza 5001 puntos de codigo Unicode', () {
      final datos = versionValida();
      datos['notas_version'] = List.filled(5001, '\u{1F600}').join();

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });
  });
  group('Estados validos', () {
    test('Sin publicaciones', () {
      final resultado = interpretar(
        respuesta(
          estado: 'sin_publicaciones',
          disponible: false,
          publicada: false,
        ),
      );

      expect(resultado.estado, EstadoActualizacion.sinPublicaciones);
      expect(resultado.ultimaVersion, isNull);
      expect(resultado.permiteDescarga, isFalse);
    });

    test('Actualizacion opcional en version minima', () {
      final resultado = interpretar(respuesta());

      expect(resultado.estado, EstadoActualizacion.disponible);
      expect(resultado.permiteDescarga, isTrue);
      expect(resultado.obligatoria, isFalse);
    });

    test('Actualizacion opcional en version intermedia', () {
      final resultado = interpretar(respuesta(instalada: 9), instalada: 9);

      expect(resultado.permiteDescarga, isTrue);
    });

    test('Actualizacion requerida', () {
      final resultado = interpretar(
        respuesta(
          instalada: 4,
          estado: 'actualizacion_requerida',
          obligatoria: true,
        ),
        instalada: 4,
      );

      expect(resultado.estado, EstadoActualizacion.requerida);
      expect(resultado.obligatoria, isTrue);
      expect(resultado.permiteDescarga, isTrue);
    });

    test('Version actualizada', () {
      final resultado = interpretar(
        respuesta(instalada: 10, estado: 'actualizado', disponible: false),
        instalada: 10,
      );

      expect(resultado.estado, EstadoActualizacion.actualizado);
      expect(resultado.permiteDescarga, isFalse);
    });

    test('Version superior sin downgrade', () {
      final resultado = interpretar(
        respuesta(instalada: 11, estado: 'version_superior', disponible: false),
        instalada: 11,
      );

      expect(resultado.estado, EstadoActualizacion.versionSuperior);
      expect(resultado.permiteDescarga, isFalse);
    });
  });

  group('Seguridad URL', () {
    final direcciones = {
      'HTTP': 'http://descargas.neuromedx.site/android/app.apk',
      'Dominio externo': 'https://ejemplo.com/android/app.apk',
      'Subdominio falso':
          'https://descargas.neuromedx.site.ejemplo.com/android/app.apk',
      'Credenciales':
          'https://usuario@descargas.neuromedx.site/android/app.apk',
      'Puerto alternativo':
          'https://descargas.neuromedx.site:8443/android/app.apk',
      'Parametros': 'https://descargas.neuromedx.site/android/app.apk?a=1',
      'Fragmento': 'https://descargas.neuromedx.site/android/app.apk#archivo',
      'Traversal': 'https://descargas.neuromedx.site/android/../app.apk',
      'Extension incorrecta':
          'https://descargas.neuromedx.site/android/app.zip',
      'Ruta incorrecta': 'https://descargas.neuromedx.site/archivos/app.apk',
    };

    for (final caso in direcciones.entries) {
      test(caso.key, () {
        final datos = versionValida();
        datos['url_descarga'] = caso.value;

        expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
      });
    }
  });

  group('Identidad e integridad', () {
    final casos = <String, MapEntry<String, dynamic>>{
      'Paquete incorrecto': const MapEntry(
        'identificador_paquete',
        'com.otro.app',
      ),
      'Certificado incorrecto': MapEntry(
        'certificado_sha256',
        List.filled(64, 'b').join(),
      ),
      'Hash demasiado corto': const MapEntry('sha256', 'abc'),
      'Hash no hexadecimal': MapEntry('sha256', List.filled(64, 'z').join()),
      'Plataforma incorrecta': const MapEntry('plataforma', 'ios'),
    };

    for (final caso in casos.entries) {
      test(caso.key, () {
        final datos = versionValida();
        datos[caso.value.key] = caso.value.value;

        expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
      });
    }
  });

  group('Versiones y limites', () {
    final casos = <String, MapEntry<String, dynamic>>{
      'Codigo cero': const MapEntry('version_codigo', 0),
      'Codigo excesivo': const MapEntry('version_codigo', 2100000001),
      'Codigo como texto': const MapEntry('version_codigo', '10'),
      'Minima superior': const MapEntry('version_minima', 11),
      'Minima cero': const MapEntry('version_minima', 0),
      'Nombre invalido': const MapEntry('version_nombre', 'version diez'),
      'APK vacio': const MapEntry('tamano_bytes', 0),
      'APK demasiado grande': const MapEntry('tamano_bytes', 536870913),
    };

    for (final caso in casos.entries) {
      test(caso.key, () {
        final datos = versionValida();
        datos[caso.value.key] = caso.value.value;

        expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
      });
    }
  });

  group('Consistencia de respuesta', () {
    test('Estado desconocido', () {
      final datos = respuesta();
      datos['estado'] = 'desconocido';

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Canal distinto al solicitado', () {
      final datos = respuesta();
      datos['canal'] = 'estable';

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Canal de publicacion inconsistente', () {
      final datos = respuesta();
      datos['ultima_version']['canal'] = 'estable';

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Version instalada inconsistente', () {
      final datos = respuesta();
      datos['version_instalada'] = 6;

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Disponibilidad contradictoria', () {
      final datos = respuesta();
      datos['actualizacion_disponible'] = false;

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Obligatoriedad contradictoria', () {
      final datos = respuesta();
      datos['actualizacion_obligatoria'] = true;

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Metadatos ausentes', () {
      final datos = respuesta();
      datos.remove('ultima_version');

      expect(() => interpretar(datos), throwsFormatException);
    });

    test('Downgrade anunciado como actualizacion', () {
      final datos = respuesta(instalada: 11);

      expect(() => interpretar(datos, instalada: 11), throwsFormatException);
    });
  });

  group('Notas y fecha', () {
    test('Notas vacias', () {
      final datos = versionValida();
      datos['notas_version'] = '   ';

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });

    test('Notas excesivas', () {
      final datos = versionValida();
      datos['notas_version'] = List.filled(5001, 'a').join();

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });

    test('Fecha sin zona horaria', () {
      final datos = versionValida();
      datos['fecha_publicacion'] = '2026-12-03T12:00:00';

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });

    test('Fecha invalida', () {
      final datos = versionValida();
      datos['fecha_publicacion'] = 'invalida';

      expect(() => VersionAplicacion.fromJson(datos), throwsFormatException);
    });
  });
}
