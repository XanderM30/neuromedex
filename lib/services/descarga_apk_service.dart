import 'dart:io';

import '../models/actualizacion_aplicacion.dart';
import '../models/progreso_descarga_apk.dart';
import 'almacenamiento_actualizaciones_service.dart';
import 'limpieza_apk_service.dart';
import 'integridad_apk_service.dart';
import 'transferencia_apk_service.dart';

enum TipoErrorDescargaApk {
  descargaActiva,
  tamanoInvalido,
  cancelada,
  almacenamiento,
  escritura,
  longitudInvalida,
  limpieza,
}

enum CausaOriginalApk { inesperada, limpieza }

class DescargaApkException implements Exception {
  final TipoErrorDescargaApk tipo;

  // Solo se conserva una clasificacion tipificada.
  // No se almacenan excepciones, mensajes ni trazas.
  final Enum? causaOriginal;

  final Duration? reintentarDespues;

  const DescargaApkException(
    this.tipo, {
    this.causaOriginal,
    this.reintentarDespues,
  });

  static Enum clasificarCausa(Object error) {
    if (error is DescargaApkException) {
      return error.causaOriginal ?? error.tipo;
    }

    if (error is TransferenciaApkException) {
      return error.tipo;
    }

    if (error is IntegridadApkException) {
      return error.tipo;
    }

    if (error is AlmacenamientoActualizacionesException) {
      return error.tipo;
    }

    if (error is LimpiezaApkException) {
      return CausaOriginalApk.limpieza;
    }

    return CausaOriginalApk.inesperada;
  }

  @override
  String toString() =>
      'No fue posible completar la descarga de la actualizacion.';
}

class ArchivoApkTemporal {
  final String ruta;
  final String directorio;
  final int tamanoBytes;

  const ArchivoApkTemporal._({
    required this.ruta,
    required this.directorio,
    required this.tamanoBytes,
  });
}

class DescargaApkService {
  static const prefijoTemporal = 'neuromedx_apk_';
  static const nombreTemporal = 'descarga.part';

  final AlmacenamientoActualizacionesService _almacenamiento;
  final TransferenciaApkService _transferencia;
  final Directory Function(String) _resolverDirectorio;

  bool _activa = false;
  bool _cancelada = false;

  DescargaApkService({
    AlmacenamientoActualizacionesService? almacenamiento,
    TransferenciaApkService? transferencia,
    Directory Function(String)? resolverDirectorio,
  }) : _almacenamiento =
           almacenamiento ?? AlmacenamientoActualizacionesService(),
       _transferencia = transferencia ?? TransferenciaApkService(),
       _resolverDirectorio = resolverDirectorio ?? Directory.new;

  bool get activa => _activa;

  bool cancelar() {
    if (!_activa || _cancelada) {
      return false;
    }

    _cancelada = true;
    _transferencia.cancelar();

    return true;
  }

  void _comprobarCancelacion() {
    if (_cancelada) {
      throw const DescargaApkException(TipoErrorDescargaApk.cancelada);
    }
  }

  Future<void> _comprobarRutaTemporal(
    Directory temporal,
    Directory raiz, {
    File? archivo,
  }) async {
    final tipoRaiz = await FileSystemEntity.type(raiz.path, followLinks: false);

    final tipoTemporal = await FileSystemEntity.type(
      temporal.path,
      followLinks: false,
    );

    if (tipoRaiz != FileSystemEntityType.directory ||
        tipoTemporal != FileSystemEntityType.directory) {
      throw const DescargaApkException(TipoErrorDescargaApk.escritura);
    }

    final raizReal = await raiz.resolveSymbolicLinks();
    final padreReal = await temporal.parent.resolveSymbolicLinks();

    if (raizReal != raiz.path || padreReal != raizReal) {
      throw const DescargaApkException(TipoErrorDescargaApk.escritura);
    }

    if (archivo != null) {
      final tipoArchivo = await FileSystemEntity.type(
        archivo.path,
        followLinks: false,
      );

      if (tipoArchivo != FileSystemEntityType.file) {
        throw const DescargaApkException(TipoErrorDescargaApk.escritura);
      }
    }
  }

  Future<ArchivoApkTemporal> descargar({
    required Uri url,
    required int tamanoEsperado,
    void Function(ProgresoDescargaApk)? alProgreso,
  }) async {
    if (_activa) {
      throw const DescargaApkException(TipoErrorDescargaApk.descargaActiva);
    }

    if (tamanoEsperado < 1 || tamanoEsperado > maximoTamanoApk) {
      throw const DescargaApkException(TipoErrorDescargaApk.tamanoInvalido);
    }

    _activa = true;
    _cancelada = false;

    Directory? temporal;
    Directory? raizLimpieza;
    RandomAccessFile? escritor;

    var completada = false;
    var escritos = 0;
    Enum? causaOriginal;
    Duration? esperaOriginal;

    try {
      try {
        final almacenamiento = await _almacenamiento.preparar(
          tamanoBytes: tamanoEsperado,
        );

        _comprobarCancelacion();

        final solicitada = _resolverDirectorio(almacenamiento.directorio);

        if (await FileSystemEntity.type(solicitada.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          throw const DescargaApkException(TipoErrorDescargaApk.almacenamiento);
        }

        final raiz = Directory(await solicitada.resolveSymbolicLinks());

        raizLimpieza = raiz;

        _comprobarCancelacion();

        temporal = await raiz.createTemp(prefijoTemporal);

        _comprobarCancelacion();

        final archivo = File(
          '${temporal.path}${Platform.pathSeparator}$nombreTemporal',
        );

        await _comprobarRutaTemporal(temporal, raiz);

        _comprobarCancelacion();

        await archivo.create(exclusive: true);

        await _comprobarRutaTemporal(temporal, raiz, archivo: archivo);

        _comprobarCancelacion();

        final salida = await archivo.open(mode: FileMode.write);

        escritor = salida;

        _comprobarCancelacion();

        final calculador = CalculadorProgresoDescargaApk(
          bytesTotales: tamanoEsperado,
        );

        alProgreso?.call(calculador.actual);

        _comprobarCancelacion();

        final recibidos = await _transferencia.transferir(
          url: url,
          tamanoEsperado: tamanoEsperado,
          recibirBloque: (bloque) async {
            _comprobarCancelacion();

            if (bloque.length > tamanoEsperado - escritos) {
              throw const DescargaApkException(
                TipoErrorDescargaApk.longitudInvalida,
              );
            }

            await salida.writeFrom(bloque);

            escritos += bloque.length;

            _comprobarCancelacion();

            final progreso = calculador.registrarBloque(bloque.length);

            if (progreso != null) {
              alProgreso?.call(progreso);
            }

            _comprobarCancelacion();
          },
        );

        _comprobarCancelacion();

        await salida.flush();

        _comprobarCancelacion();

        await salida.close();

        escritor = null;

        _comprobarCancelacion();

        await _comprobarRutaTemporal(temporal, raiz, archivo: archivo);

        _comprobarCancelacion();

        final longitudFisica = await archivo.length();

        _comprobarCancelacion();

        if (recibidos != tamanoEsperado ||
            escritos != tamanoEsperado ||
            longitudFisica != tamanoEsperado) {
          throw const DescargaApkException(
            TipoErrorDescargaApk.longitudInvalida,
          );
        }

        final resultado = ArchivoApkTemporal._(
          ruta: archivo.path,
          directorio: temporal.path,
          tamanoBytes: longitudFisica,
        );

        completada = true;

        return resultado;
      } on TransferenciaApkException catch (error) {
        if (error.falloLiberacion) {
          throw DescargaApkException(
            TipoErrorDescargaApk.limpieza,
            causaOriginal: error.tipo,
            reintentarDespues: error.reintentarDespues,
          );
        }

        if (_cancelada || error.tipo == TipoErrorTransferenciaApk.cancelada) {
          throw const DescargaApkException(TipoErrorDescargaApk.cancelada);
        }

        rethrow;
      } on AlmacenamientoActualizacionesException {
        _comprobarCancelacion();
        rethrow;
      } on FileSystemException {
        _comprobarCancelacion();

        throw const DescargaApkException(TipoErrorDescargaApk.escritura);
      }
    } catch (error) {
      causaOriginal = DescargaApkException.clasificarCausa(error);

      if (error is TransferenciaApkException) {
        esperaOriginal = error.reintentarDespues;
      } else if (error is DescargaApkException) {
        esperaOriginal = error.reintentarDespues;
      }

      rethrow;
    } finally {
      var falloLimpieza = false;

      try {
        if (escritor != null) {
          try {
            await escritor.close();
          } catch (_) {
            falloLimpieza = true;
          }
        }

        if (!completada && temporal != null) {
          try {
            if (raizLimpieza == null) {
              throw const LimpiezaApkException();
            }

            await LimpiezaApkService().eliminarTemporal(
              temporal,
              raiz: raizLimpieza,
            );
          } catch (_) {
            falloLimpieza = true;
          }
        }
      } finally {
        _activa = false;
        _cancelada = false;
      }

      if (falloLimpieza) {
        throw DescargaApkException(
          TipoErrorDescargaApk.limpieza,
          causaOriginal: causaOriginal,
          reintentarDespues: esperaOriginal,
        );
      }
    }
  }
}
