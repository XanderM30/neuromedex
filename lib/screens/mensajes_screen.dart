import '../widgets/ruta_privada.dart';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/mensaje_clinico.dart';
import '../services/mensajes_service.dart';
import '../services/sesion_paciente_service.dart';

String _fechaMensaje(DateTime fecha) {
  final local = fecha.toLocal();

  String dos(int n) => n.toString().padLeft(2, '0');

  return '${dos(local.day)}/${dos(local.month)}/${local.year} '
      '${dos(local.hour)}:${dos(local.minute)}';
}

class MensajesScreen extends StatefulWidget {
  const MensajesScreen({super.key});

  @override
  State<MensajesScreen> createState() => _MensajesScreenState();
}

class _MensajesScreenState extends State<MensajesScreen>
    with WidgetsBindingObserver {
  final _servicio = MensajesService();
  final _sesion = SesionPacienteService();

  StreamSubscription<User?>? _suscripcion;
  Timer? _temporizador;

  String? _uid;
  String? _usuarioId;
  String? _error;

  bool _ocupado = false;
  bool _invalidada = false;
  bool _primerCarga = true;
  bool _activa = true;

  List<ConversacionClinica> _conversaciones = [];

  bool get _sesionValida =>
      !_invalidada &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    try {
      _uid = _sesion.obtenerUid();

      _suscripcion = FirebaseAuth.instance.userChanges().listen((usuario) {
        if (usuario?.uid != _uid || usuario?.emailVerified != true) {
          _invalidar();
        }
      });

      _cargar();

      _temporizador = Timer.periodic(const Duration(seconds: 20), (_) {
        if (_activa && ModalRoute.of(context)?.isCurrent == true) {
          _cargar();
        }
      });
    } catch (_) {
      _invalidada = true;
      _primerCarga = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _activa = state == AppLifecycleState.resumed;

    if (_activa && ModalRoute.of(context)?.isCurrent == true) {
      _cargar();
    }
  }

  void _invalidar() {
    if (!mounted || _invalidada) return;

    _temporizador?.cancel();

    setState(() {
      _invalidada = true;
      _conversaciones = [];
      _usuarioId = null;
      _error = null;
      _primerCarga = false;
    });
  }

  Future<void> _cargar() async {
    if (!mounted || !_sesionValida || _ocupado || !_activa) return;

    setState(() => _ocupado = true);

    try {
      final usuarioId =
          _usuarioId ?? await _servicio.obtenerUsuarioId(uidEsperado: _uid!);

      if (!mounted || !_sesionValida) return;

      final resultado = await _servicio.listar(
        uidEsperado: _uid!,
        usuarioIdEsperado: usuarioId,
      );

      if (!mounted || !_sesionValida) return;

      setState(() {
        _usuarioId = usuarioId;
        _conversaciones = resultado.conversaciones;
        _error = null;
      });
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _conversaciones = [];
        _error = 'No fue posible consultar las conversaciones.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _primerCarga = false;
        });
      }
    }
  }

  Future<void> _abrir(ConversacionClinica conversacion) async {
    if (!_sesionValida || _ocupado || _usuarioId == null) return;

    await Navigator.of(context).push(
      RutaPrivada<void>(
        uidEsperado: _uid!,
        builder: (_) => ChatClinicoScreen(
          conversacion: conversacion,
          uidEsperado: _uid!,
          usuarioId: _usuarioId!,
        ),
      ),
    );

    if (mounted && _sesionValida) {
      await _cargar();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _temporizador?.cancel();
    _suscripcion?.cancel();
    _conversaciones = [];
    super.dispose();
  }

  Widget _contenido() {
    if (!_sesionValida) {
      return const Center(child: Text('Inicia sesi\u00f3n nuevamente.'));
    }

    if (_primerCarga) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (_error != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(_error!),
                    TextButton(
                      onPressed: _ocupado ? null : _cargar,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            )
          else if (_conversaciones.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.chat_bubble_outline, size: 56, color: Colors.teal),
                  SizedBox(height: 16),
                  Text('No tienes conversaciones disponibles.'),
                  SizedBox(height: 8),
                  Text(
                    'Necesitas una vinculaci\u00f3n activa y '
                    'autorizar la comunicaci\u00f3n con tu m\u00e9dico.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            for (final conversacion in _conversaciones)
              Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.medical_services_outlined),
                  ),
                  title: Text(conversacion.nombreCompleto),
                  subtitle: Text(
                    conversacion.ultimaActividad == null
                        ? 'Conversaci\u00f3n disponible'
                        : _fechaMensaje(conversacion.ultimaActividad!),
                  ),
                  trailing: conversacion.noLeidos > 0
                      ? CircleAvatar(
                          radius: 16,
                          backgroundColor: Colors.teal,
                          foregroundColor: Colors.white,
                          child: Text(
                            conversacion.noLeidos > 99
                                ? '99+'
                                : '${conversacion.noLeidos}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: _ocupado ? null : () => _abrir(conversacion),
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: const Text('Mensajes'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Actualizar conversaciones',
            onPressed: _ocupado || !_sesionValida ? null : _cargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_ocupado && !_primerCarga) const LinearProgressIndicator(),
          Expanded(child: _contenido()),
        ],
      ),
    );
  }
}

class ChatClinicoScreen extends StatefulWidget {
  const ChatClinicoScreen({
    super.key,
    required this.conversacion,
    required this.uidEsperado,
    required this.usuarioId,
  });

  final ConversacionClinica conversacion;
  final String uidEsperado;
  final String usuarioId;

  @override
  State<ChatClinicoScreen> createState() => _ChatClinicoScreenState();
}

class _ChatClinicoScreenState extends State<ChatClinicoScreen>
    with WidgetsBindingObserver {
  final _servicio = MensajesService();
  final _texto = TextEditingController();

  StreamSubscription<User?>? _suscripcion;
  Timer? _temporizador;

  List<MensajeClinico> _mensajes = [];

  String? _error;
  String? _pendienteId;
  String? _pendienteTexto;

  int _pagina = 0;

  bool _hayMas = false;
  bool _cargando = false;
  bool _enviando = false;
  bool _invalidada = false;
  bool _activa = true;
  bool _autorizada = false;

  bool get _ocupado => _cargando || _enviando;

  bool get _sesionValida =>
      !_invalidada &&
      FirebaseAuth.instance.currentUser?.uid == widget.uidEsperado &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  bool get _visible =>
      mounted && _activa && ModalRoute.of(context)?.isCurrent == true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _suscripcion = FirebaseAuth.instance.userChanges().listen((usuario) {
      if (usuario?.uid != widget.uidEsperado ||
          usuario?.emailVerified != true) {
        _invalidar();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _cargar();
      }
    });

    _temporizador = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_visible) {
        _cargar();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _activa = state == AppLifecycleState.resumed;

    if (!_activa && mounted) {
      setState(() => _autorizada = false);
    }

    if (_visible) {
      _cargar();
    }
  }

  void _invalidar() {
    if (!mounted || _invalidada) return;

    _temporizador?.cancel();

    setState(() {
      _invalidada = true;
      _autorizada = false;
      _mensajes = [];
      _pendienteId = null;
      _pendienteTexto = null;
      _error = null;
      _texto.clear();
    });
  }

  void _combinar(List<MensajeClinico> nuevos, {bool limpiar = false}) {
    final mapa = <String, MensajeClinico>{
      if (!limpiar)
        for (final mensaje in _mensajes) mensaje.id: mensaje,
      for (final mensaje in nuevos) mensaje.id: mensaje,
    };

    _mensajes = mapa.values.toList()
      ..sort((a, b) {
        final fecha = b.fechaEnvio.compareTo(a.fechaEnvio);
        return fecha != 0 ? fecha : b.id.compareTo(a.id);
      });
  }

  Future<void> _cargar({bool anteriores = false}) async {
    if (!_visible || !_sesionValida || _ocupado) return;

    if (anteriores && !_hayMas) return;

    setState(() => _cargando = true);

    try {
      final resultado = await _servicio.historial(
        uidEsperado: widget.uidEsperado,
        usuarioIdEsperado: widget.usuarioId,
        conversacion: widget.conversacion,
        pagina: anteriores ? _pagina + 1 : 1,
      );

      if (!mounted || !_sesionValida || !_visible) return;

      setState(() {
        _combinar(resultado.mensajes, limpiar: !anteriores && !_autorizada);

        if (anteriores || _pagina == 0 || !_autorizada) {
          _pagina = resultado.pagina;
          _hayMas = resultado.hayMas;
        } else {
          _hayMas = _pagina < resultado.totalPaginas;
        }

        _autorizada = true;
        _error = null;
      });

      if (_visible && _sesionValida) {
        try {
          await _servicio.confirmarLectura(
            uidEsperado: widget.uidEsperado,
            usuarioIdEsperado: widget.usuarioId,
            conversacion: widget.conversacion,
            mensajes: resultado.mensajes,
          );
        } catch (_) {
          if (mounted && _sesionValida) {
            setState(() {
              _autorizada = false;
              _mensajes = [];
              _pagina = 0;
              _hayMas = false;
              _error = 'No fue posible confirmar la lectura.';
            });
          }
        }
      }
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _autorizada = false;
        _mensajes = [];
        _pagina = 0;
        _hayMas = false;
        _error =
            'No fue posible acceder a la conversaci\u00f3n. '
            'Comprueba tu conexi\u00f3n y los permisos vigentes.';
      });
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  Future<void> _enviar() async {
    if (!_visible || !_sesionValida || !_autorizada || _ocupado) {
      return;
    }

    String contenido;

    try {
      contenido = MensajesService.validarContenido(
        _pendienteTexto ?? _texto.text,
      );
    } on ArgumentError {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe entre 1 y 4000 caracteres.')),
      );
      return;
    }

    setState(() {
      _pendienteId ??= MensajesService.generarIdMensaje();
      _pendienteTexto ??= contenido;
      _enviando = true;
      _error = null;
    });

    try {
      final resultado = await _servicio.enviar(
        uidEsperado: widget.uidEsperado,
        usuarioIdEsperado: widget.usuarioId,
        relacionId: widget.conversacion.relacionId,
        mensajeId: _pendienteId!,
        contenido: _pendienteTexto!,
      );

      if (!mounted || !_sesionValida) return;

      setState(() {
        if (_autorizada && _visible) {
          _combinar([resultado.mensaje]);
        }
        _pendienteId = null;
        _pendienteTexto = null;
        _texto.clear();
      });
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _autorizada = false;
        _mensajes = [];
        _pagina = 0;
        _hayMas = false;
        _error =
            'No se pudo confirmar el env\u00edo. '
            'Actualiza la conversaci\u00f3n antes de reintentar.';
      });
    } finally {
      if (mounted) {
        setState(() => _enviando = false);
      }
    }

    if (_visible && _sesionValida) {
      await _cargar();
    }
  }

  Future<void> _descartarPendiente() async {
    if (_ocupado || !_sesionValida) return;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Descartar reintento'),
        content: const Text(
          'El mensaje pudo haber llegado al servidor. '
          'Descartar el reintento no elimina un mensaje enviado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );

    if (!mounted || !_sesionValida || confirmado != true) return;

    setState(() {
      _pendienteId = null;
      _pendienteTexto = null;
      _texto.clear();
    });
  }

  Widget _burbuja(MensajeClinico mensaje) {
    final propio = mensaje.esPropio(widget.usuarioId);

    return Align(
      alignment: propio ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: propio ? Colors.teal.shade100 : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(mensaje.contenido, style: const TextStyle(fontSize: 15)),
            const SizedBox(height: 6),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _fechaMensaje(mensaje.fechaEnvio),
                  style: const TextStyle(fontSize: 10, color: Colors.black54),
                ),
                if (propio) ...[
                  const SizedBox(width: 5),
                  Icon(
                    mensaje.leido ? Icons.done_all : Icons.done,
                    size: 16,
                    color: mensaje.leido ? Colors.teal : Colors.grey,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _historial() {
    if (!_autorizada) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _cargando
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 40),
                    const SizedBox(height: 12),
                    Text(
                      _error ?? 'Conversaci\u00f3n no disponible.',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: _ocupado ? null : () => _cargar(),
                      child: const Text('Actualizar'),
                    ),
                  ],
                ),
        ),
      );
    }

    if (_mensajes.isEmpty) {
      return const Center(
        child: Text('Inicia la conversaci\u00f3n con tu m\u00e9dico.'),
      );
    }

    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(12),
      itemCount: _mensajes.length + (_hayMas ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _mensajes.length) {
          return TextButton(
            onPressed: _ocupado ? null : () => _cargar(anteriores: true),
            child: const Text('Cargar mensajes anteriores'),
          );
        }

        return _burbuja(_mensajes[index]);
      },
    );
  }

  Widget _editor() {
    final pendiente = _pendienteId != null;

    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (pendiente)
                ListTile(
                  leading: const Icon(Icons.info_outline, color: Colors.orange),
                  title: const Text(
                    'Env\u00edo pendiente de confirmaci\u00f3n',
                  ),
                  subtitle: const Text(
                    'El reintento conserva el identificador original.',
                  ),
                  trailing: IconButton(
                    tooltip: 'Descartar reintento',
                    onPressed: _ocupado ? null : _descartarPendiente,
                    icon: const Icon(Icons.close),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _texto,
                      enabled: _autorizada && !_enviando && !pendiente,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: MensajesService.maximoContenido,
                      decoration: InputDecoration(
                        hintText: 'Escribe un mensaje',
                        counterText: '',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: pendiente ? 'Reintentar' : 'Enviar',
                    onPressed: _ocupado || !_autorizada ? null : _enviar,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.teal,
                      foregroundColor: Colors.white,
                    ),
                    icon: Icon(pendiente ? Icons.refresh : Icons.send),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _temporizador?.cancel();
    _suscripcion?.cancel();
    _texto.dispose();
    _mensajes = [];
    _pendienteTexto = null;
    _pendienteId = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_enviando && _pendienteId == null,
      child: Scaffold(
        backgroundColor: Colors.teal.shade50,
        appBar: AppBar(
          title: Text(
            _sesionValida ? widget.conversacion.nombreCompleto : 'Mensajes',
          ),
          backgroundColor: Colors.teal,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              tooltip: 'Actualizar conversaci\u00f3n',
              onPressed: _ocupado || !_sesionValida ? null : () => _cargar(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: !_sesionValida
            ? const Center(child: Text('Inicia sesi\u00f3n nuevamente.'))
            : Column(
                children: [
                  if (_ocupado) const LinearProgressIndicator(),
                  Container(
                    width: double.infinity,
                    color: Colors.teal.shade100,
                    padding: const EdgeInsets.all(8),
                    child: const Text(
                      'Este chat no es un servicio de emergencias.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  Expanded(child: _historial()),
                  if (_autorizada || _pendienteId != null) _editor(),
                ],
              ),
      ),
    );
  }
}
