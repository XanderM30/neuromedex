import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import '../services/autorizacion_sesion_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show WidgetsBinding, WidgetsBindingObserver, AppLifecycleState;
import 'package:flutter_blue_plus/flutter_blue_plus.dart'
    show ScanResult, BluetoothDevice;

import '../models/medicion_pulsera.dart';
import '../services/coordinador_sincronizacion_pulsera.dart';
import '../services/sincronizacion_pulsera_service.dart';
import '../services/bluetooth_service.dart';
import '../services/vinculo_pulsera_service.dart';
import '../services/monitoreo_segundo_plano_service.dart';
import 'package:permission_handler/permission_handler.dart';

class PulseraController extends ChangeNotifier with WidgetsBindingObserver {
  final BluetoothService _bluetooth = BluetoothService();

  final VinculoPulseraService _vinculos = VinculoPulseraService();

  final CoordinadorSincronizacionPulsera _sincronizacion =
      CoordinadorSincronizacionPulsera();

  String? _identificadorBluetoothSincronizado;

  bool get sincronizacionDisponible => SincronizacionPulseraService.habilitada;

  bool get sincronizacionActiva => _sincronizacion.activo;

  bool get sincronizacionEnCurso => _sincronizacion.enviando;

  EstadoSincronizacionPulsera get estadoSincronizacion =>
      _sincronizacion.estado;

  int get eventosPendientes => _sincronizacion.pendientes;

  int get eventosDescartados => _sincronizacion.descartados;

  int get eventosSincronizados => _sincronizacion.eventosConfirmados;

  int get medicionesSincronizadas => _sincronizacion.medicionesConfirmadas;

  int get fallosSincronizacion => _sincronizacion.fallosConsecutivos;

  DateTime? get ultimaSincronizacion => _sincronizacion.ultimaSincronizacion;

  bool get _puedeSincronizar =>
      !cerrado &&
      _sesionValida &&
      _vinculoCargado &&
      tienePulseraGuardada &&
      _ejecucionPermitida &&
      _reconexionHabilitada &&
      conectado &&
      !ocupado &&
      !_bluetooth.ocupado &&
      _identificadorBluetoothSincronizado != null &&
      _identificadorBluetoothSincronizado == _dispositivoGuardado;

  void detenerSincronizacion() {
    _identificadorBluetoothSincronizado = null;

    if (_sincronizacion.activo) {
      _sincronizacion.detener();
    }
  }

  Future<void> iniciarSincronizacion() async {
    _verificarSesion();

    if (!sincronizacionDisponible) {
      throw StateError('La sincronizaci?n todav?a no est? habilitada.');
    }

    throw StateError(
      'La pulsera requiere una asociaci?n segura '
      'con el servidor antes de sincronizar.',
    );
  }

  void reanudarSincronizacion() {
    if (!_puedeSincronizar) {
      detenerSincronizacion();
      return;
    }

    _sincronizacion.reanudar();
  }

  void _vigilarSincronizacion() {
    if (_sincronizacion.activo && !_puedeSincronizar) {
      detenerSincronizacion();
    }
  }

  final String? uidPaciente;

  String? _dispositivoGuardado;

  bool _vinculoCargado = false;

  Timer? _temporizadorReconexion;

  bool _reconexionHabilitada = true;

  bool _primerPlano = true;

  final _servicioSegundoPlano = MonitoreoSegundoPlanoService();

  bool _segundoPlanoActivo = false;
  bool _cambiandoSegundoPlano = false;
  bool _consultandoSegundoPlano = false;

  int _generacionSegundoPlano = 0;

  Timer? _vigilanciaSegundoPlano;

  Future<void> _colaSegundoPlano = Future<void>.value();

  String? avisoSegundoPlano;

  bool get segundoPlanoDisponible => _servicioSegundoPlano.disponible;

  bool get segundoPlanoActivo => !cerrado && _segundoPlanoActivo;

  bool get cambiandoSegundoPlano => _cambiandoSegundoPlano;

  bool get _ejecucionPermitida => _primerPlano || _segundoPlanoActivo;

  Future<void> _encolarSegundoPlano(Future<void> Function() operacion) {
    final siguiente = _colaSegundoPlano.then((_) => operacion());

    _colaSegundoPlano = siguiente.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return siguiente;
  }

  Future<void> cambiarSegundoPlano(bool activar) async {
    if (cerrado || _cambiandoSegundoPlano) return;

    if (!activar) {
      await _detenerSegundoPlano();
      return;
    }

    if (!puedeVincular ||
        !tienePulseraGuardada ||
        !conectado ||
        ocupado ||
        !_primerPlano ||
        !segundoPlanoDisponible) {
      return;
    }

    _cambiandoSegundoPlano = true;
    avisoSegundoPlano = null;

    final generacion = ++_generacionSegundoPlano;

    _actualizar();

    try {
      final permiso = await Permission.notification.request();

      if (cerrado || !_sesionValida || generacion != _generacionSegundoPlano) {
        return;
      }

      if (!permiso.isGranted) {
        avisoSegundoPlano =
            'Permite las notificaciones para activar '
            'el monitoreo en segundo plano.';
        return;
      }

      await _encolarSegundoPlano(() async {
        if (cerrado ||
            !_sesionValida ||
            !_primerPlano ||
            !conectado ||
            generacion != _generacionSegundoPlano) {
          return;
        }

        final iniciado = await _servicioSegundoPlano.iniciar();

        if (cerrado ||
            !_sesionValida ||
            generacion != _generacionSegundoPlano) {
          await _servicioSegundoPlano.detener();
          return;
        }

        _segundoPlanoActivo =
            iniciado && await _servicioSegundoPlano.estaActivo();

        if (cerrado ||
            !_sesionValida ||
            generacion != _generacionSegundoPlano) {
          _segundoPlanoActivo = false;
          await _servicioSegundoPlano.detener();
          return;
        }

        if (!_segundoPlanoActivo) {
          await _servicioSegundoPlano.detener();
          throw StateError('Servicio de monitoreo no confirmado');
        }

        _vigilanciaSegundoPlano?.cancel();

        _vigilanciaSegundoPlano = Timer.periodic(const Duration(seconds: 5), (
          _,
        ) {
          unawaited(_comprobarSegundoPlano());
        });
      });

      if (!_segundoPlanoActivo && !cerrado) {
        avisoSegundoPlano =
            'No se pudo activar el monitoreo. '
            'Mantén abierta la aplicación e inténtalo nuevamente.';
      }
    } catch (_) {
      await _detenerSegundoPlano();

      if (!cerrado) {
        avisoSegundoPlano =
            'No fue posible iniciar el monitoreo '
            'en segundo plano.';
      }
    } finally {
      _cambiandoSegundoPlano = false;
      _actualizar();
    }
  }

  Future<void> _detenerSegundoPlano() async {
    ++_generacionSegundoPlano;

    _segundoPlanoActivo = false;

    _vigilanciaSegundoPlano?.cancel();
    _vigilanciaSegundoPlano = null;

    if (!_primerPlano) {
      _cancelarTemporizador();
    }

    _actualizar();

    try {
      await _encolarSegundoPlano(() async {
        await _servicioSegundoPlano.detener();
      });
    } catch (_) {
      if (!cerrado) {
        avisoSegundoPlano =
            'No se pudo confirmar la detención '
            'del servicio Android.';
      }
    }

    _actualizar();
  }

  Future<void> _comprobarSegundoPlano() async {
    if (!_segundoPlanoActivo || _consultandoSegundoPlano || cerrado) {
      return;
    }

    _consultandoSegundoPlano = true;

    final generacion = _generacionSegundoPlano;

    try {
      final activo = await _servicioSegundoPlano.estaActivo();

      if (cerrado || generacion != _generacionSegundoPlano) {
        return;
      }

      if (!activo || !_sesionValida) {
        await _detenerSegundoPlano();

        if (!cerrado) {
          avisoSegundoPlano = 'El monitoreo en segundo plano se ha detenido.';
        }
      }
    } catch (_) {
      if (generacion == _generacionSegundoPlano) {
        await _detenerSegundoPlano();
      }
    } finally {
      _consultandoSegundoPlano = false;
      _actualizar();
    }
  }

  Future<bool> _comprobarEjecucionPermitida() async {
    if (cerrado || !_sesionValida) return false;

    if (_primerPlano) return true;

    await _comprobarSegundoPlano();

    return !cerrado && _sesionValida && _ejecucionPermitida;
  }

  int _intentoReconexion = 0;

  static const _intervalos = [2, 5, 10, 20, 30, 60];

  bool get reconexionAutomatica =>
      !cerrado && tienePulseraGuardada && _reconexionHabilitada;

  bool get _puedeReconectar =>
      puedeVincular &&
      tienePulseraGuardada &&
      _reconexionHabilitada &&
      _ejecucionPermitida &&
      !ocupado &&
      !conectado &&
      !_bluetooth.ocupado;

  void _cancelarTemporizador() {
    _temporizadorReconexion?.cancel();
    _temporizadorReconexion = null;
  }

  void _pausarReconexion() {
    detenerSincronizacion();
    _reconexionHabilitada = false;
    _cancelarTemporizador();
    unawaited(_detenerSegundoPlano());
  }

  void _programarReconexion() {
    if (!_puedeReconectar || _temporizadorReconexion != null) {
      return;
    }

    final segundos = _intervalos[_intentoReconexion];

    _temporizadorReconexion = Timer(Duration(seconds: segundos), () {
      _temporizadorReconexion = null;

      if (_puedeReconectar) {
        unawaited(_reconectar());
      }
    });
  }

  Future<void> reanudarReconexion() async {
    if (!puedeVincular || !tienePulseraGuardada || ocupado || conectado) {
      return;
    }

    _cancelarTemporizador();
    _reconexionHabilitada = true;
    _intentoReconexion = 0;
    dispositivos = [];

    if (_puedeReconectar) {
      await _reconectar();
    }
  }

  void pausarReconexion() {
    if (cerrado || ocupado || conectado) return;

    _pausarReconexion();
    _actualizar();
  }

  Future<void> _reconectar() async {
    if (!_puedeReconectar) return;

    ocupado = true;
    _finOperacion = Completer<void>();
    medicion = null;
    error = null;
    dispositivos = [];

    _actualizar();

    try {
      _verificarSesion();

      final identificador = await _vinculos.recuperar(uidPaciente!);

      _verificarSesion();

      if (identificador == null || identificador != _dispositivoGuardado) {
        _pausarReconexion();

        throw StateError('La vinculación guardada ha cambiado');
      }

      final dispositivo = BluetoothDevice.fromId(identificador);

      await _bluetooth.comprobarReconexion(dispositivo);

      _verificarSesion();

      if (!await _comprobarEjecucionPermitida()) {
        return;
      }

      _verificarSesion();

      await _bluetooth.desconectar();

      if (_bluetooth.estado != EstadoBLE.desconectado) {
        throw StateError('No se pudo liberar la conexión anterior');
      }

      _verificarSesion();

      if (!await _comprobarEjecucionPermitida()) {
        return;
      }

      _verificarSesion();

      await _bluetooth.conectar(dispositivo, permitirEmparejamiento: false);

      _verificarSesion();

      estado = _bluetooth.estado;
      _intentoReconexion = 0;
      error = null;
    } on EmparejamientoRequerido catch (e) {
      _pausarReconexion();

      if (!cerrado) {
        error = e.toString();
      }
    } catch (_) {
      if (!cerrado && _sesionValida) {
        error =
            'No se pudo conectar con tu pulsera. '
            'Comprueba Bluetooth y que esté encendida y cerca.';

        if (_intentoReconexion < _intervalos.length - 1) {
          _intentoReconexion++;
        }
      }
    } finally {
      if (cerrado || !_sesionValida) {
        medicion = null;
        _pausarReconexion();
      }

      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _primerPlano = state == AppLifecycleState.resumed;

    if (cerrado) return;

    if (!_primerPlano && !_segundoPlanoActivo) {
      detenerSincronizacion();
      _cancelarTemporizador();
      return;
    }

    if (_primerPlano) {
      _intentoReconexion = 0;
    }

    unawaited(_comprobarSegundoPlano());
    _actualizar();
  }

  bool get tienePulseraGuardada => !cerrado && _dispositivoGuardado != null;

  bool get puedeVincular => !cerrado && _vinculoCargado && _sesionValida;

  bool get _sesionValida {
    final usuario = FirebaseAuth.instance.currentUser;

    return uidPaciente != null &&
        usuario != null &&
        usuario.uid == uidPaciente &&
        usuario.emailVerified &&
        AutorizacionSesionService.instancia.permite(usuario.uid);
  }

  void _verificarSesion() {
    if (cerrado || !_sesionValida) {
      throw StateError('La sesión ha finalizado');
    }
  }

  late final StreamSubscription<EstadoBLE> _estados;
  late final StreamSubscription<MedicionPulsera?> _mediciones;
  late final StreamSubscription<String> _errores;

  EstadoBLE estado = EstadoBLE.desconectado;

  MedicionPulsera? medicion;
  List<ScanResult> dispositivos = [];

  String? error;

  bool ocupado = false;
  bool _cerrado = false;
  bool _cerrando = false;

  Completer<void>? _finOperacion;
  Future<void>? _cierre;

  bool get cerrado => _cerrando || _cerrado;

  PulseraController({required this.uidPaciente}) {
    final ciclo = WidgetsBinding.instance.lifecycleState;

    _primerPlano = ciclo == null || ciclo == AppLifecycleState.resumed;

    WidgetsBinding.instance.addObserver(this);

    _estados = _bluetooth.estados.listen((valor) {
      if (cerrado) return;
      estado = valor;

      if (conectado) {
        _cancelarTemporizador();
        _intentoReconexion = 0;
      }

      if (valor == EstadoBLE.desconectado || valor == EstadoBLE.error) {
        medicion = null;
      }

      _actualizar();
    });

    _mediciones = _bluetooth.mediciones.listen((valor) {
      if (cerrado) return;
      medicion = valor;
      _actualizar();
    });

    _errores = _bluetooth.errores.listen((valor) {
      if (cerrado) return;
      error = valor;
      _actualizar();
    });
  }

  int get paquetesValidos => _bluetooth.paquetesValidos;

  int get paquetesRechazados => _bluetooth.paquetesRechazados;

  int get paquetesPerdidos => _bluetooth.paquetesPerdidos;

  int get paquetesDuplicados => _bluetooth.paquetesDuplicados;

  bool get recibiendo => estado == EstadoBLE.recibiendo;

  bool get conectado =>
      estado == EstadoBLE.recibiendo ||
      estado == EstadoBLE.esperandoDatos ||
      estado == EstadoBLE.sinDatos;

  String get descripcionEstado {
    switch (estado) {
      case EstadoBLE.desconectado:
        return 'Desconectada';
      case EstadoBLE.buscando:
        return 'Buscando pulsera';
      case EstadoBLE.conectando:
        return 'Conectando';
      case EstadoBLE.emparejando:
        return 'Emparejamiento seguro';
      case EstadoBLE.configurando:
        return 'Configurando pulsera';
      case EstadoBLE.esperandoDatos:
        return 'Esperando mediciones';
      case EstadoBLE.recibiendo:
        return 'Monitoreo activo';
      case EstadoBLE.sinDatos:
        return 'Sin mediciones recientes';
      case EstadoBLE.error:
        return 'Error de conexion';
    }
  }

  void _actualizar() {
    _vigilarSincronizacion();

    if (!_cerrado) {
      notifyListeners();
      _programarReconexion();
    }
  }

  Future<void> cargarVinculacion() async {
    if (cerrado || ocupado || _vinculoCargado) return;

    ocupado = true;
    _finOperacion = Completer<void>();
    error = null;
    _actualizar();

    try {
      _verificarSesion();

      final dispositivo = await _vinculos.recuperar(uidPaciente!);

      _verificarSesion();

      _dispositivoGuardado = dispositivo;
      _vinculoCargado = true;
      _reconexionHabilitada = true;
      _intentoReconexion = 0;
    } catch (e) {
      if (!cerrado) {
        error = e.toString();
      }
    } finally {
      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  Future<void> olvidarPulsera() async {
    if (!puedeVincular || ocupado || !tienePulseraGuardada) {
      return;
    }

    _pausarReconexion();

    ocupado = true;
    _finOperacion = Completer<void>();
    error = null;
    _actualizar();

    try {
      _verificarSesion();

      await _bluetooth.desconectar();

      if (_bluetooth.estado != EstadoBLE.desconectado) {
        throw StateError('No se pudo desconectar la pulsera');
      }

      medicion = null;

      _verificarSesion();

      await _vinculos.olvidar(uidPaciente!);

      _dispositivoGuardado = null;
      dispositivos = [];
    } catch (e) {
      if (!cerrado) {
        error = e.toString();
      }
    } finally {
      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  Future<void> buscar() async {
    if (!puedeVincular || ocupado || conectado) return;

    _pausarReconexion();

    ocupado = true;
    _finOperacion = Completer<void>();
    error = null;
    dispositivos = [];

    _actualizar();

    try {
      _verificarSesion();

      await _bluetooth.desconectar();

      if (_bluetooth.estado != EstadoBLE.desconectado) {
        throw StateError('No se pudo liberar la conexión anterior');
      }

      _verificarSesion();

      final encontrados = await _bluetooth.buscarPulseras();

      _verificarSesion();

      dispositivos = encontrados.where((resultado) {
        final id = VinculoPulseraService.validarIdentificador(
          resultado.device.remoteId.toString(),
        );

        return _dispositivoGuardado == null || id == _dispositivoGuardado;
      }).toList();
    } catch (e) {
      error = e.toString();
    } finally {
      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  Future<void> conectar(ScanResult resultado) async {
    if (!puedeVincular || ocupado || conectado) return;

    _pausarReconexion();

    ocupado = true;
    _finOperacion = Completer<void>();
    error = null;
    medicion = null;

    _actualizar();

    try {
      _verificarSesion();

      final identificador = VinculoPulseraService.validarIdentificador(
        resultado.device.remoteId.toString(),
      );

      final anterior = await _vinculos.recuperar(uidPaciente!);

      _verificarSesion();

      if (anterior != null && anterior != identificador) {
        throw StateError('Primero debes olvidar la pulsera anterior');
      }

      await _bluetooth.desconectar();

      _verificarSesion();

      if (_bluetooth.estado != EstadoBLE.desconectado) {
        throw StateError('No se pudo liberar la conexión anterior');
      }

      await _bluetooth.conectar(resultado.device);

      try {
        _verificarSesion();

        estado = _bluetooth.estado;

        if (!conectado) {
          throw StateError('La conexión Bluetooth no está disponible');
        }

        await _vinculos.guardar(uid: uidPaciente!, dispositivo: identificador);

        _verificarSesion();

        _dispositivoGuardado = identificador;
        _reconexionHabilitada = true;
        _intentoReconexion = 0;
        dispositivos = [];
      } catch (_) {
        await _bluetooth.desconectar();
        rethrow;
      }
    } catch (e) {
      error = e.toString();
    } finally {
      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  Future<void> desconectar() async {
    if (cerrado || ocupado) return;

    _pausarReconexion();

    ocupado = true;
    _finOperacion = Completer<void>();
    error = null;

    _actualizar();

    try {
      await _bluetooth.desconectar();
      medicion = null;
    } catch (e) {
      error = e.toString();
    } finally {
      ocupado = false;
      _finOperacion?.complete();
      _finOperacion = null;
      _actualizar();
    }
  }

  Future<void> cerrar() {
    if (_cerrado) {
      return Future<void>.value();
    }

    final pendiente = _cierre;

    if (pendiente != null) {
      return pendiente;
    }

    final completer = Completer<void>();

    _cierre = completer.future;

    unawaited(_ejecutarCierre(completer));

    return completer.future;
  }

  Future<void> _ejecutarCierre(Completer<void> completer) async {
    try {
      await _cerrarInternamente();

      completer.complete();
    } catch (error, traza) {
      completer.completeError(error, traza);
    } finally {
      _cierre = null;
    }
  }

  Future<void> _confirmarDetencionSegundoPlano() async {
    ++_generacionSegundoPlano;

    _segundoPlanoActivo = false;

    _vigilanciaSegundoPlano?.cancel();
    _vigilanciaSegundoPlano = null;

    _cancelarTemporizador();

    await _encolarSegundoPlano(() async {
      await _servicioSegundoPlano.detener();

      for (var intento = 0; intento < 10; intento++) {
        if (!await _servicioSegundoPlano.estaActivo()) {
          return;
        }

        await Future<void>.delayed(const Duration(milliseconds: 200));
      }

      throw StateError(
        'No se pudo confirmar la detenci\u00f3n del servicio Android.',
      );
    });
  }

  Future<void> _cerrarInternamente() async {
    if (_cerrado) return;

    if (!_cerrando) {
      _cerrando = true;

      _sincronizacion.cerrar();
      _identificadorBluetoothSincronizado = null;

      _pausarReconexion();

      WidgetsBinding.instance.removeObserver(this);
    }

    _vinculoCargado = false;
    _dispositivoGuardado = null;

    medicion = null;
    dispositivos = [];
    error = null;

    _actualizar();

    // Esperar las operaciones BLE previamente iniciadas.
    await _finOperacion?.future;

    ocupado = true;

    Object? falloSegundoPlano;
    StackTrace? trazaSegundoPlano;

    try {
      try {
        await _confirmarDetencionSegundoPlano();
      } catch (fallo, traza) {
        falloSegundoPlano = fallo;
        trazaSegundoPlano = traza;
      }

      // Intentar liberar Bluetooth aunque Android
      // no haya confirmado la detencion del servicio.
      await _bluetooth.cerrar();

      estado = EstadoBLE.desconectado;

      if (falloSegundoPlano != null) {
        Error.throwWithStackTrace(falloSegundoPlano, trazaSegundoPlano!);
      }

      await _estados.cancel();
      await _mediciones.cancel();
      await _errores.cancel();

      medicion = null;
      dispositivos = [];
      error = null;

      _cerrado = true;
    } catch (_) {
      error = 'No se pudo confirmar el cierre de la pulsera.';
      rethrow;
    } finally {
      ocupado = false;
      _actualizar();
    }
  }

  @override
  void dispose() {
    assert(_cerrado, 'Ejecutar cerrar() antes de dispose()');

    super.dispose();
  }
}
