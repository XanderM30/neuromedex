import 'package:flutter_webrtc/flutter_webrtc.dart';

class WebRTCService {
  final RTCVideoRenderer videoLocal = RTCVideoRenderer();
  final RTCVideoRenderer videoRemoto = RTCVideoRenderer();

  RTCPeerConnection? _conexion;
  MediaStream? _flujoLocal;

  Future<void>? _inicializacion;
  Future<void>? _cierre;

  bool _liberado = false;
  bool _conexionCerrada = false;

  final Set<MediaStreamTrack> _pistasDetenidas =
      Set<MediaStreamTrack>.identity();

  bool _renderLocalInicializado = false;
  bool _renderRemotoInicializado = false;

  bool _cerrando = false;
  bool _preparado = false;
  bool _descripcionRemota = false;

  bool _microfonoActivo = true;
  bool _camaraActiva = true;

  bool get preparado => _preparado && !_cerrando;

  bool get microfonoActivo => _microfonoActivo;
  bool get camaraActiva => _camaraActiva;

  bool get tieneDescripcionRemota => _descripcionRemota;

  void Function(RTCIceCandidate)? alGenerarCandidato;

  void Function(RTCPeerConnectionState)? alCambiarConexion;

  void Function(RTCIceConnectionState)? alCambiarIce;

  void Function()? alRecibirVideo;

  RTCPeerConnection get _peer {
    if (!preparado || _conexion == null) {
      throw StateError('La conexion WebRTC no esta disponible.');
    }

    return _conexion!;
  }

  void _verificarAbierto() {
    if (_cerrando) {
      throw StateError('La conexion WebRTC se esta cerrando.');
    }
  }

  Future<void> inicializar({
    required List<Map<String, dynamic>> servidoresIce,
  }) {
    _verificarAbierto();

    return _inicializacion ??= _preparar(servidoresIce);
  }

  Future<void> _preparar(List<Map<String, dynamic>> servidoresIce) async {
    try {
      await videoLocal.initialize();
      _renderLocalInicializado = true;

      _verificarAbierto();

      await videoRemoto.initialize();
      _renderRemotoInicializado = true;

      _verificarAbierto();

      final configuracion = <String, dynamic>{
        'iceServers': servidoresIce,
        'sdpSemantics': 'unified-plan',
        'iceTransportPolicy': 'all',
      };

      final conexion = await createPeerConnection(configuracion);

      _conexion = conexion;

      _verificarAbierto();

      conexion.onIceCandidate = (candidato) {
        if (_cerrando) return;

        final contenido = candidato.candidate;

        if (contenido == null || contenido.isEmpty) {
          return;
        }

        alGenerarCandidato?.call(candidato);
      };

      conexion.onConnectionState = (estado) {
        if (!_cerrando) {
          alCambiarConexion?.call(estado);
        }
      };

      conexion.onIceConnectionState = (estado) {
        if (!_cerrando) {
          alCambiarIce?.call(estado);
        }
      };

      conexion.onTrack = (evento) {
        if (_cerrando) return;

        if (evento.streams.isNotEmpty) {
          videoRemoto.srcObject = evento.streams.first;

          alRecibirVideo?.call();
        }
      };

      final restricciones = <String, dynamic>{
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 640},
          'height': {'ideal': 480},
          'frameRate': {'ideal': 24, 'max': 30},
        },
      };

      final flujo = await navigator.mediaDevices.getUserMedia(restricciones);

      _flujoLocal = flujo;

      _verificarAbierto();

      if (flujo.getAudioTracks().isEmpty || flujo.getVideoTracks().isEmpty) {
        throw StateError('No se obtuvo acceso a la camara y al microfono.');
      }

      videoLocal.srcObject = flujo;

      for (final pista in flujo.getTracks()) {
        _verificarAbierto();

        await conexion.addTrack(pista, flujo);
      }

      _verificarAbierto();

      _preparado = true;
    } catch (_) {
      _cerrando = true;

      await _liberarRecursos();

      rethrow;
    }
  }

  Future<String> crearOferta() async {
    final conexion = _peer;

    final oferta = await conexion.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': true,
    });

    _verificarAbierto();

    final sdp = oferta.sdp;

    if (sdp == null || sdp.isEmpty) {
      throw StateError('No fue posible crear la oferta SDP.');
    }

    await conexion.setLocalDescription(oferta);

    _verificarAbierto();

    return sdp;
  }

  Future<void> aplicarOferta(String sdp) async {
    if (sdp.trim().isEmpty) {
      throw ArgumentError('Oferta SDP vacia.');
    }

    if (_descripcionRemota) {
      throw StateError('Ya existe una descripcion remota.');
    }

    final conexion = _peer;

    await conexion.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));

    _verificarAbierto();

    _descripcionRemota = true;
  }

  Future<String> crearRespuesta() async {
    final conexion = _peer;

    if (!_descripcionRemota) {
      throw StateError('Primero debe aplicarse la oferta remota.');
    }

    final respuesta = await conexion.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': true,
    });

    _verificarAbierto();

    final sdp = respuesta.sdp;

    if (sdp == null || sdp.isEmpty) {
      throw StateError('No fue posible crear la respuesta SDP.');
    }

    await conexion.setLocalDescription(respuesta);

    _verificarAbierto();

    return sdp;
  }

  Future<void> aplicarRespuesta(String sdp) async {
    if (sdp.trim().isEmpty) {
      throw ArgumentError('Respuesta SDP vacia.');
    }

    if (_descripcionRemota) {
      throw StateError('Ya existe una descripcion remota.');
    }

    final conexion = _peer;

    await conexion.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));

    _verificarAbierto();

    _descripcionRemota = true;
  }

  Future<void> agregarCandidatoRemoto({
    required String candidate,
    String? sdpMid,
    int? sdpMLineIndex,
  }) async {
    final conexion = _peer;

    if (!_descripcionRemota) {
      throw StateError('Todavia no existe una descripcion remota.');
    }

    if (candidate.trim().isEmpty) {
      throw ArgumentError('Candidato ICE vacio.');
    }

    await conexion.addCandidate(
      RTCIceCandidate(candidate, sdpMid, sdpMLineIndex),
    );

    _verificarAbierto();
  }

  void establecerMicrofono(bool activo) {
    _verificarAbierto();

    if (!preparado) {
      throw StateError('El motor no esta preparado.');
    }

    for (final pista in _flujoLocal!.getAudioTracks()) {
      pista.enabled = activo;
    }

    _microfonoActivo = activo;
  }

  void establecerCamara(bool activa) {
    _verificarAbierto();

    if (!preparado) {
      throw StateError('El motor no esta preparado.');
    }

    for (final pista in _flujoLocal!.getVideoTracks()) {
      pista.enabled = activa;
    }

    _camaraActiva = activa;
  }

  Future<void> cambiarCamara() async {
    _verificarAbierto();

    if (!preparado) {
      throw StateError('El motor no esta preparado.');
    }

    final pistas = _flujoLocal!.getVideoTracks();

    if (pistas.isEmpty) {
      throw StateError('No existe una pista de video.');
    }

    await Helper.switchCamera(pistas.first);

    _verificarAbierto();
  }

  Future<void> cerrar() {
    if (_liberado) {
      return Future<void>.value();
    }

    _cerrando = true;
    _preparado = false;

    return _cierre ??= _cerrarMotor();
  }

  Future<void> _cerrarMotor() async {
    try {
      try {
        await _inicializacion;
      } catch (_) {
        // Una inicializacion fallida puede conservar
        // recursos que requieren otro intento de cierre.
      }

      await _liberarRecursos();

      _liberado = true;
    } finally {
      _cierre = null;
    }
  }

  Future<void> _liberarRecursos() async {
    _preparado = false;
    _descripcionRemota = false;

    _microfonoActivo = false;
    _camaraActiva = false;

    alGenerarCandidato = null;
    alCambiarConexion = null;
    alCambiarIce = null;
    alRecibirVideo = null;

    final flujo = _flujoLocal;
    final conexion = _conexion;

    final errores = <Object>[];

    Future<bool> intentar(Future<void> Function() operacion) async {
      try {
        await operacion();
        return true;
      } catch (error) {
        errores.add(error);
        return false;
      }
    }

    // Detener las pistas locales sin descartar referencias
    // hasta confirmar la liberacion.
    var pistasLiberadas = true;

    if (flujo != null) {
      for (final pista in flujo.getTracks()) {
        if (_pistasDetenidas.contains(pista)) {
          continue;
        }

        final detenida = await intentar(() async {
          pista.enabled = false;
          await pista.stop();
        });

        if (detenida) {
          _pistasDetenidas.add(pista);
        } else {
          pistasLiberadas = false;
        }
      }
    }

    // Separar los renderizadores de los flujos.
    if (_renderLocalInicializado) {
      await intentar(() async {
        videoLocal.srcObject = null;
      });
    }

    if (_renderRemotoInicializado) {
      await intentar(() async {
        videoRemoto.srcObject = null;
      });
    }

    // Cerrar y liberar la conexion.
    if (conexion != null) {
      if (!_conexionCerrada) {
        _conexionCerrada = await intentar(() async {
          await conexion.close();
        });
      }

      if (_conexionCerrada) {
        final liberada = await intentar(() async {
          await conexion.dispose();
        });

        if (liberada) {
          _conexion = null;
        }
      }
    }

    // Conservar el flujo si alguna pista no pudo detenerse.
    if (flujo != null && pistasLiberadas) {
      final liberado = await intentar(() async {
        await flujo.dispose();
      });

      if (liberado) {
        _flujoLocal = null;
        _pistasDetenidas.clear();
      }
    }

    // Liberar renderizadores y conservar su estado
    // si el procedimiento falla.
    if (_renderLocalInicializado) {
      final liberado = await intentar(() async {
        videoLocal.srcObject = null;
        await videoLocal.dispose();
      });

      if (liberado) {
        _renderLocalInicializado = false;
      }
    }

    if (_renderRemotoInicializado) {
      final liberado = await intentar(() async {
        videoRemoto.srcObject = null;
        await videoRemoto.dispose();
      });

      if (liberado) {
        _renderRemotoInicializado = false;
      }
    }

    if (errores.isNotEmpty ||
        _conexion != null ||
        _flujoLocal != null ||
        _renderLocalInicializado ||
        _renderRemotoInicializado) {
      throw StateError('No fue posible liberar todos los recursos WebRTC.');
    }
  }
}
