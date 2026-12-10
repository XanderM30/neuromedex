import 'dart:async';

import '../services/instalacion_apk_service.dart';
import '../services/verificacion_apk_service.dart';

import 'package:flutter/foundation.dart';

import '../models/actualizacion_aplicacion.dart';
import '../services/actualizaciones_service.dart';
import '../services/version_instalada_service.dart';
import '../models/progreso_descarga_apk.dart';
import '../services/almacenamiento_actualizaciones_service.dart';
import '../services/descarga_apk_service.dart';
import '../services/descarga_verificada_apk_service.dart';
import '../services/integridad_apk_service.dart';
import '../services/limpieza_apk_service.dart';
import '../services/transferencia_apk_service.dart';

enum EstadoControladorActualizaciones {
  inicial,
  consultando,
  sinPublicaciones,
  actualizado,
  disponible,
  requerida,
  versionSuperior,
  noCompatible,
  error,
}

enum EstadoControladorDescarga {
  inicial,
  preparando,
  descargando,
  verificando,
  integridadVerificada,
  cancelando,
  cancelada,
  limpiando,
  error,
}

enum TipoErrorControladorDescarga {
  almacenamiento,
  espacioInsuficiente,
  conexion,
  tiempoAgotado,
  servidor,
  transferencia,
  escritura,
  integridad,
  limpieza,
  inesperado,
}

class ActualizacionesController extends ChangeNotifier {
  static const intervaloAutomatico = Duration(hours: 6);
  static const intervaloManual = Duration(seconds: 30);
  static const esperaPorError = Duration(seconds: 60);

  final VersionInstaladaService _versionService;
  final ActualizacionesService _actualizacionesService;
  final Duration Function() _tiempoTranscurrido;

  EstadoControladorActualizaciones _estado =
      EstadoControladorActualizaciones.inicial;

  VersionInstalada? _versionInstalada;
  ActualizacionAplicacion? _resultado;

  TipoErrorActualizacion? _errorHttp;
  TipoErrorVersionInstalada? _errorVersion;

  Duration? _ultimaConsulta;
  Duration? _ultimaConsultaExitosa;
  Duration? _bloqueadoHasta;

  Future<void>? _consultaActiva;

  bool _liberado = false;

  final InstalacionApkService _instalacionService;
  final VerificacionApkService _verificacionService;

  EstadoInstalacionApk? _estadoInstalacion;

  bool _instalacionOcupada = false;
  bool _instalacionIncierta = false;

  String? _errorInstalacion;
  String? _mensajeInstalacion;

  EstadoInstalacionApk? get estadoInstalacion => _estadoInstalacion;

  String? get errorInstalacion => _errorInstalacion;

  String? get mensajeInstalacion => _mensajeInstalacion;

  bool get instalacionOcupada => _instalacionOcupada;

  bool get instalacionActiva =>
      _instalacionOcupada ||
      _instalacionIncierta ||
      (_estadoInstalacion?.activa ?? false);

  bool get puedeInstalar =>
      !_liberado &&
      !descargaActiva &&
      !consultando &&
      !instalacionActiva &&
      _descargaService.pendiente != null &&
      _resultado?.ultimaVersion != null;

  static const esperaReintentoDescarga = Duration(seconds: 30);

  final DescargaVerificadaApkService _descargaService;

  EstadoControladorDescarga _estadoDescarga = EstadoControladorDescarga.inicial;

  TipoErrorControladorDescarga? _errorDescarga;

  ProgresoDescargaApk? _progresoDescarga;

  bool _reintentoDescarga = false;

  Duration? _reintentoDescargaDesde;

  ActualizacionesController({
    VersionInstaladaService? versionService,
    ActualizacionesService? actualizacionesService,
    Duration Function()? tiempoTranscurrido,
    DescargaVerificadaApkService? descargaService,
    InstalacionApkService? instalacionService,
    VerificacionApkService? verificacionService,
  }) : _versionService = versionService ?? VersionInstaladaService(),
       _actualizacionesService =
           actualizacionesService ?? ActualizacionesService(),
       _descargaService = descargaService ?? DescargaVerificadaApkService(),
       _instalacionService = instalacionService ?? InstalacionApkService(),
       _verificacionService = verificacionService ?? VerificacionApkService(),
       _tiempoTranscurrido = tiempoTranscurrido ?? _crearReloj();

  static Duration Function() _crearReloj() {
    final reloj = Stopwatch()..start();
    return () => reloj.elapsed;
  }

  EstadoControladorActualizaciones get estado => _estado;

  VersionInstalada? get versionInstalada => _versionInstalada;

  ActualizacionAplicacion? get resultado => _resultado;

  TipoErrorActualizacion? get errorHttp => _errorHttp;

  TipoErrorVersionInstalada? get errorVersion => _errorVersion;

  bool get consultando =>
      _estado == EstadoControladorActualizaciones.consultando;

  bool get permiteDescarga =>
      !_liberado &&
      !consultando &&
      _consultaActiva == null &&
      (_estado == EstadoControladorActualizaciones.disponible ||
          _estado == EstadoControladorActualizaciones.requerida) &&
      (_resultado?.permiteDescarga ?? false);

  EstadoControladorDescarga get estadoDescarga => _estadoDescarga;

  TipoErrorControladorDescarga? get errorDescarga => _errorDescarga;

  ProgresoDescargaApk? get progresoDescarga => _progresoDescarga;

  bool get descargaActiva =>
      _estadoDescarga == EstadoControladorDescarga.preparando ||
      _estadoDescarga == EstadoControladorDescarga.descargando ||
      _estadoDescarga == EstadoControladorDescarga.verificando ||
      _estadoDescarga == EstadoControladorDescarga.cancelando ||
      _estadoDescarga == EstadoControladorDescarga.limpiando;

  bool get tieneArchivoVerificado =>
      !_liberado && _descargaService.pendiente != null;

  bool get puedeCancelarDescarga =>
      !_liberado &&
      (_estadoDescarga == EstadoControladorDescarga.preparando ||
          _estadoDescarga == EstadoControladorDescarga.descargando ||
          _estadoDescarga == EstadoControladorDescarga.verificando);

  bool get puedeDescartarDescarga =>
      !_liberado &&
      !descargaActiva &&
      !instalacionActiva &&
      _descargaService.pendiente != null;

  Duration get esperaDescargaRestante {
    final desde = _reintentoDescargaDesde;

    if (desde == null) {
      return Duration.zero;
    }

    final restante = desde - _tiempoTranscurrido();

    return restante > Duration.zero ? restante : Duration.zero;
  }

  bool get puedeIniciarDescarga =>
      !_liberado &&
      permiteDescarga &&
      !instalacionActiva &&
      !descargaActiva &&
      !_descargaService.activa &&
      _descargaService.pendiente == null &&
      (_estadoDescarga != EstadoControladorDescarga.error ||
          _reintentoDescarga) &&
      esperaDescargaRestante == Duration.zero;

  bool get actualizacionObligatoria =>
      !_liberado && _estado == EstadoControladorActualizaciones.requerida;

  Duration get esperaRestante {
    final ahora = _tiempoTranscurrido();

    var restante = Duration.zero;

    final bloqueo = _bloqueadoHasta;

    if (bloqueo != null && bloqueo > ahora) {
      restante = bloqueo - ahora;
    }

    final ultima = _ultimaConsulta;

    if (ultima != null) {
      final espera = ultima + intervaloManual - ahora;

      if (espera > restante) {
        restante = espera;
      }
    }

    return restante;
  }

  bool get puedeConsultarManualmente =>
      !instalacionActiva &&
      !descargaActiva &&
      !_descargaService.activa &&
      _descargaService.pendiente == null &&
      !_liberado &&
      !consultando &&
      _consultaActiva == null &&
      _estado != EstadoControladorActualizaciones.noCompatible &&
      esperaRestante == Duration.zero;

  Future<void> consultarAutomaticamente() {
    return _consultar(manual: false);
  }

  Future<void> consultarManualmente() {
    return _consultar(manual: true);
  }

  Future<void> _consultar({required bool manual}) {
    if (_liberado) {
      return Future<void>.value();
    }

    if (instalacionActiva ||
        descargaActiva ||
        _descargaService.activa ||
        _descargaService.pendiente != null) {
      return Future<void>.value();
    }

    final activa = _consultaActiva;

    if (activa != null) {
      return activa;
    }

    if (_estado == EstadoControladorActualizaciones.noCompatible) {
      return Future<void>.value();
    }

    if (esperaRestante > Duration.zero) {
      return Future<void>.value();
    }

    final ahora = _tiempoTranscurrido();

    final ultimaExitosa = _ultimaConsultaExitosa;

    if (!manual &&
        _estado != EstadoControladorActualizaciones.error &&
        ultimaExitosa != null &&
        ahora - ultimaExitosa < intervaloAutomatico) {
      return Future<void>.value();
    }

    _ultimaConsulta = ahora;

    final consulta = Future<void>.microtask(_ejecutarConsulta).whenComplete(() {
      _consultaActiva = null;
      _notificar();
    });

    _consultaActiva = consulta;

    return consulta;
  }

  Future<void> _ejecutarConsulta() async {
    if (_liberado) return;

    _estado = EstadoControladorActualizaciones.consultando;

    _estadoDescarga = EstadoControladorDescarga.inicial;
    _errorDescarga = null;
    _progresoDescarga = null;
    _reintentoDescarga = false;

    // Una consulta no puede eliminar el plazo de reintento.
    // La restriccion temporal es independiente de los metadatos.

    _resultado = null;
    _errorHttp = null;
    _errorVersion = null;

    _notificar();

    if (_liberado) return;

    try {
      final instalada = await _versionService.obtener();

      if (_liberado) return;

      _versionInstalada = instalada;

      final respuesta = await _actualizacionesService.consultar(
        versionCodigo: instalada.versionCodigo,
        canal: instalada.canal,
      );

      if (_liberado) return;

      _resultado = respuesta;

      _ultimaConsultaExitosa = _tiempoTranscurrido();

      _bloqueadoHasta = null;

      _estado = switch (respuesta.estado) {
        EstadoActualizacion.sinPublicaciones =>
          EstadoControladorActualizaciones.sinPublicaciones,
        EstadoActualizacion.actualizado =>
          EstadoControladorActualizaciones.actualizado,
        EstadoActualizacion.disponible =>
          EstadoControladorActualizaciones.disponible,
        EstadoActualizacion.requerida =>
          EstadoControladorActualizaciones.requerida,
        EstadoActualizacion.versionSuperior =>
          EstadoControladorActualizaciones.versionSuperior,
      };
    } on VersionInstaladaException catch (error) {
      if (_liberado) return;

      _errorVersion = error.tipo;
      _versionInstalada = null;

      if (error.tipo == TipoErrorVersionInstalada.plataformaNoCompatible) {
        _estado = EstadoControladorActualizaciones.noCompatible;
      } else {
        _registrarError(esperaPorError);
      }
    } on ActualizacionException catch (error) {
      if (_liberado) return;

      _errorHttp = error.tipo;

      final esperaServidor = error.reintentarDespues ?? esperaPorError;

      _registrarError(esperaServidor);
    } catch (_) {
      if (_liberado) return;

      // No exponer detalles internos ni dejar la consulta bloqueada.
      debugPrint('NeuroMedX: error inesperado de actualizacion.');
      _registrarError(esperaPorError);
    } finally {
      _notificar();
    }
  }

  Future<void> iniciarDescarga() async {
    if (!puedeIniciarDescarga) {
      return;
    }

    final version = _resultado?.ultimaVersion;

    if (version == null) {
      return;
    }

    _estadoDescarga = EstadoControladorDescarga.preparando;
    _errorDescarga = null;
    _progresoDescarga = null;
    _reintentoDescarga = false;
    _reintentoDescargaDesde = null;

    try {
      final operacion = _descargaService.descargar(
        url: version.urlDescarga,
        tamanoEsperado: version.tamanoBytes,
        sha256Esperado: version.sha256,
        alProgreso: (progreso) {
          if (_liberado ||
              _estadoDescarga == EstadoControladorDescarga.cancelando) {
            return;
          }

          _progresoDescarga = progreso;
          _estadoDescarga = EstadoControladorDescarga.descargando;

          _notificar();
        },
        alVerificar: () {
          if (_liberado ||
              _estadoDescarga == EstadoControladorDescarga.cancelando) {
            return;
          }

          _estadoDescarga = EstadoControladorDescarga.verificando;

          _notificar();
        },
      );

      _notificar();

      await operacion;

      if (_liberado) {
        return;
      }

      if (_estadoDescarga == EstadoControladorDescarga.cancelando) {
        await _descargaService.descartarPendiente();

        _estadoDescarga = EstadoControladorDescarga.cancelada;

        _progresoDescarga = null;
        return;
      }

      _estadoDescarga = EstadoControladorDescarga.integridadVerificada;
    } catch (error) {
      if (!_liberado) {
        _clasificarErrorDescarga(error);
      }
    } finally {
      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  Future<void> instalarActualizacion() async {
    if (!puedeInstalar) return;

    final archivo = _descargaService.pendiente;
    final version = _resultado?.ultimaVersion;

    if (archivo == null || version == null) return;

    _instalacionOcupada = true;
    _errorInstalacion = null;
    _mensajeInstalacion = 'Comprobando la identidad del APK.';
    _notificar();

    var solicitudIniciada = false;

    try {
      if (archivo.tamanoBytes != version.tamanoBytes ||
          archivo.sha256.toLowerCase() != version.sha256.toLowerCase()) {
        throw const InstalacionApkException('METADATOS_INCORRECTOS');
      }

      final recuperado = await _instalacionService.recuperarEstado();

      _estadoInstalacion = recuperado;

      if (recuperado.activa || !recuperado.puedeReintentar) {
        throw const InstalacionApkException('INSTALACION_EN_CURSO');
      }

      if (_liberado) return;

      await _verificacionService.verificar(
        ruta: archivo.ruta,
        versionEsperada: version.codigo,
        tamanoEsperado: version.tamanoBytes,
      );

      if (_liberado) return;

      final autorizado = await _instalacionService.consultarPermiso();

      if (_liberado) return;

      if (!autorizado) {
        await _instalacionService.solicitarPermiso();

        _mensajeInstalacion =
            'Autoriza la instalacion en Android y vuelve a pulsar Instalar.';

        return;
      }

      _mensajeInstalacion = 'Preparando la instalacion segura.';
      _notificar();

      if (_liberado) return;

      solicitudIniciada = true;

      _estadoInstalacion = await _instalacionService.instalar(
        ruta: archivo.ruta,
        versionCodigo: version.codigo,
        tamanoBytes: version.tamanoBytes,
        sha256: version.sha256,
      );

      _instalacionIncierta = false;

      _mensajeInstalacion =
          'Solicitud enviada. Confirma la instalacion en Android.';
    } on VerificacionApkException catch (error) {
      _errorInstalacion = 'VERIFICACION_${error.tipo.name}';
    } on InstalacionApkException catch (error) {
      _errorInstalacion = error.codigo;
      _instalacionIncierta = solicitudIniciada;
    } catch (_) {
      _errorInstalacion = 'INSTALACION_NO_DISPONIBLE';
      _instalacionIncierta = solicitudIniciada;
    } finally {
      _instalacionOcupada = false;

      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  bool get puedeConfirmarInstalacion =>
      !_liberado &&
      !_instalacionOcupada &&
      !descargaActiva &&
      !_instalacionIncierta &&
      (_estadoInstalacion?.estado == 'PENDIENTE_CONFIRMACION' ||
          _estadoInstalacion?.estado == 'CONFIRMACION_NO_DISPONIBLE');

  bool get puedeCancelarInstalacion =>
      !_liberado &&
      !_instalacionOcupada &&
      !descargaActiva &&
      (_estadoInstalacion?.sesionId ?? -1) >= 0 &&
      (_estadoInstalacion?.activa ?? false);

  Future<void> cancelarInstalacion() async {
    if (!puedeCancelarInstalacion) return;

    _instalacionOcupada = true;
    _errorInstalacion = null;
    _mensajeInstalacion = 'Solicitando la cancelacion a Android.';
    _notificar();

    try {
      await _instalacionService.cancelarInstalacion();

      final estado = await _instalacionService.recuperarEstado();

      _estadoInstalacion = estado;
      _instalacionIncierta = estado.activa || !estado.puedeReintentar;

      if (estado.confirmada) {
        _mensajeInstalacion = 'Android confirma una version instalada.';
      } else if (estado.estado == 'INSTALACION_CANCELADA') {
        _mensajeInstalacion = 'Instalacion cancelada.';
      } else if (_instalacionIncierta) {
        _mensajeInstalacion = 'La operacion sigue pendiente de confirmacion.';
      } else {
        _mensajeInstalacion =
            'No hay una instalacion activa registrada. '
            'Puedes comprobar nuevamente la actualizacion.';
      }
    } on InstalacionApkException catch (error) {
      _instalacionIncierta = true;
      _errorInstalacion = error.codigo;
      _mensajeInstalacion = 'No fue posible confirmar la cancelacion.';
    } catch (_) {
      _instalacionIncierta = true;
      _errorInstalacion = 'CANCELACION_NO_CONFIRMADA';
      _mensajeInstalacion = 'Comprueba el estado de la instalacion.';
    } finally {
      _instalacionOcupada = false;

      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  Future<void> confirmarInstalacion() async {
    if (!puedeConfirmarInstalacion) return;

    _instalacionOcupada = true;
    _errorInstalacion = null;
    _mensajeInstalacion = 'Abriendo la confirmacion de Android.';
    _notificar();

    try {
      await _instalacionService.confirmarInstalacion();

      _mensajeInstalacion = 'Confirma o cancela la actualizacion en Android.';
    } on InstalacionApkException catch (error) {
      _errorInstalacion = error.codigo;
      _mensajeInstalacion = 'No fue posible abrir la confirmacion.';
    } catch (_) {
      _errorInstalacion = 'CONFIRMACION_NO_DISPONIBLE';
      _mensajeInstalacion = 'Comprueba el estado de la instalacion.';
    } finally {
      _instalacionOcupada = false;

      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  Future<void> recuperarInstalacion() async {
    if (_liberado || _instalacionOcupada || descargaActiva) return;

    _instalacionOcupada = true;
    _notificar();

    try {
      final recuperado = await _instalacionService.recuperarEstado();

      _estadoInstalacion = recuperado;

      _instalacionIncierta = !recuperado.activa && !recuperado.puedeReintentar;

      _errorInstalacion = null;

      _mensajeInstalacion = switch (recuperado.estado) {
        'VERSION_INSTALADA_CONFIRMADA' =>
          'Actualizacion instalada y verificada.',
        'VERSION_POSTERIOR_INSTALADA' =>
          'Existe una version oficial posterior instalada.',
        'PENDIENTE_CONFIRMACION' => 'Android esta esperando tu confirmacion.',
        'CONFIRMACION_NO_DISPONIBLE' =>
          'No fue posible abrir la confirmacion de Android.',
        'INSTALACION_CANCELADA' => 'Instalacion cancelada.',
        'RESULTADO_NO_CONFIRMADO' =>
          'No fue posible confirmar el resultado. Puedes reintentar.',
        'PREPARACION_INTERRUMPIDA' =>
          'Preparacion interrumpida. Puedes reintentar.',
        'SIN_OPERACION' => null,
        _ => 'Estado de instalacion: ${recuperado.estado}',
      };
    } on InstalacionApkException catch (error) {
      _errorInstalacion = error.codigo;
      _instalacionIncierta = true;
    } catch (_) {
      _errorInstalacion = 'RECUPERACION_NO_DISPONIBLE';
      _instalacionIncierta = true;
    } finally {
      _instalacionOcupada = false;

      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  bool cancelarDescarga() {
    if (!puedeCancelarDescarga) {
      return false;
    }

    if (!_descargaService.cancelar()) {
      return false;
    }

    _estadoDescarga = EstadoControladorDescarga.cancelando;

    _notificar();

    return true;
  }

  Future<void> descartarDescarga() async {
    if (!puedeDescartarDescarga) {
      return;
    }

    _estadoDescarga = EstadoControladorDescarga.limpiando;
    _notificar();

    try {
      await _descargaService.descartarPendiente();

      _estadoDescarga = EstadoControladorDescarga.inicial;
      _progresoDescarga = null;
      _errorDescarga = null;
      _reintentoDescarga = false;
      _reintentoDescargaDesde = null;
    } catch (_) {
      _registrarErrorDescarga(TipoErrorControladorDescarga.limpieza);
    } finally {
      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  Future<int> recuperarDescargasHuerfanas() async {
    if (instalacionActiva) return 0;
    if (_liberado ||
        consultando ||
        _consultaActiva != null ||
        descargaActiva ||
        _descargaService.activa) {
      return 0;
    }

    final anterior = _estadoDescarga;

    _estadoDescarga = EstadoControladorDescarga.limpiando;
    _notificar();

    try {
      final cantidad = await _descargaService.recuperarHuerfanos();

      _estadoDescarga = anterior;

      return cantidad;
    } catch (_) {
      _registrarErrorDescarga(TipoErrorControladorDescarga.limpieza);

      return 0;
    } finally {
      if (_liberado) {
        await _limpiarAlLiberar();
      } else {
        _notificar();
      }
    }
  }

  void _clasificarErrorDescarga(Object error) {
    final cancelada =
        (error is DescargaApkException &&
            error.tipo == TipoErrorDescargaApk.cancelada) ||
        (error is TransferenciaApkException &&
            error.tipo == TipoErrorTransferenciaApk.cancelada) ||
        (error is IntegridadApkException &&
            error.tipo == TipoErrorIntegridadApk.cancelada);

    if (cancelada) {
      _estadoDescarga = EstadoControladorDescarga.cancelada;
      _errorDescarga = null;
      _progresoDescarga = null;
      _reintentoDescarga = false;
      return;
    }

    if (error is DescargaApkException) {
      final tipo = switch (error.tipo) {
        TipoErrorDescargaApk.almacenamiento =>
          TipoErrorControladorDescarga.almacenamiento,
        TipoErrorDescargaApk.escritura =>
          TipoErrorControladorDescarga.escritura,
        TipoErrorDescargaApk.limpieza => TipoErrorControladorDescarga.limpieza,
        _ => TipoErrorControladorDescarga.transferencia,
      };

      _registrarErrorDescarga(tipo, esperaServidor: error.reintentarDespues);
      return;
    }

    if (error is AlmacenamientoActualizacionesException) {
      final insuficiente =
          error.tipo == TipoErrorAlmacenamiento.espacioInsuficiente;

      _registrarErrorDescarga(
        insuficiente
            ? TipoErrorControladorDescarga.espacioInsuficiente
            : TipoErrorControladorDescarga.almacenamiento,
        reintento:
            insuficiente ||
            error.tipo == TipoErrorAlmacenamiento.informacionNoDisponible,
      );

      return;
    }

    if (error is TransferenciaApkException) {
      final tipo = switch (error.tipo) {
        TipoErrorTransferenciaApk.conexion =>
          TipoErrorControladorDescarga.conexion,
        TipoErrorTransferenciaApk.tiempoAgotado =>
          TipoErrorControladorDescarga.tiempoAgotado,
        TipoErrorTransferenciaApk.respuestaHttp =>
          TipoErrorControladorDescarga.servidor,
        TipoErrorTransferenciaApk.escritura =>
          TipoErrorControladorDescarga.escritura,
        _ => TipoErrorControladorDescarga.transferencia,
      };

      _registrarErrorDescarga(
        tipo,
        reintento: error.permiteReintento,
        esperaServidor: error.reintentarDespues,
      );

      return;
    }

    if (error is IntegridadApkException) {
      _registrarErrorDescarga(TipoErrorControladorDescarga.integridad);
      return;
    }

    if (error is LimpiezaApkException) {
      _registrarErrorDescarga(TipoErrorControladorDescarga.limpieza);
      return;
    }

    _registrarErrorDescarga(TipoErrorControladorDescarga.inesperado);
  }

  void _registrarErrorDescarga(
    TipoErrorControladorDescarga tipo, {
    bool reintento = false,
    Duration? esperaServidor,
  }) {
    _estadoDescarga = EstadoControladorDescarga.error;
    _errorDescarga = tipo;
    _progresoDescarga = null;
    _reintentoDescarga = reintento;

    if (reintento || esperaServidor != null) {
      final solicitada = esperaServidor ?? esperaReintentoDescarga;

      final espera = solicitada < esperaReintentoDescarga
          ? esperaReintentoDescarga
          : solicitada > const Duration(days: 1)
          ? const Duration(days: 1)
          : solicitada;

      final nuevoPlazo = _tiempoTranscurrido() + espera;

      final anterior = _reintentoDescargaDesde;

      if (anterior == null || nuevoPlazo > anterior) {
        _reintentoDescargaDesde = nuevoPlazo;
      }
    }
  }

  Future<void> _limpiarAlLiberar() async {
    if (instalacionActiva) return;
    if (_descargaService.activa || _descargaService.pendiente == null) {
      return;
    }

    try {
      await _descargaService.descartarPendiente();
    } catch (_) {
      debugPrint('NeuroMedX: limpieza de actualizacion pendiente.');
    }
  }

  void _registrarError(Duration espera) {
    _resultado = null;

    _estado = EstadoControladorActualizaciones.error;

    final esperaEfectiva = espera < intervaloManual ? intervaloManual : espera;

    _bloqueadoHasta = _tiempoTranscurrido() + esperaEfectiva;
  }

  void _notificar() {
    if (!_liberado) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _liberado = true;

    _descargaService.cancelar();

    if (!descargaActiva) {
      unawaited(_limpiarAlLiberar());
    }

    _progresoDescarga = null;

    _resultado = null;
    _versionInstalada = null;

    super.dispose();
  }
}
