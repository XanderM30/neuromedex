import '../widgets/ruta_privada.dart';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'sala_videollamada_screen.dart';
import '../theme/neuromedx_theme.dart';

import '../models/videollamada.dart';
import '../services/videollamadas_service.dart';

class VideollamadasScreen extends StatefulWidget {
  const VideollamadasScreen({super.key});

  @override
  State<VideollamadasScreen> createState() => _VideollamadasScreenState();
}

class _VideollamadasScreenState extends State<VideollamadasScreen>
    with WidgetsBindingObserver {
  final _servicio = VideollamadasService();

  String? _uid;
  String? _usuarioId;

  String? _llamadaPreparadaId;
  int? _generacionPreparada;
  String? _error;

  bool _cargando = true;
  bool _consultando = false;
  bool _operando = false;
  bool _sesionInvalida = false;
  bool _visible = true;
  bool _cargandoHistorial = false;

  int _generacion = 0;
  int _generacionHistorial = 0;
  int _paginaHistorial = 0;

  bool _hayMasHistorial = false;

  Timer? _temporizador;
  StreamSubscription<User?>? _suscripcion;

  List<ContactoVideollamada> _contactos = [];
  List<VideollamadaActiva> _activas = [];
  List<Videollamada> _historial = [];

  ContactoVideollamada? _contactoHistorial;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    unawaited(_inicializar());
  }

  bool _vigente(int generacion) {
    return mounted && !_sesionInvalida && _visible && generacion == _generacion;
  }

  Future<void> _inicializar() async {
    try {
      final uid = _servicio.obtenerUid();

      _uid = uid;

      _suscripcion = FirebaseAuth.instance.userChanges().listen(
        (usuario) {
          if (usuario == null || usuario.uid != uid || !usuario.emailVerified) {
            _invalidarSesion();
          }
        },
        onError: (Object error) {
          _invalidarSesion();
        },
      );

      await _actualizar();

      if (!mounted || _sesionInvalida) return;

      _temporizador = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!mounted || !_visible || _sesionInvalida || _operando) {
          return;
        }

        if (ModalRoute.of(context)?.isCurrent != true) {
          return;
        }

        unawaited(_actualizar());
      });
    } catch (_) {
      _invalidarSesion();
    }
  }

  void _invalidarSesion() {
    if (!mounted || _sesionInvalida) return;

    _temporizador?.cancel();

    _generacion++;
    _generacionHistorial++;

    setState(() {
      _sesionInvalida = true;
      _llamadaPreparadaId = null;
      _generacionPreparada = null;
      _cargando = false;
      _contactos = [];
      _activas = [];
      _historial = [];
      _contactoHistorial = null;
      _usuarioId = null;
      _error = 'Tu sesión ya no es válida.';
    });
  }

  Future<void> _actualizar() async {
    if (_consultando ||
        _operando ||
        _sesionInvalida ||
        !_visible ||
        _uid == null) {
      return;
    }

    _consultando = true;

    final generacion = _generacion;
    final uid = _uid!;

    try {
      _servicio.verificarSesion(uid);

      final usuarioId =
          _usuarioId ?? await _servicio.obtenerUsuarioId(uidEsperado: uid);

      if (!_vigente(generacion)) return;

      final contactos = await _servicio.obtenerContactos(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
      );

      if (!_vigente(generacion)) return;

      final activas = await _servicio.obtenerActivas(
        uidEsperado: uid,
        usuarioIdEsperado: usuarioId,
      );

      if (!_vigente(generacion)) return;

      _servicio.verificarSesion(uid);

      setState(() {
        _usuarioId = usuarioId;
        _contactos = contactos.contactos;
        _activas = activas.videollamadas;

        if (!_activas.any(
          (activa) => activa.llamada.id == _llamadaPreparadaId,
        )) {
          _llamadaPreparadaId = null;
          _generacionPreparada = null;
        }
        _error = null;
        _cargando = false;

        final seleccionado = _contactoHistorial;

        if (seleccionado != null &&
            !_contactos.any(
              (contacto) => contacto.relacionId == seleccionado.relacionId,
            )) {
          _generacionHistorial++;
          _contactoHistorial = null;
          _historial = [];
          _hayMasHistorial = false;
          _cargandoHistorial = false;
        }
      });
    } catch (_) {
      if (!_vigente(generacion)) return;

      _generacionHistorial++;

      setState(() {
        _contactos = [];
        _activas = [];
        _historial = [];
        _contactoHistorial = null;
        _cargandoHistorial = false;
        _hayMasHistorial = false;
        _cargando = false;
        _error = 'No fue posible consultar las videollamadas.';
      });
    } finally {
      _consultando = false;
    }
  }

  Future<void> _consultarHistorial(
    ContactoVideollamada contacto, {
    bool reiniciar = true,
  }) async {
    if (_sesionInvalida || !_visible || _usuarioId == null || _uid == null) {
      return;
    }

    if (!reiniciar && (_cargandoHistorial || !_hayMasHistorial)) {
      return;
    }

    final generacion = _generacion;
    final generacionHistorial = ++_generacionHistorial;

    final pagina = reiniciar ? 1 : _paginaHistorial + 1;

    setState(() {
      _contactoHistorial = contacto;
      _cargandoHistorial = true;

      if (reiniciar) {
        _historial = [];
        _paginaHistorial = 0;
        _hayMasHistorial = false;
      }
    });

    try {
      final resultado = await _servicio.obtenerHistorial(
        uidEsperado: _uid!,
        usuarioIdEsperado: _usuarioId!,
        contacto: contacto,
        pagina: pagina,
        porPagina: 20,
      );

      if (!_vigente(generacion) ||
          generacionHistorial != _generacionHistorial) {
        return;
      }

      setState(() {
        final registros = <String, Videollamada>{
          for (final llamada in _historial) llamada.id: llamada,
          for (final llamada in resultado.videollamadas) llamada.id: llamada,
        };

        _historial = registros.values.toList();

        _paginaHistorial = resultado.pagina;
        _hayMasHistorial = resultado.hayMas;
      });
    } catch (_) {
      if (!_vigente(generacion) ||
          generacionHistorial != _generacionHistorial) {
        return;
      }

      setState(() {
        _historial = [];
        _hayMasHistorial = false;
        _contactoHistorial = null;
      });

      _mostrarMensaje('No fue posible consultar el historial.');
    } finally {
      if (_vigente(generacion) && generacionHistorial == _generacionHistorial) {
        setState(() {
          _cargandoHistorial = false;
        });
      }
    }
  }

  void _mostrarMensaje(String mensaje) {
    if (!mounted || !_visible || _sesionInvalida) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<bool> _confirmar({
    required String titulo,
    required String mensaje,
    required String accion,
  }) async {
    final resultado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titulo),
        content: Text(mensaje),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(accion),
          ),
        ],
      ),
    );

    return resultado == true;
  }

  bool _puedeOperar(int generacion) {
    return _vigente(generacion) &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true;
  }

  bool _puedeEntrar(Videollamada llamada) {
    return llamada.enCurso &&
        llamada.id == _llamadaPreparadaId &&
        _generacionPreparada == _generacion &&
        !_sesionInvalida &&
        _visible;
  }

  Future<bool> _solicitarPermisos(int generacion) async {
    if (!_puedeOperar(generacion)) return false;

    final permisos = await [Permission.camera, Permission.microphone].request();

    if (!_puedeOperar(generacion)) return false;

    final concedidos =
        permisos[Permission.camera]?.isGranted == true &&
        permisos[Permission.microphone]?.isGranted == true;

    if (!concedidos) {
      _mostrarMensaje(
        'Debes autorizar la cámara y el micrófono '
        'desde los permisos de la aplicación.',
      );
    }

    return concedidos;
  }

  Future<void> _abrirSala(
    ContactoVideollamada contacto,
    Videollamada llamada,
    int generacion,
  ) async {
    if (!_puedeOperar(generacion) || !_puedeEntrar(llamada)) {
      return;
    }

    final uid = _uid!;
    final usuarioId = _usuarioId!;

    _servicio.verificarSesion(uid);

    final actual = await _servicio.consultar(
      uidEsperado: uid,
      usuarioIdEsperado: usuarioId,
      contacto: contacto,
      videollamadaId: llamada.id,
    );

    if (!_puedeOperar(generacion)) return;

    if (!_puedeEntrar(actual)) {
      _mostrarMensaje('La videollamada ya no está disponible.');
      return;
    }

    _servicio.verificarSesion(uid);

    setState(() {
      _llamadaPreparadaId = null;
      _generacionPreparada = null;
    });

    if (!mounted) return;

    await Navigator.of(context).push<void>(
      RutaPrivada<void>(
        uidEsperado: uid,
        builder: (_) => SalaVideollamadaScreen(
          uid: uid,
          usuarioId: usuarioId,
          contacto: contacto,
          llamada: actual,
          servidoresIce: const <Map<String, dynamic>>[],
        ),
      ),
    );
  }

  Future<void> _entrarLlamada(VideollamadaActiva activa) async {
    if (_operando || _consultando || !_puedeEntrar(activa.llamada)) {
      return;
    }

    final generacion = _generacion;

    setState(() => _operando = true);

    try {
      if (!await _solicitarPermisos(generacion)) return;

      if (!_puedeOperar(generacion)) return;

      await _abrirSala(activa.contacto, activa.llamada, generacion);
    } catch (_) {
      _mostrarMensaje('No fue posible abrir la sala audiovisual.');
    } finally {
      if (mounted) {
        setState(() => _operando = false);

        if (_visible && !_sesionInvalida) {
          await _actualizar();
        }
      }
    }
  }

  Future<void> _iniciarLlamada(ContactoVideollamada contacto) async {
    if (_operando ||
        _consultando ||
        _sesionInvalida ||
        !_visible ||
        _usuarioId == null ||
        _uid == null ||
        _activas.isNotEmpty) {
      return;
    }

    final generacion = _generacion;

    setState(() => _operando = true);

    try {
      final confirmado = await _confirmar(
        titulo: 'Iniciar videollamada',
        mensaje:
            'Se enviará una solicitud al médico seleccionado. '
            'Necesitarás acceso a la cámara y al micrófono.',
        accion: 'Iniciar',
      );

      if (!confirmado || !_puedeOperar(generacion)) return;

      if (!await _solicitarPermisos(generacion)) return;

      if (!_puedeOperar(generacion)) return;

      _servicio.verificarSesion(_uid!);

      final llamada = await _servicio.iniciar(
        uidEsperado: _uid!,
        usuarioIdEsperado: _usuarioId!,
        contacto: contacto,
      );

      if (!_puedeOperar(generacion)) return;

      setState(() {
        _llamadaPreparadaId = llamada.id;
        _generacionPreparada = generacion;
      });

      _mostrarMensaje('Solicitud enviada. Esperando respuesta.');
    } catch (_) {
      if (_vigente(generacion)) {
        _mostrarMensaje(
          'No se pudo confirmar el inicio. '
          'Consulta las llamadas activas.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _operando = false);

        if (_visible && !_sesionInvalida) {
          await _actualizar();
        }
      }
    }
  }

  Future<void> _cambiarEstado(
    VideollamadaActiva activa,
    AccionVideollamada accion,
  ) async {
    if (_operando ||
        _consultando ||
        _sesionInvalida ||
        !_visible ||
        _usuarioId == null ||
        _uid == null) {
      return;
    }

    final aceptar = accion == AccionVideollamada.aceptar;

    if (aceptar &&
        _activas.any((otra) => otra.llamada.id != activa.llamada.id)) {
      _mostrarMensaje('Finaliza las demás llamadas antes de aceptar.');
      return;
    }

    final generacion = _generacion;

    setState(() => _operando = true);

    try {
      final confirmado = await _confirmar(
        titulo: aceptar ? 'Aceptar videollamada' : 'Confirmar acción',
        mensaje: aceptar
            ? 'Se abrirá la sala audiovisual con el médico.'
            : 'Se actualizará el estado de la videollamada.',
        accion: aceptar ? 'Aceptar' : 'Confirmar',
      );

      if (!confirmado || !_puedeOperar(generacion)) return;

      if (aceptar) {
        if (!await _solicitarPermisos(generacion)) return;
      }

      if (!_puedeOperar(generacion)) return;

      _servicio.verificarSesion(_uid!);

      final actual = await _servicio.cambiarEstado(
        uidEsperado: _uid!,
        usuarioIdEsperado: _usuarioId!,
        contacto: activa.contacto,
        llamada: activa.llamada,
        accion: accion,
      );

      if (!_puedeOperar(generacion)) return;

      if (aceptar && actual.enCurso) {
        setState(() {
          _llamadaPreparadaId = actual.id;
          _generacionPreparada = generacion;
        });

        await _abrirSala(activa.contacto, actual, generacion);
      } else if (_llamadaPreparadaId == actual.id) {
        setState(() {
          _llamadaPreparadaId = null;
          _generacionPreparada = null;
        });
      }
    } catch (_) {
      if (_vigente(generacion)) {
        _mostrarMensaje(
          'No se pudo confirmar la operación. '
          'Consulta el estado de las llamadas activas.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _operando = false);

        if (_visible && !_sesionInvalida) {
          await _actualizar();
        }
      }
    }
  }

  String _fechaVisible(DateTime fecha) {
    final local = fecha.toLocal();

    String dos(int valor) => valor.toString().padLeft(2, '0');

    return '${dos(local.day)}/${dos(local.month)}/'
        '${local.year} '
        '${dos(local.hour)}:${dos(local.minute)}';
  }

  Widget _titulo(String texto) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(
        texto,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: NeuroMedXColors.primary800,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _tarjetaActiva(VideollamadaActiva activa) {
    final llamada = activa.llamada;

    final pendiente = llamada.estado == EstadoVideollamada.pendiente;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                activa.entrante ? Icons.call_received : Icons.call_made,
                color: NeuroMedXColors.primary700,
              ),
              title: Text(
                activa.contacto.nombreCompleto,
                style: const TextStyle(
                  color: NeuroMedXColors.primary800,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                '${activa.entrante ? "Entrante" : "Saliente"}'
                ' - ${llamada.estado.etiqueta}',
              ),
            ),
            if (pendiente && activa.entrante) ...[
              const Text('El médico solicita una consulta audiovisual.'),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _operando || _consultando
                      ? null
                      : () =>
                            _cambiarEstado(activa, AccionVideollamada.aceptar),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Aceptar'),
                ),
              ),
            ],
            if (pendiente && !activa.entrante)
              const Text('Esperando la respuesta del médico.'),
            if (_puedeEntrar(llamada)) ...[
              const Text('La videollamada ha sido aceptada.'),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _operando || _consultando
                      ? null
                      : () => _entrarLlamada(activa),
                  icon: const Icon(Icons.video_call_outlined),
                  label: const Text('Entrar a la sala'),
                ),
              ),
            ] else if (llamada.enCurso)
              const Text(
                'Esta sesión no puede reabrirse. '
                'Puedes finalizarla e iniciar una nueva.',
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: NeuroMedXColors.error,
                ),
                onPressed: _operando
                    ? null
                    : () => _cambiarEstado(
                        activa,
                        pendiente
                            ? activa.entrante
                                  ? AccionVideollamada.rechazar
                                  : AccionVideollamada.cancelar
                            : AccionVideollamada.finalizar,
                      ),
                child: Text(
                  pendiente
                      ? activa.entrante
                            ? 'Rechazar'
                            : 'Cancelar'
                      : 'Finalizar',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tarjetaContacto(ContactoVideollamada contacto) {
    final tieneLlamada = _activas.isNotEmpty;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: NeuroMedXColors.background,
              foregroundColor: NeuroMedXColors.primary700,
              child: Icon(Icons.medical_services_outlined),
            ),
            title: Text(
              contacto.nombreCompleto,
              style: const TextStyle(
                color: NeuroMedXColors.primary800,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: const Text('Contacto médico autorizado'),
            trailing: IconButton(
              tooltip: 'Iniciar videollamada',
              color: NeuroMedXColors.primary700,
              icon: const Icon(Icons.video_call_outlined),
              onPressed: _operando || _consultando || tieneLlamada
                  ? null
                  : () => _iniciarLlamada(contacto),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _consultarHistorial(contacto),
              icon: const Icon(
                Icons.history,
                color: NeuroMedXColors.primary700,
              ),
              label: const Text('Ver historial'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaHistorial(Videollamada llamada) {
    return Card(
      child: ListTile(
        leading: Icon(
          llamada.esIniciador(_usuarioId!)
              ? Icons.call_made
              : Icons.call_received,
          color: NeuroMedXColors.primary700,
        ),
        title: Text(llamada.estado.etiqueta),
        subtitle: Text(_fechaVisible(llamada.fechaInicio)),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || _sesionInvalida) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _generacion++;
      _generacionHistorial++;

      setState(() {
        _visible = false;
        _llamadaPreparadaId = null;
        _generacionPreparada = null;
        _contactos = [];
        _activas = [];
        _historial = [];
        _contactoHistorial = null;
        _cargandoHistorial = false;
        _hayMasHistorial = false;
        _cargando = true;
      });
    } else if (state == AppLifecycleState.resumed) {
      setState(() => _visible = true);

      unawaited(_actualizar());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NeuroMedXColors.background,
      appBar: AppBar(
        backgroundColor: NeuroMedXColors.primary,
        foregroundColor: Colors.white,
        title: const Text('Videollamadas'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _sesionInvalida || _operando
                ? null
                : () => _actualizar(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _construirContenido(),
    );
  }

  Widget _construirContenido() {
    if (_sesionInvalida) {
      return const Center(child: Text('Tu sesión ya no es válida.'));
    }

    if (_cargando || !_visible) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 48,
                color: NeuroMedXColors.error,
              ),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _actualizar(),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: NeuroMedXColors.primary700,
      backgroundColor: Colors.white,
      onRefresh: _actualizar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_operando) const LinearProgressIndicator(),
          _titulo('Llamadas activas'),
          if (_activas.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(
                  Icons.videocam_off_outlined,
                  color: NeuroMedXColors.primary,
                ),
                title: Text('No hay llamadas activas'),
              ),
            ),
          ..._activas.map(_tarjetaActiva),
          _titulo('Médicos autorizados'),
          if (_contactos.isEmpty)
            const Card(
              child: ListTile(
                leading: Icon(
                  Icons.people_outline,
                  color: NeuroMedXColors.primary,
                ),
                title: Text('No hay contactos autorizados'),
                subtitle: Text('Verifica tus permisos de comunicación.'),
              ),
            ),
          ..._contactos.map(_tarjetaContacto),
          if (_contactoHistorial != null) ...[
            _titulo('Historial de videollamadas'),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_contactoHistorial!.nombreCompleto),
              trailing: IconButton(
                tooltip: 'Cerrar historial',
                icon: const Icon(Icons.close),
                onPressed: () {
                  _generacionHistorial++;

                  setState(() {
                    _contactoHistorial = null;
                    _historial = [];
                    _hayMasHistorial = false;
                    _cargandoHistorial = false;
                  });
                },
              ),
            ),
            if (_historial.isEmpty && !_cargandoHistorial)
              const Text('No hay llamadas registradas.'),
            ..._historial.map(_tarjetaHistorial),
            if (_cargandoHistorial)
              const Center(child: CircularProgressIndicator()),
            if (_hayMasHistorial && !_cargandoHistorial)
              OutlinedButton(
                onPressed: () =>
                    _consultarHistorial(_contactoHistorial!, reiniciar: false),
                child: const Text('Cargar más'),
              ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _generacion++;
    _generacionHistorial++;

    _temporizador?.cancel();

    unawaited(_suscripcion?.cancel());

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }
}
