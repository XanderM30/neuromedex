import 'dart:io';

import '../models/actualizacion_aplicacion.dart';
import '../models/progreso_descarga_apk.dart';
import 'almacenamiento_actualizaciones_service.dart';
import 'descarga_apk_service.dart';
import 'integridad_apk_service.dart';
import 'limpieza_apk_service.dart';

enum EstadoDescargaVerificada { inactiva, descargando, verificando, limpiando }

class ArchivoApkConIntegridad {
  final ArchivoApkTemporal archivo;
  final ResultadoIntegridadApk integridad;

  const ArchivoApkConIntegridad._({
    required this.archivo,
    required this.integridad,
  });

  String get ruta => archivo.ruta;
  int get tamanoBytes => integridad.tamanoBytes;
  String get sha256 => integridad.sha256Calculado;
}

class DescargaVerificadaApkService {
  // Coordinacion entre instancias dentro del mismo isolate.
  static final _reservas =
      <String, WeakReference<DescargaVerificadaApkService>>{};

  String? _raizReservada;

  Future<void> _reservarRaiz(Directory raiz) async {
    final tipo = await FileSystemEntity.type(raiz.path, followLinks: false);

    if (tipo != FileSystemEntityType.directory &&
        tipo != FileSystemEntityType.notFound) {
      throw const LimpiezaApkException();
    }

    final ruta = tipo == FileSystemEntityType.notFound
        ? raiz.absolute.path
        : await raiz.resolveSymbolicLinks();

    _reservas.removeWhere((_, referencia) => referencia.target == null);

    final anterior = _raizReservada;

    if (anterior != null && anterior != ruta) {
      throw const LimpiezaApkException();
    }

    final propietario = _reservas[ruta]?.target;

    if (propietario != null && !identical(propietario, this)) {
      throw const DescargaApkException(TipoErrorDescargaApk.descargaActiva);
    }

    // No hay operaciones asincronas entre comprobar y reservar.
    _reservas[ruta] = WeakReference(this);
    _raizReservada = ruta;
  }

  void _liberarRaizSiCorresponde() {
    if (_pendiente != null) {
      return;
    }

    final ruta = _raizReservada;

    if (ruta != null && identical(_reservas[ruta]?.target, this)) {
      _reservas.remove(ruta);
    }

    _raizReservada = null;
  }

  final DescargaApkService _descarga;
  final IntegridadApkService _integridad;
  final LimpiezaApkService _limpieza;
  final AlmacenamientoActualizacionesService _almacenamiento;
  final Directory Function(String) _resolverDirectorio;

  EstadoDescargaVerificada _estado = EstadoDescargaVerificada.inactiva;

  bool _cancelada = false;

  ArchivoApkConIntegridad? _pendiente;

  DescargaVerificadaApkService({
    DescargaApkService? descarga,
    IntegridadApkService? integridad,
    LimpiezaApkService? limpieza,
    AlmacenamientoActualizacionesService? almacenamiento,
    Directory Function(String)? resolverDirectorio,
  }) : _descarga =
           descarga ??
           DescargaApkService(
             almacenamiento: almacenamiento,
             resolverDirectorio: resolverDirectorio,
           ),
       _integridad = integridad ?? IntegridadApkService(),
       _limpieza = limpieza ?? LimpiezaApkService(),
       _almacenamiento =
           almacenamiento ?? AlmacenamientoActualizacionesService(),
       _resolverDirectorio = resolverDirectorio ?? Directory.new;

  EstadoDescargaVerificada get estado => _estado;

  bool get activa => _estado != EstadoDescargaVerificada.inactiva;

  ArchivoApkConIntegridad? get pendiente => _pendiente;

  bool cancelar() {
    if (_cancelada ||
        (_estado != EstadoDescargaVerificada.descargando &&
            _estado != EstadoDescargaVerificada.verificando)) {
      return false;
    }

    _cancelada = true;
    _descarga.cancelar();

    return true;
  }

  void _comprobarCancelacion() {
    if (_cancelada) {
      throw const DescargaApkException(TipoErrorDescargaApk.cancelada);
    }
  }

  void _comprobarInactiva() {
    if (activa) {
      throw const DescargaApkException(TipoErrorDescargaApk.descargaActiva);
    }
  }

  Future<ArchivoApkConIntegridad> descargar({
    required Uri url,
    required int tamanoEsperado,
    required String sha256Esperado,
    void Function(ProgresoDescargaApk)? alProgreso,
    void Function()? alVerificar,
  }) async {
    _comprobarInactiva();

    if (_pendiente != null) {
      throw StateError('Debe liberar el archivo anterior.');
    }

    if (tamanoEsperado < 1 || tamanoEsperado > maximoTamanoApk) {
      throw const DescargaApkException(TipoErrorDescargaApk.tamanoInvalido);
    }

    final coincidencia = RegExp(r'[0-9a-f]{64}').matchAsPrefix(sha256Esperado);

    if (sha256Esperado.length != 64 ||
        coincidencia == null ||
        coincidencia.end != sha256Esperado.length) {
      throw const IntegridadApkException(TipoErrorIntegridadApk.sha256Invalido);
    }

    _estado = EstadoDescargaVerificada.descargando;
    _cancelada = false;

    ArchivoApkTemporal? temporal;
    Directory? raiz;

    try {
      final almacenamiento = await _almacenamiento.preparar(
        tamanoBytes: tamanoEsperado,
      );

      raiz = _resolverDirectorio(almacenamiento.directorio);

      _comprobarCancelacion();

      await _reservarRaiz(raiz);

      _comprobarCancelacion();

      temporal = await _descarga.descargar(
        url: url,
        tamanoEsperado: tamanoEsperado,
        alProgreso: alProgreso,
      );

      _comprobarCancelacion();

      // La descarga realiza su propia consulta de almacenamiento.
      // No aceptar un archivo fuera de la raiz reservada.
      await _reservarRaiz(raiz);

      final padreDescarga = await Directory(
        temporal.directorio,
      ).parent.resolveSymbolicLinks();

      if (padreDescarga != _raizReservada) {
        throw const LimpiezaApkException();
      }

      _comprobarCancelacion();

      _estado = EstadoDescargaVerificada.verificando;

      alVerificar?.call();

      _comprobarCancelacion();

      await _reservarRaiz(raiz);

      final padreVerificacion = await Directory(
        temporal.directorio,
      ).parent.resolveSymbolicLinks();

      if (padreVerificacion != _raizReservada) {
        throw const LimpiezaApkException();
      }

      _comprobarCancelacion();

      final resultado = await _integridad.verificar(
        ruta: temporal.ruta,
        tamanoEsperado: tamanoEsperado,
        sha256Esperado: sha256Esperado,
        cancelada: () => _cancelada,
      );

      _comprobarCancelacion();

      final verificado = ArchivoApkConIntegridad._(
        archivo: temporal,
        integridad: resultado,
      );

      _pendiente = verificado;

      return verificado;
    } catch (error) {
      if (temporal != null && raiz != null) {
        _estado = EstadoDescargaVerificada.limpiando;

        try {
          await _limpieza.eliminarArchivo(temporal, raiz: raiz);
        } catch (_) {
          throw DescargaApkException(
            TipoErrorDescargaApk.limpieza,
            causaOriginal: DescargaApkException.clasificarCausa(error),
          );
        }
      }

      // Una cancelacion no puede ocultar una limpieza fallida.
      if (error is DescargaApkException &&
          error.tipo == TipoErrorDescargaApk.limpieza) {
        rethrow;
      }

      _comprobarCancelacion();

      rethrow;
    } finally {
      _liberarRaizSiCorresponde();
      _estado = EstadoDescargaVerificada.inactiva;
      _cancelada = false;
    }
  }

  Future<void> descartarPendiente() async {
    _comprobarInactiva();

    final archivo = _pendiente;

    if (archivo == null) {
      return;
    }

    _estado = EstadoDescargaVerificada.limpiando;

    try {
      final almacenamiento = await _almacenamiento.consultarParaLimpieza();

      final raiz = _resolverDirectorio(almacenamiento.directorio);

      await _reservarRaiz(raiz);

      await _limpieza.eliminarArchivo(archivo.archivo, raiz: raiz);

      _pendiente = null;
    } finally {
      _liberarRaizSiCorresponde();
      _estado = EstadoDescargaVerificada.inactiva;
    }
  }

  Future<int> recuperarHuerfanos() async {
    _comprobarInactiva();

    _estado = EstadoDescargaVerificada.limpiando;

    try {
      final almacenamiento = await _almacenamiento.consultarParaLimpieza();

      final raiz = _resolverDirectorio(almacenamiento.directorio);

      await _reservarRaiz(raiz);

      final pendiente = _pendiente;

      return await _limpieza.recuperarHuerfanos(
        raiz: raiz,
        directoriosProtegidos: {
          if (pendiente != null) pendiente.archivo.directorio,
        },
      );
    } finally {
      _liberarRaizSiCorresponde();
      _estado = EstadoDescargaVerificada.inactiva;
    }
  }
}
