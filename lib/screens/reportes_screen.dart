import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/reporte_medico.dart';
import '../services/reportes_service.dart';
import '../services/sesion_paciente_service.dart';

class ReportesScreen extends StatefulWidget {
  const ReportesScreen({super.key});

  @override
  State<ReportesScreen> createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen>
    with WidgetsBindingObserver {
  final _servicio = ReportesService();
  final _sesion = SesionPacienteService();

  final _reportes = <ReporteMedico>[];

  StreamSubscription<User?>? _suscripcion;

  String? _uid;
  String? _pacienteId;
  String? _error;

  int _pagina = 0;
  int _total = 0;
  int _generacion = 0;

  bool _hayMas = false;
  bool _ocupado = false;
  bool _invalidada = false;
  bool _visible = true;

  Uint8List? _pdf;
  ReporteMedico? _reporteAbierto;

  bool get _sesionValida =>
      !_invalidada &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  bool get _puedeOperar => mounted && _visible && _sesionValida;

  bool _vigente(int generacion) => _puedeOperar && generacion == _generacion;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    try {
      _uid = _sesion.obtenerUid();
    } catch (_) {
      _invalidada = true;
      return;
    }

    _suscripcion = FirebaseAuth.instance.userChanges().listen(
      (usuario) {
        if (usuario?.uid != _uid || usuario?.emailVerified != true) {
          _invalidar();
        }
      },
      onError: (Object error) {
        _invalidar();
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_puedeOperar) {
        unawaited(_cargar());
      }
    });
  }

  void _limpiarDatos() {
    _reportes.clear();
    _pdf = null;
    _reporteAbierto = null;
    _pagina = 0;
    _total = 0;
    _hayMas = false;
    _ocupado = false;
    _error = null;
  }

  void _invalidar() {
    if (!mounted || _invalidada) return;

    setState(() {
      _generacion++;
      _invalidada = true;
      _pacienteId = null;
      _limpiarDatos();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;

    if (state == AppLifecycleState.resumed) {
      if (!_sesionValida) {
        _invalidar();
        return;
      }

      if (!_visible) {
        setState(() => _visible = true);
        unawaited(_cargar());
      }

      return;
    }

    if (_visible) {
      setState(() {
        _visible = false;
        _generacion++;
        _limpiarDatos();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generacion++;
    _suscripcion?.cancel();
    _limpiarDatos();
    super.dispose();
  }

  void _mensaje(String mensaje) {
    if (!_puedeOperar) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _cargar({bool siguiente = false}) async {
    if (!_puedeOperar || _ocupado) return;

    if (siguiente && !_hayMas) return;

    final generacion = ++_generacion;
    final paginaSolicitada = siguiente ? _pagina + 1 : 1;

    setState(() {
      _ocupado = true;
      _error = null;
    });

    try {
      final resultado = await _servicio.listar(
        uidEsperado: _uid!,
        pacienteIdEsperado: _pacienteId,
        pagina: paginaSolicitada,
      );

      if (!_vigente(generacion)) return;

      setState(() {
        _pacienteId = resultado.pacienteId;

        if (!siguiente) {
          _reportes.clear();
        }

        final existentes = _reportes.map((r) => r.id).toSet();

        for (final reporte in resultado.reportes) {
          if (existentes.add(reporte.id)) {
            _reportes.add(reporte);
          }
        }

        _reportes.sort((a, b) {
          final fecha = b.fechaGeneracion.compareTo(a.fechaGeneracion);

          return fecha != 0 ? fecha : b.id.compareTo(a.id);
        });

        _pagina = resultado.pagina;
        _total = resultado.total;
        _hayMas = resultado.hayMas;
      });
    } catch (_) {
      if (!_sesionValida) {
        _invalidar();
        return;
      }

      if (!_vigente(generacion)) return;

      setState(() {
        _error =
            'No fue posible consultar los reportes. '
            'Comprueba tu conexi\u00f3n y vuelve a intentarlo.';
      });
    } finally {
      if (_vigente(generacion)) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _abrirReporte(ReporteMedico reporte) async {
    if (!_puedeOperar ||
        _ocupado ||
        _pacienteId == null ||
        reporte.pacienteId != _pacienteId) {
      return;
    }

    final generacion = ++_generacion;

    setState(() => _ocupado = true);

    try {
      final bytes = await _servicio.descargar(
        uidEsperado: _uid!,
        pacienteIdEsperado: _pacienteId!,
        reporte: reporte,
      );

      if (!_vigente(generacion)) return;

      setState(() {
        _pdf = bytes;
        _reporteAbierto = reporte;
      });
    } catch (_) {
      if (!_sesionValida) {
        _invalidar();
        return;
      }

      if (_vigente(generacion)) {
        _mensaje('No fue posible descargar el reporte PDF.');
      }
    } finally {
      if (_vigente(generacion)) {
        setState(() => _ocupado = false);
      }
    }
  }

  void _cerrarPdf() {
    if (!mounted || _ocupado) return;

    setState(() {
      _generacion++;
      _pdf = null;
      _reporteAbierto = null;
    });
  }

  Future<void> _exportar() async {
    if (!_puedeOperar || _ocupado || _pdf == null || _reporteAbierto == null) {
      return;
    }

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.userChanges(),
        initialData: FirebaseAuth.instance.currentUser,
        builder: (context, snapshot) {
          final valida =
              _sesionValida &&
              _visible &&
              snapshot.data?.uid == _uid &&
              snapshot.data?.emailVerified == true;

          return AlertDialog(
            title: Text(
              valida ? 'Exportar reporte' : 'Sesi\u00f3n no disponible',
            ),
            content: Text(
              valida
                  ? 'Este PDF contiene informaci\u00f3n cl\u00ednica '
                        'confidencial. Comp\u00e1rtelo o gu\u00e1rdalo '
                        'solamente en destinos de confianza.'
                  : 'No es posible continuar con la exportaci\u00f3n.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              if (valida)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Continuar'),
                ),
            ],
          );
        },
      ),
    );

    if (confirmado != true ||
        !_puedeOperar ||
        _ocupado ||
        _pdf == null ||
        _reporteAbierto == null) {
      return;
    }

    final generacion = ++_generacion;
    final bytes = _pdf!;
    final reporte = _reporteAbierto!;

    setState(() => _ocupado = true);

    try {
      _sesion.verificarSesion(_uid!);

      await Printing.sharePdf(bytes: bytes, filename: reporte.nombreArchivo);
    } catch (_) {
      if (!_sesionValida) {
        _invalidar();
        return;
      }

      if (_vigente(generacion)) {
        _mensaje('No fue posible exportar el reporte.');
      }
    } finally {
      if (_vigente(generacion)) {
        setState(() => _ocupado = false);
      }
    }
  }

  String _fecha(DateTime fecha, {bool hora = false}) {
    final local = fecha.toLocal();

    String dos(int numero) => numero.toString().padLeft(2, '0');

    final dia = '${dos(local.day)}/${dos(local.month)}/${local.year}';

    if (!hora) return dia;

    return '$dia ${dos(local.hour)}:${dos(local.minute)}';
  }

  Widget _encabezado() {
    return Card(
      color: Colors.teal.shade50,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.folder_shared_outlined,
              color: Colors.teal,
              size: 38,
            ),
            const SizedBox(height: 12),
            const Text(
              'Mis reportes m\u00e9dicos',
              style: TextStyle(
                color: Colors.teal,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Consulta los reportes cl\u00ednicos generados '
              'por tus m\u00e9dicos.',
              style: TextStyle(color: Colors.black87),
            ),
            const SizedBox(height: 16),
            Text(
              '$_total reportes disponibles',
              style: const TextStyle(
                color: Colors.teal,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tarjeta(ReporteMedico reporte) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.picture_as_pdf_outlined,
                  size: 32,
                  color: Colors.teal,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reporte.titulo,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(_fecha(reporte.fechaGeneracion, hora: true)),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            const Text(
              'Periodo evaluado',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              '${_fecha(reporte.periodoDesde)} - '
              '${_fecha(reporte.periodoHasta)}',
            ),
            const SizedBox(height: 12),
            const Text(
              'Contenido del reporte',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: reporte.seccionesVisibles
                  .map(
                    (seccion) => Chip(
                      label: Text(
                        seccion,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            Text('Archivo PDF - ${reporte.tamanoVisible}'),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _ocupado ? null : () => _abrirReporte(reporte),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Ver reporte'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listado() {
    return RefreshIndicator(
      onRefresh: () => _cargar(),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _reportes.length + 2,
        itemBuilder: (context, indice) {
          if (indice == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _encabezado(),
            );
          }

          if (indice <= _reportes.length) {
            return _tarjeta(_reportes[indice - 1]);
          }

          return Column(
            children: [
              if (_ocupado)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      TextButton.icon(
                        onPressed: _ocupado ? null : () => _cargar(),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),

              if (!_ocupado && _error == null && _reportes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Column(
                    children: [
                      Icon(
                        Icons.description_outlined,
                        size: 58,
                        color: Colors.grey,
                      ),
                      SizedBox(height: 16),
                      Text(
                        'Todav\u00eda no tienes reportes m\u00e9dicos.',
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Cuando un m\u00e9dico genere un reporte, '
                        'aparecer\u00e1 en este historial.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),

              if (_hayMas && !_ocupado && _error == null)
                OutlinedButton.icon(
                  onPressed: () => _cargar(siguiente: true),
                  icon: const Icon(Icons.expand_more),
                  label: const Text('Cargar m\u00e1s reportes'),
                ),

              if (_reportes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('${_reportes.length} de $_total reportes'),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _visor() {
    return PdfPreview(
      key: ValueKey(_reporteAbierto!.id),
      build: (_) async {
        if (!_puedeOperar || _pdf == null) {
          throw StateError('Sesi\u00f3n no disponible.');
        }

        return _pdf!;
      },
      allowPrinting: false,
      allowSharing: false,
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
    );
  }

  Widget _contenido() {
    if (!_sesionValida) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 52),
              SizedBox(height: 16),
              Text(
                'Sesi\u00f3n no disponible',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 12),
              Text(
                'Regresa al perfil e inicia sesi\u00f3n nuevamente.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (!_visible) {
      return const Center(child: Icon(Icons.lock_outline, size: 48));
    }

    if (_pdf != null && _reporteAbierto != null) {
      return _visor();
    }

    return _listado();
  }

  @override
  Widget build(BuildContext context) {
    final viendoPdf =
        _sesionValida && _visible && _pdf != null && _reporteAbierto != null;

    return PopScope(
      canPop: !viendoPdf,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && viendoPdf) {
          _cerrarPdf();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            viendoPdf ? 'Reporte cl\u00ednico' : 'Historial de reportes',
          ),
          leading: viendoPdf
              ? IconButton(
                  onPressed: _ocupado ? null : _cerrarPdf,
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Volver al historial',
                )
              : null,
          actions: [
            if (viendoPdf)
              IconButton(
                onPressed: _ocupado ? null : _exportar,
                icon: const Icon(Icons.share_outlined),
                tooltip: 'Exportar PDF',
              )
            else if (_sesionValida && _visible)
              IconButton(
                onPressed: _ocupado ? null : () => _cargar(),
                icon: const Icon(Icons.refresh),
                tooltip: 'Actualizar reportes',
              ),
          ],
          bottom: _ocupado && _sesionValida && _visible
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(3),
                  child: LinearProgressIndicator(),
                )
              : null,
        ),
        body: _contenido(),
      ),
    );
  }
}
