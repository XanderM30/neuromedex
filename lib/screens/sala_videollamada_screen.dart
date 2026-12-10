import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../controllers/videollamada_controller.dart';
import '../models/videollamada.dart';
import '../theme/neuromedx_theme.dart';

class SalaVideollamadaScreen extends StatefulWidget {
  const SalaVideollamadaScreen({
    super.key,
    required this.uid,
    required this.usuarioId,
    required this.contacto,
    required this.llamada,
    required this.servidoresIce,
  });

  final String uid;
  final String usuarioId;
  final ContactoVideollamada contacto;
  final Videollamada llamada;
  final List<Map<String, dynamic>> servidoresIce;

  @override
  State<SalaVideollamadaScreen> createState() => _SalaVideollamadaScreenState();
}

class _SalaVideollamadaScreenState extends State<SalaVideollamadaScreen> {
  static const _fondoVideo = Color(0xFF102A27);
  static const _superficieVideo = Color(0xFF31504C);

  late final VideollamadaController _controlador;

  Timer? _reloj;

  bool _saliendo = false;
  bool _permitirSalida = false;
  bool _cambiandoCamara = false;
  bool _camaraFrontal = true;

  String? _errorLocal;

  bool get _mediaDisponible =>
      !_controlador.cerrado && _controlador.motor.preparado;

  bool get _controlesDisponibles => _mediaDisponible && !_saliendo;

  @override
  void initState() {
    super.initState();

    _controlador = VideollamadaController(
      uid: widget.uid,
      usuarioId: widget.usuarioId,
      contacto: widget.contacto,
      llamada: widget.llamada,
      servidoresIce: widget.servidoresIce,
    );

    _controlador.addListener(_actualizar);

    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      if (_controlador.cerrado) {
        _reloj?.cancel();
        return;
      }

      if (_controlador.conectado) {
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_iniciar());
      }
    });
  }

  void _actualizar() {
    if (!mounted) return;

    setState(() {});
  }

  Future<void> _iniciar() async {
    try {
      if (!widget.llamada.enCurso) {
        throw StateError('La llamada no esta aceptada.');
      }

      final camara = await Permission.camera.status;
      final microfono = await Permission.microphone.status;

      if (!mounted || _saliendo) return;

      if (!camara.isGranted || !microfono.isGranted) {
        setState(() {
          _errorLocal = 'Se requieren permisos de cámara y micrófono.';
        });

        await _controlador.finalizar();
        return;
      }

      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        throw StateError('La aplicacion no esta activa.');
      }

      await _controlador.iniciar();
    } catch (_) {
      if (!mounted || _saliendo) return;

      setState(() {
        _errorLocal = 'No fue posible preparar la videollamada.';
      });

      try {
        await _controlador.finalizar();
      } catch (_) {
        // No se reintenta automaticamente.
      }
    }
  }

  String get _estadoVisible {
    if (_errorLocal != null) return 'No disponible';

    switch (_controlador.estado) {
      case EstadoConexionVideollamada.inicial:
        return 'Iniciando';
      case EstadoConexionVideollamada.preparando:
        return 'Preparando dispositivos';
      case EstadoConexionVideollamada.negociando:
        return 'Estableciendo conexión';
      case EstadoConexionVideollamada.conectada:
        return 'Conectado';
      case EstadoConexionVideollamada.desconectada:
        return 'Conexión interrumpida';
      case EstadoConexionVideollamada.finalizando:
        return 'Finalizando';
      case EstadoConexionVideollamada.finalizada:
        return 'Llamada finalizada';
      case EstadoConexionVideollamada.error:
        return 'Error de conexión';
    }
  }

  String get _duracion {
    final inicio = _controlador.llamada.fechaAceptacion;

    if (inicio == null) return '00:00';

    final diferencia = DateTime.now().toUtc().difference(inicio);

    final segundos = diferencia.isNegative ? 0 : diferencia.inSeconds;

    String dos(int valor) => valor.toString().padLeft(2, '0');

    final horas = segundos ~/ 3600;
    final minutos = (segundos ~/ 60) % 60;
    final resto = segundos % 60;

    if (horas > 0) {
      return '${dos(horas)}:${dos(minutos)}:${dos(resto)}';
    }

    return '${dos(minutos)}:${dos(resto)}';
  }

  void _mostrarError(String mensaje) {
    if (!mounted || _saliendo) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensaje), backgroundColor: NeuroMedXColors.error),
    );
  }

  void _alternarMicrofono() {
    if (!_controlesDisponibles) return;

    try {
      _controlador.alternarMicrofono();
    } catch (_) {
      _mostrarError('No fue posible modificar el micrófono.');
    }
  }

  void _alternarCamara() {
    if (!_controlesDisponibles || _cambiandoCamara) {
      return;
    }

    try {
      _controlador.alternarCamara();
    } catch (_) {
      _mostrarError('No fue posible modificar la cámara.');
    }
  }

  Future<void> _girarCamara() async {
    if (!_controlesDisponibles ||
        _cambiandoCamara ||
        !_controlador.camaraActiva) {
      return;
    }

    setState(() => _cambiandoCamara = true);

    try {
      await _controlador.cambiarCamara();

      if (mounted && !_controlador.cerrado) {
        setState(() {
          _camaraFrontal = !_camaraFrontal;
        });
      }
    } catch (_) {
      _mostrarError('No fue posible cambiar de cámara.');
    } finally {
      if (mounted) {
        setState(() => _cambiandoCamara = false);
      }
    }
  }

  Future<void> _finalizar() async {
    if (_saliendo || !mounted) return;

    setState(() => _saliendo = true);

    try {
      await _controlador.finalizar();
    } catch (_) {
      if (mounted) {
        setState(() {
          _errorLocal = 'No se pudo confirmar el cierre remoto.';
        });
      }
    }

    if (!mounted) return;

    if (_controlador.error != null || _errorLocal != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'La sesión local se cerró. '
            'Consulta el estado de la llamada.',
          ),
        ),
      );
    }

    setState(() => _permitirSalida = true);

    await WidgetsBinding.instance.endOfFrame;

    if (!mounted) return;

    Navigator.of(context).pop();
  }

  Future<void> _confirmarSalida() async {
    if (_saliendo || !mounted) return;

    if (_controlador.cerrado) {
      await _finalizar();
      return;
    }

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Finalizar videollamada'),
        content: const Text('¿Deseas finalizar la consulta audiovisual?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NeuroMedXColors.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Finalizar'),
          ),
        ],
      ),
    );

    if (!mounted || confirmado != true) return;

    await _finalizar();
  }

  Widget _encabezado() {
    final conectado = _controlador.conectado;

    return Container(
      color: NeuroMedXColors.primary700,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const Icon(
            Icons.medical_services_outlined,
            color: Colors.white,
            size: 28,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Consulta médica',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  _estadoVisible,
                  style: const TextStyle(
                    color: NeuroMedXColors.secondarySurface,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (conectado)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: NeuroMedXColors.primary900,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _duracion,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _espera() {
    final terminado = _controlador.cerrado;
    final error =
        _errorLocal != null ||
        _controlador.estado == EstadoConexionVideollamada.error;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 46,
              backgroundColor: _superficieVideo,
              child: Icon(
                error
                    ? Icons.error_outline
                    : terminado
                    ? Icons.call_end
                    : Icons.person_outline,
                color: error
                    ? Colors.red.shade300
                    : NeuroMedXColors.secondarySurface,
                size: 48,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              widget.contacto.nombreCompleto,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorLocal ?? _estadoVisible,
              textAlign: TextAlign.center,
              style: const TextStyle(color: NeuroMedXColors.secondarySurface),
            ),
            if (!terminado && !error && !_controlador.conectado) ...[
              const SizedBox(height: 24),
              const CircularProgressIndicator(
                color: NeuroMedXColors.secondarySurface,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _videoRemoto() {
    if (!_mediaDisponible || _controlador.videoRemoto.srcObject == null) {
      return _espera();
    }

    return RTCVideoView(
      _controlador.videoRemoto,
      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
    );
  }

  Widget _videoLocal() {
    final mostrarVideo =
        _mediaDisponible &&
        _controlador.camaraActiva &&
        _controlador.videoLocal.srcObject != null;

    return Container(
      width: 104,
      height: 144,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _superficieVideo,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NeuroMedXColors.secondarySurface, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (mostrarVideo)
            RTCVideoView(
              _controlador.videoLocal,
              mirror: _camaraFrontal,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else
            const Center(
              child: Icon(
                Icons.videocam_off_outlined,
                color: Colors.white70,
                size: 30,
              ),
            ),
          const Positioned(
            bottom: 8,
            left: 8,
            child: Text(
              'Tú',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                shadows: [Shadow(color: Colors.black, blurRadius: 4)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _areaVideo() {
    return Expanded(
      child: ColoredBox(
        color: _fondoVideo,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _videoRemoto(),
            if (_mediaDisponible)
              Positioned(top: 16, right: 16, child: _videoLocal()),
            if (_mediaDisponible && !_controlador.conectado)
              Positioned(
                left: 12,
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: NeuroMedXColors.primary900,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _estadoVisible,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _control({
    required IconData icono,
    required String etiqueta,
    required VoidCallback? accion,
    Color color = NeuroMedXColors.primary700,
  }) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: etiqueta,
            onPressed: accion,
            style: IconButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
              disabledBackgroundColor: _superficieVideo,
              disabledForegroundColor: Colors.white38,
              minimumSize: const Size(48, 48),
            ),
            icon: Icon(icono, size: 24),
          ),
          const SizedBox(height: 6),
          Text(
            etiqueta,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _barraControles() {
    final microfono = _controlador.microfonoActivo;
    final camara = _controlador.camaraActiva;
    final terminado = _controlador.cerrado;

    return Container(
      color: NeuroMedXColors.primary900,
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 18),
      child: Row(
        children: [
          _control(
            icono: microfono ? Icons.mic : Icons.mic_off,
            etiqueta: 'Micrófono',
            color: microfono ? NeuroMedXColors.primary700 : _superficieVideo,
            accion: _controlesDisponibles ? _alternarMicrofono : null,
          ),
          _control(
            icono: camara ? Icons.videocam : Icons.videocam_off,
            etiqueta: 'Cámara',
            color: camara ? NeuroMedXColors.primary700 : _superficieVideo,
            accion: _controlesDisponibles && !_cambiandoCamara
                ? _alternarCamara
                : null,
          ),
          _control(
            icono: Icons.cameraswitch_outlined,
            etiqueta: 'Girar',
            accion: _controlesDisponibles && camara && !_cambiandoCamara
                ? () => _girarCamara()
                : null,
          ),
          _control(
            icono: terminado ? Icons.close : Icons.call_end,
            etiqueta: terminado ? 'Cerrar' : 'Finalizar',
            color: NeuroMedXColors.error,
            accion: _saliendo ? null : () => _confirmarSalida(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _permitirSalida,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_saliendo) {
          unawaited(_confirmarSalida());
        }
      },
      child: Scaffold(
        backgroundColor: NeuroMedXColors.primary900,
        body: SafeArea(
          child: Column(
            children: [
              _encabezado(),
              _areaVideo(),
              if (_saliendo)
                const LinearProgressIndicator(
                  color: NeuroMedXColors.secondarySurface,
                ),
              _barraControles(),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _reloj?.cancel();

    _controlador.removeListener(_actualizar);
    _controlador.dispose();

    super.dispose();
  }
}
