import 'dart:async';
import 'dart:collection';

import 'package:firebase_auth/firebase_auth.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../models/videollamada.dart';
import '../models/senal_webrtc.dart';
import '../services/videollamadas_service.dart';
import '../services/webrtc_service.dart';
import '../services/autorizacion_sesion_service.dart';

enum EstadoConexionVideollamada {
  inicial,
  preparando,
  negociando,
  conectada,
  desconectada,
  finalizando,
  finalizada,
  error,
}

class VideollamadaController extends ChangeNotifier
    with WidgetsBindingObserver {
  VideollamadaController({
    required this.uid,
    required this.usuarioId,
    required this.contacto,
    required Videollamada llamada,
    required List<Map<String, dynamic>> servidoresIce,
    VideollamadasService? servicio,
    WebRTCService? motor,
  }) : _llamada = llamada,
       _servidoresIce = List.unmodifiable(servidoresIce),
       _servicio = servicio ?? VideollamadasService(),
       motor = motor ?? WebRTCService();

  final String uid;
  final String usuarioId;
  final ContactoVideollamada contacto;

  final List<Map<String, dynamic>> _servidoresIce;
  final VideollamadasService _servicio;

  final WebRTCService motor;

  final _autorizacion = AutorizacionSesionService.instancia;

  bool _recursoRegistrado = false;
  bool _liberacionConfirmada = false;

  Videollamada _llamada;

  EstadoConexionVideollamada _estado = EstadoConexionVideollamada.inicial;

  final _candidatosLocales = Queue<ContenidoSenalWebRTC>();

  final _candidatosRemotos = Queue<ContenidoSenalWebRTC>();

  StreamSubscription<User?>? _suscripcion;

  Timer? _temporizador;
  Timer? _vigilancia;
  Timer? _temporizadorNegociacion;
  Timer? _temporizadorDesconexion;

  Future<void>? _cierreRemoto;

  static const _limiteNegociacion = Duration(seconds: 45);
  static const _limiteDesconexion = Duration(seconds: 10);

  Future<void>? _cierre;

  DateTime? _ultimaAutorizacion;

  bool _observando = false;
  bool _iniciado = false;
  bool _cerrado = false;
  bool _destruido = false;
  bool _consultando = false;
  bool _enviando = false;
  bool _sdpEnviado = false;

  int _cursor = 0;
  int _totalEnviadas = 0;

  String? _error;

  static const _maximoSenales = 500;

  Videollamada get llamada => _llamada;

  EstadoConexionVideollamada get estado => _estado;

  String? get error => _error;

  bool get conectado => _estado == EstadoConexionVideollamada.conectada;

  bool get cerrado => _cerrado;

  bool get esIniciador => _llamada.esIniciador(usuarioId);

  bool get microfonoActivo => motor.microfonoActivo;

  bool get camaraActiva => motor.camaraActiva;

  RTCVideoRenderer get videoLocal => motor.videoLocal;

  RTCVideoRenderer get videoRemoto => motor.videoRemoto;

  void _notificar() {
    if (!_destruido) {
      notifyListeners();
    }
  }

  void _establecerEstado(EstadoConexionVideollamada estado) {
    _estado = estado;
    _notificar();
  }

  void _verificarVigencia() {
    if (_cerrado || _destruido) {
      throw StateError('La videollamada esta cerrada.');
    }

    _autorizacion.verificarAutorizacion(uid);
    _servicio.verificarSesion(uid);
  }

  void _cambioAutorizacion() {
    if (!_autorizacion.permite(uid)) {
      _cerrarEnSegundoPlano(EstadoConexionVideollamada.finalizada);
    }
  }

  Future<void> _cerrarPorSesion() {
    return _cerrarSeguro(EstadoConexionVideollamada.finalizada);
  }

  void _cerrarEnSegundoPlano(EstadoConexionVideollamada estadoFinal) {
    unawaited(() async {
      try {
        await _cerrarSeguro(estadoFinal);
      } catch (_) {
        // El recurso permanece registrado para reintento.
      }
    }());
  }

  Future<void> iniciar() async {
    if (_iniciado || _cerrado || _destruido) {
      throw StateError('El controlador no puede iniciarse nuevamente.');
    }

    _iniciado = true;

    _establecerEstado(EstadoConexionVideollamada.preparando);

    _temporizadorNegociacion = Timer(_limiteNegociacion, () {
      if (!_cerrado && !conectado) {
        _fallar('Se agoto el tiempo para establecer la conexion.');
      }
    });

    try {
      _verificarVigencia();

      _autorizacion.registrarRecursoCierre(this, _cerrarPorSesion);

      _recursoRegistrado = true;

      _autorizacion.addListener(_cambioAutorizacion);

      if (!_llamada.enCurso || _llamada.relacionId != contacto.relacionId) {
        throw StateError('La llamada debe estar aceptada.');
      }

      WidgetsBinding.instance.addObserver(this);
      _observando = true;

      _suscripcion = FirebaseAuth.instance.userChanges().listen(
        (usuario) {
          if (usuario == null || usuario.uid != uid || !usuario.emailVerified) {
            _fallar(
              'La sesion de usuario dejo de ser valida.',
              notificarServidor: false,
            );
          }
        },
        onError: (Object error) {
          _fallar(
            'No fue posible verificar la sesion.',
            notificarServidor: false,
          );
        },
      );

      final identidad = await _servicio.obtenerUsuarioId(uidEsperado: uid);

      _verificarVigencia();

      if (identidad != usuarioId) {
        throw StateError('Identidad de usuario incorrecta.');
      }

      await _actualizarEstadoServidor();

      _verificarVigencia();

      _vigilancia = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_cerrado) return;

        try {
          _verificarVigencia();

          final ultima = _ultimaAutorizacion;

          if (ultima == null ||
              DateTime.now().difference(ultima) > const Duration(seconds: 25)) {
            _fallar('No fue posible confirmar la autorizacion.');
          }

          final limite = _llamada.limiteSesion;

          if (limite != null && !DateTime.now().toUtc().isBefore(limite)) {
            _fallar('Se alcanzo el limite de la videollamada.');
          }
        } catch (_) {
          _fallar('La sesion dejo de ser valida.', notificarServidor: false);
        }
      });

      motor.alGenerarCandidato = _recibirCandidatoLocal;

      motor.alCambiarConexion = _cambioConexion;

      motor.alRecibirVideo = _notificar;

      await motor.inicializar(servidoresIce: _servidoresIce);

      _verificarVigencia();

      await _actualizarEstadoServidor();

      _verificarVigencia();

      _establecerEstado(EstadoConexionVideollamada.negociando);

      if (esIniciador) {
        final oferta = await motor.crearOferta();

        _verificarVigencia();

        await _enviarSenal(ContenidoSenalWebRTC.oferta(oferta));

        _sdpEnviado = true;

        unawaited(_enviarCandidatosLocales());
      }

      _verificarVigencia();

      _temporizador = Timer.periodic(
        const Duration(seconds: 3),
        (_) => unawaited(_consultar()),
      );

      await _consultar();
    } catch (_) {
      _fallar('No fue posible preparar la videollamada.');
    }
  }

  Future<void> _actualizarEstadoServidor() async {
    _verificarVigencia();

    final actual = await _servicio.consultar(
      uidEsperado: uid,
      usuarioIdEsperado: usuarioId,
      contacto: contacto,
      videollamadaId: _llamada.id,
    );

    _verificarVigencia();

    if (actual.iniciadaPor != _llamada.iniciadaPor) {
      throw StateError('Cambio inesperado de participante.');
    }

    _llamada = actual;

    if (!actual.enCurso) {
      _cerrarEnSegundoPlano(EstadoConexionVideollamada.finalizada);

      return;
    }

    _ultimaAutorizacion = DateTime.now();
  }

  void _cambioConexion(RTCPeerConnectionState estado) {
    if (_cerrado) return;

    switch (estado) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _temporizadorNegociacion?.cancel();
        _temporizadorNegociacion = null;

        _temporizadorDesconexion?.cancel();
        _temporizadorDesconexion = null;

        _establecerEstado(EstadoConexionVideollamada.conectada);
        break;

      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _establecerEstado(EstadoConexionVideollamada.desconectada);

        _temporizadorDesconexion ??= Timer(_limiteDesconexion, () {
          if (!_cerrado && !conectado) {
            _fallar('No fue posible recuperar la conexion audiovisual.');
          }
        });
        break;

      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _fallar('Se perdio la conexion audiovisual.');
        break;

      default:
        break;
    }
  }

  void _recibirCandidatoLocal(RTCIceCandidate candidato) {
    if (_cerrado) return;

    try {
      final valor = candidato.candidate;

      if (valor == null || valor.isEmpty) return;

      if (_candidatosLocales.length >= _maximoSenales) {
        throw StateError('Limite de candidatos alcanzado.');
      }

      _candidatosLocales.add(
        ContenidoSenalWebRTC.candidatoIce(
          candidate: valor,
          sdpMid: candidato.sdpMid,
          sdpMLineIndex: candidato.sdpMLineIndex,
        ),
      );

      if (_sdpEnviado) {
        unawaited(_enviarCandidatosLocales());
      }
    } catch (_) {
      _fallar('No fue posible preparar la conectividad ICE.');
    }
  }

  Future<void> _enviarSenal(ContenidoSenalWebRTC senal) async {
    _verificarVigencia();

    if (_totalEnviadas >= _maximoSenales) {
      throw StateError('Limite de senales alcanzado.');
    }

    await _servicio.enviarSenal(
      uidEsperado: uid,
      usuarioIdEsperado: usuarioId,
      contacto: contacto,
      llamada: _llamada,
      senal: senal,
    );

    _verificarVigencia();

    _totalEnviadas++;
  }

  Future<void> _enviarCandidatosLocales() async {
    if (_enviando || !_sdpEnviado || _cerrado) {
      return;
    }

    _enviando = true;

    try {
      while (!_cerrado && _candidatosLocales.isNotEmpty) {
        final candidato = _candidatosLocales.removeFirst();

        await _enviarSenal(candidato);
      }
    } catch (_) {
      _fallar('No fue posible enviar la senalizacion ICE.');
    } finally {
      _enviando = false;
    }
  }

  Future<void> _consultar() async {
    if (_consultando || _cerrado) return;

    _consultando = true;

    try {
      await _actualizarEstadoServidor();

      if (_cerrado) return;

      var paginas = 0;

      while (!_cerrado && paginas < 10) {
        final resultado = await _servicio.recibirSenales(
          uidEsperado: uid,
          usuarioIdEsperado: usuarioId,
          contacto: contacto,
          llamada: _llamada,
          despuesDe: _cursor,
          limite: 50,
        );

        _verificarVigencia();

        for (final senal in resultado.senales) {
          await _procesarSenal(senal);

          _verificarVigencia();

          _cursor = senal.id;
        }

        if (_cursor != resultado.cursor) {
          throw StateError('Cursor de senalizacion incorrecto.');
        }

        paginas++;

        if (!resultado.hayMas) break;
      }
    } catch (_) {
      _fallar('Se perdio la comunicacion autorizada con NeuroMedX.');
    } finally {
      _consultando = false;
    }
  }

  Future<void> _procesarSenal(SenalWebRTC senal) async {
    _verificarVigencia();

    final contenido = senal.contenido;

    if (contenido == null) {
      throw StateError('Senal sin contenido.');
    }

    switch (senal.tipo) {
      case TipoSenalWebRTC.oferta:
        if (esIniciador || motor.tieneDescripcionRemota) {
          throw StateError('Oferta SDP inesperada.');
        }

        await motor.aplicarOferta(contenido.contenido['sdp'] as String);

        _verificarVigencia();

        final respuesta = await motor.crearRespuesta();

        _verificarVigencia();

        await _enviarSenal(ContenidoSenalWebRTC.respuesta(respuesta));

        _sdpEnviado = true;

        await _aplicarCandidatosPendientes();

        unawaited(_enviarCandidatosLocales());

        break;

      case TipoSenalWebRTC.respuesta:
        if (!esIniciador || !_sdpEnviado || motor.tieneDescripcionRemota) {
          throw StateError('Respuesta SDP inesperada.');
        }

        await motor.aplicarRespuesta(contenido.contenido['sdp'] as String);

        _verificarVigencia();

        await _aplicarCandidatosPendientes();

        break;

      case TipoSenalWebRTC.candidatoIce:
        if (!motor.tieneDescripcionRemota) {
          if (_candidatosRemotos.length >= _maximoSenales) {
            throw StateError('Limite de candidatos remotos alcanzado.');
          }

          _candidatosRemotos.add(contenido);
        } else {
          await _aplicarCandidato(contenido);
        }

        break;
    }
  }

  Future<void> _aplicarCandidatosPendientes() async {
    while (!_cerrado && _candidatosRemotos.isNotEmpty) {
      final candidato = _candidatosRemotos.removeFirst();

      await _aplicarCandidato(candidato);
    }
  }

  Future<void> _aplicarCandidato(ContenidoSenalWebRTC candidato) async {
    _verificarVigencia();

    final datos = candidato.contenido;

    await motor.agregarCandidatoRemoto(
      candidate: datos['candidate'] as String,
      sdpMid: datos['sdpMid'] as String?,
      sdpMLineIndex: datos['sdpMLineIndex'] as int?,
    );

    _verificarVigencia();
  }

  void alternarMicrofono() {
    _verificarVigencia();

    motor.establecerMicrofono(!motor.microfonoActivo);

    _notificar();
  }

  void alternarCamara() {
    _verificarVigencia();

    motor.establecerCamara(!motor.camaraActiva);

    _notificar();
  }

  Future<void> cambiarCamara() async {
    _verificarVigencia();

    await motor.cambiarCamara();

    _verificarVigencia();

    _notificar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_cerrado) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _fallar('La videollamada se cerro por privacidad.');
    }
  }

  void _fallar(String mensaje, {bool notificarServidor = true}) {
    if (_cerrado) return;

    _error = mensaje;

    final llamadaActual = _llamada;

    _cerrarEnSegundoPlano(EstadoConexionVideollamada.error);

    if (notificarServidor &&
        _autorizacion.permite(uid) &&
        llamadaActual.enCurso) {
      unawaited(_solicitarCierreRemoto(llamadaActual));
    }
  }

  Future<void> _solicitarCierreRemoto(Videollamada llamadaActual) {
    if (!llamadaActual.enCurso || !_autorizacion.permite(uid)) {
      return Future<void>.value();
    }

    return _cierreRemoto ??= _confirmarCierreRemoto(llamadaActual);
  }

  Future<void> _confirmarCierreRemoto(Videollamada llamadaActual) async {
    try {
      _autorizacion.verificarAutorizacion(uid);
      _servicio.verificarSesion(uid);

      _llamada = await _servicio.cambiarEstado(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
        contacto: contacto,
        llamada: llamadaActual,
        accion: AccionVideollamada.finalizar,
      );

      _notificar();
    } catch (_) {
      // No se repite el POST.
      // Se consulta el estado para resolver un posible
      // cierre concurrente o una respuesta perdida.

      try {
        _autorizacion.verificarAutorizacion(uid);
        _servicio.verificarSesion(uid);

        final actual = await _servicio.consultar(
          uidEsperado: uid,
          usuarioIdEsperado: usuarioId,
          contacto: contacto,
          videollamadaId: llamadaActual.id,
        );

        _llamada = actual;

        if (!actual.activa) {
          _notificar();
          return;
        }
      } catch (_) {
        // El estado remoto no pudo verificarse.
      }

      const aviso = 'No se pudo confirmar el cierre en el servidor.';

      _error = _error == null ? aviso : '$_error $aviso';

      _notificar();
    }
  }

  Future<void> finalizar() async {
    if (_cerrado) {
      await _cerrarSeguro(EstadoConexionVideollamada.finalizada);

      await _cierreRemoto;
      return;
    }

    final llamadaActual = _llamada;

    final cierreLocal = _cerrarSeguro(EstadoConexionVideollamada.finalizada);

    final cierreRemoto = _solicitarCierreRemoto(llamadaActual);

    await Future.wait<void>([cierreLocal, cierreRemoto]);
  }

  Future<void> _cerrarSeguro(EstadoConexionVideollamada estadoFinal) {
    if (_liberacionConfirmada) {
      return Future<void>.value();
    }

    final pendiente = _cierre;

    if (pendiente != null) {
      return pendiente;
    }

    _cerrado = true;

    final completer = Completer<void>();

    _cierre = completer.future;

    _temporizador?.cancel();
    _vigilancia?.cancel();
    _temporizadorNegociacion?.cancel();
    _temporizadorDesconexion?.cancel();

    _temporizador = null;
    _vigilancia = null;
    _temporizadorNegociacion = null;
    _temporizadorDesconexion = null;

    _candidatosLocales.clear();
    _candidatosRemotos.clear();

    _autorizacion.removeListener(_cambioAutorizacion);

    if (_observando) {
      WidgetsBinding.instance.removeObserver(this);
      _observando = false;
    }

    _establecerEstado(EstadoConexionVideollamada.finalizando);

    unawaited(_ejecutarCierreSeguro(completer, estadoFinal));

    return completer.future;
  }

  Future<void> _ejecutarCierreSeguro(
    Completer<void> completer,
    EstadoConexionVideollamada estadoFinal,
  ) async {
    var fallo = false;

    try {
      try {
        await motor.cerrar();
      } catch (_) {
        fallo = true;
      }

      try {
        await _suscripcion?.cancel();
        _suscripcion = null;
      } catch (_) {
        fallo = true;
      }

      if (fallo) {
        throw StateError('No fue posible confirmar la liberacion audiovisual.');
      }

      _liberacionConfirmada = true;

      if (_recursoRegistrado) {
        _autorizacion.retirarRecursoCierre(this);
        _recursoRegistrado = false;
      }

      _establecerEstado(estadoFinal);

      completer.complete();
    } catch (error, traza) {
      _error =
          'No fue posible confirmar la liberacion '
          'de todos los recursos audiovisuales.';

      _establecerEstado(EstadoConexionVideollamada.error);

      completer.completeError(error, traza);
    } finally {
      _cierre = null;
    }
  }

  @override
  void dispose() {
    _destruido = true;

    final solicitarCierre = !_cerrado && _llamada.enCurso;
    final llamadaActual = _llamada;

    _cerrarEnSegundoPlano(EstadoConexionVideollamada.finalizada);

    if (solicitarCierre) {
      unawaited(_solicitarCierreRemoto(llamadaActual));
    }

    super.dispose();
  }
}
