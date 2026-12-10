import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/medicion_pulsera.dart';
import 'protocolo_ble.dart';

enum EstadoBLE {
  desconectado,
  buscando,
  conectando,
  emparejando,
  configurando,
  esperandoDatos,
  recibiendo,
  sinDatos,
  error,
}

class EmparejamientoRequerido implements Exception {
  const EmparejamientoRequerido();

  @override
  String toString() => 'Debes vincular nuevamente tu pulsera de forma manual.';
}

class BluetoothService {
  static final Guid uuidServicio = Guid('8c100001-7d42-4a6e-9c81-6e6575726f6d');

  static final Guid uuidCaracteristica = Guid(
    '8c100002-7d42-4a6e-9c81-6e6575726f6d',
  );

  final _estados = StreamController<EstadoBLE>.broadcast();

  final _mediciones = StreamController<MedicionPulsera?>.broadcast();

  final _errores = StreamController<String>.broadcast();

  BluetoothDevice? _dispositivo;

  StreamSubscription<BluetoothConnectionState>? _suscripcionConexion;

  StreamSubscription<BluetoothBondState>? _suscripcionVinculo;

  StreamSubscription<List<int>>? _suscripcionDatos;

  Timer? _vigilancia;

  EstadoBLE _estado = EstadoBLE.desconectado;

  MedicionPulsera? _ultimaMedicion;

  bool _ocupado = false;
  bool _cerrado = false;
  bool _recepcionHabilitada = false;

  int? _ultimaSecuencia;

  int paquetesValidos = 0;
  int paquetesRechazados = 0;
  int paquetesPerdidos = 0;
  int paquetesDuplicados = 0;

  Stream<EstadoBLE> get estados => _estados.stream;

  Stream<MedicionPulsera?> get mediciones => _mediciones.stream;

  Stream<String> get errores => _errores.stream;

  EstadoBLE get estado => _estado;

  MedicionPulsera? get ultimaMedicion => _ultimaMedicion;

  bool get ocupado => _ocupado;

  void _cambiarEstado(EstadoBLE estado) {
    _estado = estado;

    if (!_cerrado) {
      _estados.add(estado);
    }
  }

  void _notificarError(String mensaje) {
    if (!_cerrado) {
      _errores.add(mensaje);
    }
  }

  void _invalidarMedicion() {
    _ultimaMedicion = null;

    if (!_cerrado) {
      _mediciones.add(null);
    }
  }

  Future<void> solicitarPermisos() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Servicio BLE disponible inicialmente en Android');
    }

    final permisos = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();

    if (permisos.values.any((p) => !p.isGranted)) {
      throw StateError('Se requieren permisos de dispositivos cercanos');
    }

    final adaptador = await FlutterBluePlus.adapterState.first.timeout(
      const Duration(seconds: 10),
    );

    if (adaptador != BluetoothAdapterState.on) {
      throw StateError('Activa el Bluetooth del telefono');
    }
  }

  Future<List<ScanResult>> buscarPulseras() async {
    if (_cerrado || _ocupado || _dispositivo != null) {
      throw StateError('Servicio BLE no disponible');
    }

    _ocupado = true;

    final encontrados = <String, ScanResult>{};

    StreamSubscription<List<ScanResult>>? suscripcion;

    try {
      await solicitarPermisos();

      _cambiarEstado(EstadoBLE.buscando);

      suscripcion = FlutterBluePlus.onScanResults.listen((resultados) {
        for (final resultado in resultados) {
          encontrados[resultado.device.remoteId.toString()] = resultado;
        }
      });

      await FlutterBluePlus.startScan(
        withServices: [uuidServicio],
        timeout: const Duration(seconds: 6),
      );

      await Future<void>.delayed(const Duration(seconds: 6));

      final lista = encontrados.values.toList();

      lista.sort((a, b) => b.rssi.compareTo(a.rssi));

      return lista;
    } catch (e) {
      _notificarError(e.toString());
      rethrow;
    } finally {
      try {
        await FlutterBluePlus.stopScan();
      } finally {
        await suscripcion?.cancel();
        _ocupado = false;
        _cambiarEstado(EstadoBLE.desconectado);
      }
    }
  }

  Future<void> comprobarReconexion(BluetoothDevice dispositivo) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Bluetooth disponible en Android');
    }

    if (!await Permission.bluetoothConnect.isGranted) {
      throw StateError('Se requiere permiso de dispositivos cercanos');
    }

    final adaptador = await FlutterBluePlus.adapterState.first.timeout(
      const Duration(seconds: 10),
    );

    if (adaptador != BluetoothAdapterState.on) {
      throw StateError('Bluetooth desactivado');
    }

    final vinculados = await FlutterBluePlus.bondedDevices;

    if (!vinculados.any((d) => d.remoteId == dispositivo.remoteId)) {
      throw const EmparejamientoRequerido();
    }
  }

  Future<void> conectar(
    BluetoothDevice dispositivo, {
    bool permitirEmparejamiento = true,
  }) async {
    if (_cerrado || _ocupado || _dispositivo != null) {
      throw StateError('Servicio BLE ocupado');
    }

    _ocupado = true;

    try {
      if (permitirEmparejamiento) {
        await solicitarPermisos();
      } else {
        await comprobarReconexion(dispositivo);
      }

      _dispositivo = dispositivo;

      paquetesValidos = 0;
      paquetesRechazados = 0;
      paquetesPerdidos = 0;
      paquetesDuplicados = 0;

      _ultimaSecuencia = null;

      _invalidarMedicion();

      _cambiarEstado(EstadoBLE.conectando);

      await dispositivo.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 20),
        mtu: null,
        autoConnect: false,
      );

      _suscripcionConexion = dispositivo.connectionState.listen((estado) {
        if (estado == BluetoothConnectionState.disconnected) {
          _recepcionHabilitada = false;
          _vigilancia?.cancel();
          _invalidarMedicion();
          _cambiarEstado(EstadoBLE.desconectado);
        }
      });

      _cambiarEstado(EstadoBLE.emparejando);

      var vinculo = await dispositivo.bondState.first.timeout(
        const Duration(seconds: 10),
      );

      if (!permitirEmparejamiento && vinculo != BluetoothBondState.bonded) {
        throw const EmparejamientoRequerido();
      }

      if (vinculo == BluetoothBondState.none) {
        await dispositivo.createBond(timeout: 60);
      }

      vinculo = await dispositivo.bondState
          .firstWhere((v) => v != BluetoothBondState.bonding)
          .timeout(const Duration(seconds: 60));

      if (vinculo != BluetoothBondState.bonded) {
        throw const EmparejamientoRequerido();
      }

      _suscripcionVinculo = dispositivo.bondState.listen((estado) {
        if (estado != BluetoothBondState.bonded) {
          _recepcionHabilitada = false;
          _vigilancia?.cancel();
          _invalidarMedicion();
          _cambiarEstado(EstadoBLE.error);
          _notificarError('Vinculo Bluetooth perdido');
        }
      });

      _cambiarEstado(EstadoBLE.configurando);

      final servicios = await dispositivo.discoverServices();

      BluetoothCharacteristic? caracteristica;

      for (final servicio in servicios) {
        if (servicio.uuid != uuidServicio) continue;

        for (final candidata in servicio.characteristics) {
          if (candidata.uuid == uuidCaracteristica) {
            caracteristica = candidata;
            break;
          }
        }
      }

      if (caracteristica == null || !caracteristica.properties.notify) {
        throw StateError('Caracteristica NeuroMedX no disponible');
      }

      _suscripcionDatos = caracteristica.onValueReceived.listen(
        _procesarPaquete,
        onError: (Object error) {
          _notificarError(error.toString());
        },
      );

      final notificaciones = await caracteristica.setNotifyValue(true);

      if (!notificaciones || dispositivo.isDisconnected) {
        throw StateError('No fue posible activar las notificaciones');
      }

      _recepcionHabilitada = true;

      _cambiarEstado(EstadoBLE.esperandoDatos);

      _reiniciarVigilancia();
    } catch (e) {
      await _limpiarConexion();
      _cambiarEstado(EstadoBLE.error);
      _notificarError(e.toString());
      rethrow;
    } finally {
      _ocupado = false;
    }
  }

  void _procesarPaquete(List<int> paquete) {
    if (_cerrado || !_recepcionHabilitada) return;

    try {
      final medicion = ProtocoloBLE.decodificar(paquete);

      final anterior = _ultimaSecuencia;

      if (anterior != null) {
        final diferencia = (medicion.secuencia - anterior) & 0xFFFFFFFF;

        if (diferencia == 0) {
          paquetesDuplicados++;
          return;
        }

        if (diferencia >= 0x80000000) {
          paquetesRechazados++;
          return;
        }

        if (diferencia > 1) {
          paquetesPerdidos += diferencia - 1;
        }
      }

      _ultimaSecuencia = medicion.secuencia;
      _ultimaMedicion = medicion;

      paquetesValidos++;

      _mediciones.add(medicion);

      if (_estado != EstadoBLE.recibiendo) {
        _cambiarEstado(EstadoBLE.recibiendo);
      }

      _reiniciarVigilancia();
    } on FormatException catch (e) {
      paquetesRechazados++;
      _notificarError(e.message);
    }
  }

  void _reiniciarVigilancia() {
    _vigilancia?.cancel();

    _vigilancia = Timer(const Duration(seconds: 4), () {
      if (_recepcionHabilitada && !_cerrado) {
        _invalidarMedicion();
        _cambiarEstado(EstadoBLE.sinDatos);
      }
    });
  }

  Future<void> _limpiarConexion() async {
    _recepcionHabilitada = false;

    _vigilancia?.cancel();

    await _suscripcionDatos?.cancel();
    await _suscripcionConexion?.cancel();
    await _suscripcionVinculo?.cancel();

    _suscripcionDatos = null;
    _suscripcionConexion = null;
    _suscripcionVinculo = null;

    final dispositivo = _dispositivo;

    _ultimaSecuencia = null;

    _invalidarMedicion();

    if (dispositivo != null) {
      try {
        await dispositivo.disconnect(timeout: 15);

        if (!dispositivo.isDisconnected) {
          throw StateError('Desconexión BLE pendiente');
        }

        _dispositivo = null;
      } catch (e) {
        _notificarError('Error al desconectar: $e');
      }
    }
  }

  Future<void> desconectar() async {
    if (_ocupado) {
      throw StateError('Operacion BLE en curso');
    }

    _ocupado = true;

    try {
      await _limpiarConexion();

      _cambiarEstado(
        _dispositivo == null ? EstadoBLE.desconectado : EstadoBLE.error,
      );
    } finally {
      _ocupado = false;
    }
  }

  Future<void> cerrar() async {
    if (_cerrado) return;

    await desconectar();

    if (_dispositivo != null) {
      throw StateError('Desconexion BLE pendiente');
    }

    _cerrado = true;

    await _estados.close();
    await _mediciones.close();
    await _errores.close();
  }
}
