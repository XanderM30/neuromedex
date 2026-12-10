import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/notificacion.dart';
import '../services/notificaciones_service.dart';
import '../services/sesion_paciente_service.dart';

class NotificacionesScreen extends StatefulWidget {
  const NotificacionesScreen({super.key});

  @override
  State<NotificacionesScreen> createState() => _NotificacionesScreenState();
}

class _NotificacionesScreenState extends State<NotificacionesScreen>
    with WidgetsBindingObserver {
  final _servicio = NotificacionesService();
  final _sesion = SesionPacienteService();

  StreamSubscription<User?>? _suscripcion;
  Timer? _temporizador;

  String? _uid;
  String? _usuarioId;
  String? _error;

  List<Notificacion> _notificaciones = [];

  int _pagina = 0;
  int _noLeidas = 0;

  bool _hayMas = false;
  bool _soloNoLeidas = false;
  bool _ocupado = false;
  bool _primeraCarga = true;
  bool _invalidada = false;
  bool _activa = true;

  bool get _sesionValida =>
      !_invalidada &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  bool get _visible =>
      mounted && _activa && ModalRoute.of(context)?.isCurrent == true;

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

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _cargar();
        }
      });

      _temporizador = Timer.periodic(const Duration(seconds: 30), (_) {
        if (_visible && _pagina <= 1) {
          _cargar();
        }
      });
    } catch (_) {
      _invalidada = true;
      _primeraCarga = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _activa = state == AppLifecycleState.resumed;

    if (!_activa && mounted) {
      setState(() {
        _notificaciones = [];
        _pagina = 0;
        _hayMas = false;
        _noLeidas = 0;
      });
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
      _notificaciones = [];
      _usuarioId = null;
      _noLeidas = 0;
      _pagina = 0;
      _hayMas = false;
      _primeraCarga = false;
      _error = null;
    });
  }

  Future<void> _cargar({bool siguientes = false}) async {
    if (!_visible || !_sesionValida || _ocupado) return;

    if (siguientes && !_hayMas) return;

    setState(() => _ocupado = true);

    try {
      final usuarioId =
          _usuarioId ?? await _servicio.obtenerUsuarioId(uidEsperado: _uid!);

      if (!_visible || !_sesionValida) return;

      final resultado = await _servicio.listar(
        uidEsperado: _uid!,
        usuarioIdEsperado: usuarioId,
        pagina: siguientes ? _pagina + 1 : 1,
        soloNoLeidas: _soloNoLeidas,
      );

      if (!_visible || !_sesionValida) return;

      setState(() {
        _usuarioId = usuarioId;

        final mapa = <String, Notificacion>{
          if (siguientes)
            for (final n in _notificaciones) n.id: n,
          for (final n in resultado.notificaciones) n.id: n,
        };

        _notificaciones = mapa.values.toList()
          ..sort((a, b) {
            final fecha = b.fechaCreacion.compareTo(a.fechaCreacion);

            return fecha != 0 ? fecha : b.id.compareTo(a.id);
          });

        _pagina = resultado.pagina;
        _hayMas = resultado.hayMas;
        _noLeidas = resultado.noLeidas;
        _error = null;
      });
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _notificaciones = [];
        _pagina = 0;
        _hayMas = false;
        _noLeidas = 0;
        _error = 'No fue posible consultar las notificaciones.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _primeraCarga = false;
        });
      }
    }
  }

  Future<void> _cambiarFiltro(bool valor) async {
    if (_ocupado || !_sesionValida) return;

    setState(() {
      _soloNoLeidas = valor;
      _notificaciones = [];
      _pagina = 0;
      _hayMas = false;
      _error = null;
    });

    await _cargar();
  }

  Future<bool> _marcarLeida(Notificacion n) async {
    if (!_visible || !_sesionValida || _ocupado || _usuarioId == null) {
      return false;
    }

    if (n.leida) return true;

    setState(() => _ocupado = true);

    try {
      final resultado = await _servicio.marcarLeida(
        uidEsperado: _uid!,
        usuarioIdEsperado: _usuarioId!,
        notificacion: n,
      );

      if (!_visible || !_sesionValida) return false;

      setState(() {
        _notificaciones = _notificaciones
            .map((item) {
              return item.id == n.id ? item.marcarLeida() : item;
            })
            .where((item) {
              return !_soloNoLeidas || !item.leida;
            })
            .toList();

        if (resultado.actualizada && _noLeidas > 0) {
          _noLeidas--;
        }
      });

      return true;
    } catch (_) {
      if (mounted && _sesionValida) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No fue posible confirmar la lectura.')),
        );
      }

      return false;
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _marcarTodas() async {
    if (!_visible ||
        !_sesionValida ||
        _ocupado ||
        _usuarioId == null ||
        _noLeidas == 0) {
      return;
    }

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Marcar todas como le\u00eddas'),
        content: const Text(
          'Se marcar\u00e1n como le\u00eddas todas las '
          'notificaciones de tu cuenta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (!_visible || !_sesionValida || _ocupado || confirmado != true) {
      return;
    }

    setState(() => _ocupado = true);

    try {
      await _servicio.marcarTodasLeidas(
        uidEsperado: _uid!,
        usuarioIdEsperado: _usuarioId!,
      );

      if (!_visible || !_sesionValida) return;

      setState(() {
        _notificaciones = [];
        _pagina = 0;
        _hayMas = false;
        _noLeidas = 0;
      });
    } catch (_) {
      if (mounted && _sesionValida) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No fue posible confirmar la operaci\u00f3n.'),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }

    if (_visible && _sesionValida) {
      await _cargar();
    }
  }

  String? _rutaEvento(Notificacion n) {
    switch (n.tipo) {
      case 'videollamada':
        return '/videollamadas';

      case 'reporte_generado':
        return '/reportes';

      case 'mensaje_nuevo':
        return '/mensajes';

      case 'solicitud_medico':
      case 'solicitud_aceptada':
      case 'solicitud_rechazada':
      case 'consentimiento_revocado':
        return '/mis-medicos';

      default:
        return null;
    }
  }

  IconData _icono(String tipo) {
    switch (tipo) {
      case 'mensaje_nuevo':
        return Icons.chat_bubble_outline;

      case 'solicitud_medico':
        return Icons.person_add_outlined;

      case 'solicitud_aceptada':
        return Icons.verified_user_outlined;

      case 'solicitud_rechazada':
        return Icons.person_off_outlined;

      case 'consentimiento_revocado':
        return Icons.lock_outline;

      case 'videollamada':
        return Icons.video_call_outlined;

      case 'nueva_medicion':
        return Icons.monitor_heart_outlined;

      case 'alerta_salud':
        return Icons.warning_amber_rounded;

      case 'reporte_generado':
        return Icons.description_outlined;

      case 'resultado_ia':
        return Icons.psychology_outlined;

      case 'dispositivo':
        return Icons.watch_outlined;

      default:
        return Icons.notifications_outlined;
    }
  }

  String _fecha(DateTime fecha) {
    final local = fecha.toLocal();

    String dos(int valor) => valor.toString().padLeft(2, '0');

    return '${dos(local.day)}/${dos(local.month)}/'
        '${local.year} '
        '${dos(local.hour)}:${dos(local.minute)}';
  }

  Future<void> _abrir(Notificacion n) async {
    if (!_visible || !_sesionValida || _ocupado) return;

    final leida = await _marcarLeida(n);

    if (!_visible || !_sesionValida) return;

    if (!leida) {
      await _cargar();
      return;
    }

    final ruta = _rutaEvento(n);

    if (!mounted) return;

    final abrirModulo = await showDialog<bool>(
      context: context,
      builder: (context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.userChanges(),
        initialData: FirebaseAuth.instance.currentUser,
        builder: (context, snapshot) {
          final valida =
              _sesionValida &&
              snapshot.data?.uid == _uid &&
              snapshot.data?.emailVerified == true;

          if (!valida) {
            return AlertDialog(
              title: const Text('Sesi\u00f3n finalizada'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cerrar'),
                ),
              ],
            );
          }

          return AlertDialog(
            icon: Icon(
              _icono(n.tipo),
              color: n.esAlerta ? Colors.red : Colors.teal,
            ),
            title: Text(n.titulo),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(n.mensaje),
                  const SizedBox(height: 12),
                  Text(
                    _fecha(n.fechaCreacion),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  if (n.esAlerta) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Este sistema no sustituye la '
                      'atenci\u00f3n m\u00e9dica de emergencia.',
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cerrar'),
              ),
              if (ruta != null)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Abrir m\u00f3dulo'),
                ),
            ],
          );
        },
      ),
    );

    if (!_visible || !_sesionValida) return;

    if (abrirModulo == true && ruta != null) {
      if (!mounted) return;
      await Navigator.of(context).pushNamed(ruta);
    }

    if (_visible && _sesionValida) {
      await _cargar();
    }
  }

  Widget _tarjeta(Notificacion n) {
    final color = n.esAlerta ? Colors.red : Colors.teal;

    return Card(
      color: n.leida ? Colors.white : Colors.teal.shade50,
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          foregroundColor: color,
          child: Icon(_icono(n.tipo)),
        ),
        title: Text(
          n.titulo,
          style: TextStyle(
            fontWeight: n.leida ? FontWeight.normal : FontWeight.bold,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 5),
            Text(n.mensaje, maxLines: 3, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 8),
            Text(_fecha(n.fechaCreacion), style: const TextStyle(fontSize: 11)),
          ],
        ),
        trailing: n.leida
            ? const Icon(Icons.done_all, size: 18, color: Colors.grey)
            : const Icon(Icons.circle, size: 10, color: Colors.teal),
        onTap: _ocupado ? null : () => _abrir(n),
      ),
    );
  }

  Widget _listado() {
    if (_primeraCarga) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: () => _cargar(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: _ocupado ? null : () => _cargar(),
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            )
          else if (_notificaciones.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(
                    Icons.notifications_none,
                    size: 64,
                    color: Colors.teal,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _soloNoLeidas
                        ? 'No tienes notificaciones sin leer.'
                        : 'No tienes notificaciones.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else ...[
            for (final n in _notificaciones) _tarjeta(n),
            if (_hayMas)
              TextButton(
                onPressed: _ocupado ? null : () => _cargar(siguientes: true),
                child: const Text('Cargar anteriores'),
              ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _temporizador?.cancel();
    _suscripcion?.cancel();
    _notificaciones = [];
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: const Text('Notificaciones'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _ocupado || !_sesionValida ? null : () => _cargar(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Marcar todas como le\u00eddas',
            onPressed: _ocupado || !_sesionValida || _noLeidas == 0
                ? null
                : _marcarTodas,
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: !_sesionValida
          ? const Center(child: Text('Inicia sesi\u00f3n nuevamente.'))
          : Column(
              children: [
                if (_ocupado) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Todas'),
                        selected: !_soloNoLeidas,
                        onSelected: _ocupado
                            ? null
                            : (_) => _cambiarFiltro(false),
                      ),
                      ChoiceChip(
                        label: Text('Sin leer ($_noLeidas)'),
                        selected: _soloNoLeidas,
                        onSelected: _ocupado
                            ? null
                            : (_) => _cambiarFiltro(true),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _listado()),
              ],
            ),
    );
  }
}
