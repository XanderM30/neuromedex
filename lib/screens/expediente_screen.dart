import '../widgets/ruta_privada.dart';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'documentos_medicos_screen.dart';

import '../models/expediente_clinico.dart';
import '../services/expediente_service.dart';
import '../services/sesion_paciente_service.dart';

class ExpedienteScreen extends StatefulWidget {
  const ExpedienteScreen({super.key});

  @override
  State<ExpedienteScreen> createState() => _ExpedienteScreenState();
}

class _ExpedienteScreenState extends State<ExpedienteScreen> {
  final _formulario = GlobalKey<FormState>();

  final _servicio = ExpedienteService();
  final _sesion = SesionPacienteService();

  final _alergias = TextEditingController();
  final _enfermedades = TextEditingController();
  final _antecedentes = TextEditingController();
  final _observaciones = TextEditingController();

  StreamSubscription<User?>? _suscripcion;

  ExpedienteClinico? _expediente;

  String? _uid;
  String? _tipoSangre;
  String? _error;

  bool _cargando = true;
  bool _guardando = false;
  bool _confirmando = false;
  bool _sesionInvalidada = false;

  @override
  void initState() {
    super.initState();

    try {
      _uid = _sesion.obtenerUid();

      _suscripcion = FirebaseAuth.instance.authStateChanges().listen((usuario) {
        if (usuario?.uid != _uid) {
          _invalidarSesion();
        }
      });

      _cargar();
    } catch (_) {
      _cargando = false;
      _sesionInvalidada = true;
    }
  }

  bool get _sesionValida =>
      !_sesionInvalidada &&
      _uid != null &&
      FirebaseAuth.instance.currentUser?.uid == _uid &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  bool get _ocupado => _cargando || _guardando || _confirmando;

  void _invalidarSesion() {
    if (!mounted || _sesionInvalidada) return;

    setState(() {
      _sesionInvalidada = true;
      _expediente = null;
      _tipoSangre = null;
      _alergias.clear();
      _enfermedades.clear();
      _antecedentes.clear();
      _observaciones.clear();
      _cargando = false;
      _guardando = false;
      _confirmando = false;
    });
  }

  @override
  void dispose() {
    _suscripcion?.cancel();

    _alergias.dispose();
    _enfermedades.dispose();
    _antecedentes.dispose();
    _observaciones.dispose();

    super.dispose();
  }

  DatosExpediente get _datosActuales => DatosExpediente(
    tipoSangre: _tipoSangre,
    alergias: _alergias.text,
    enfermedadesCronicas: _enfermedades.text,
    antecedentesFamiliares: _antecedentes.text,
    observaciones: _observaciones.text,
  );

  bool get _hayCambios {
    final expediente = _expediente;

    if (expediente == null) return false;

    try {
      final originales = expediente.datos.toJson();
      final actuales = _datosActuales.toJson();

      return originales.keys.any(
        (campo) => originales[campo] != actuales[campo],
      );
    } catch (_) {
      return true;
    }
  }

  void _aplicar(ExpedienteClinico expediente) {
    _expediente = expediente;

    final datos = expediente.datos;

    _tipoSangre = datos.tipoSangre;
    _alergias.text = datos.alergias ?? '';
    _enfermedades.text = datos.enfermedadesCronicas ?? '';
    _antecedentes.text = datos.antecedentesFamiliares ?? '';
    _observaciones.text = datos.observaciones ?? '';
  }

  Future<void> _cargar() async {
    if (!mounted || !_sesionValida) return;

    setState(() {
      _cargando = true;
      _error = null;
      _expediente = null;
    });

    try {
      final expediente = await _servicio.obtener(uidEsperado: _uid!);

      if (!mounted || !_sesionValida) return;

      setState(() => _aplicar(expediente));
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _error =
            'No fue posible recuperar tu expediente. '
            'Comprueba tu conexión e inténtalo nuevamente.';
      });
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  Future<bool> _confirmar({
    required String titulo,
    required String mensaje,
    required String accion,
  }) async {
    if (_confirmando) return false;

    setState(() => _confirmando = true);

    try {
      return await showDialog<bool>(
            context: context,
            builder: (contexto) => AlertDialog(
              title: Text(titulo),
              content: Text(mensaje),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(contexto, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(contexto, true),
                  child: Text(accion),
                ),
              ],
            ),
          ) ??
          false;
    } finally {
      if (mounted) {
        setState(() => _confirmando = false);
      }
    }
  }

  Future<void> _recargar() async {
    if (_ocupado || !_sesionValida) return;

    if (_hayCambios) {
      final confirmado = await _confirmar(
        titulo: 'Descartar cambios',
        mensaje: 'Los cambios no guardados se perderán.',
        accion: 'Descartar',
      );

      if (!confirmado || !mounted || !_sesionValida) return;
    }

    await _cargar();
  }

  Future<void> _guardar() async {
    if (_ocupado || !_sesionValida || _expediente == null) {
      return;
    }

    FocusScope.of(context).unfocus();

    if (!(_formulario.currentState?.validate() ?? false)) {
      return;
    }

    final datos = _datosActuales;
    final pacienteId = _expediente!.pacienteId;

    final confirmado = await _confirmar(
      titulo: 'Guardar expediente',
      mensaje:
          'Confirma que la información registrada es '
          'correcta según tu conocimiento. Los médicos '
          'con permisos vigentes podrán consultarla.',
      accion: 'Guardar',
    );

    if (!mounted || !confirmado || !_sesionValida) return;

    setState(() => _guardando = true);

    try {
      final expediente = await _servicio.guardar(
        uidEsperado: _uid!,
        pacienteIdEsperado: pacienteId,
        datos: datos,
      );

      if (!mounted || !_sesionValida) return;

      setState(() => _aplicar(expediente));

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expediente guardado correctamente.')),
      );
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo confirmar el guardado. '
            'Consulta nuevamente antes de repetirlo.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _guardando = false);
      }
    }
  }

  Widget _campo({
    required String titulo,
    required String ejemplo,
    required IconData icono,
    required TextEditingController controlador,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: TextFormField(
        controller: controlador,
        enabled: !_ocupado,
        minLines: 3,
        maxLines: 8,
        maxLength: DatosExpediente.longitudMaxima,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: titulo,
          hintText: ejemplo,
          alignLabelWithHint: true,
          prefixIcon: Icon(icono, color: Colors.teal),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        ),
        validator: (valor) {
          if ((valor ?? '').trim().runes.length >
              DatosExpediente.longitudMaxima) {
            return 'Máximo 5000 caracteres.';
          }

          return null;
        },
        onChanged: (_) => setState(() {}),
      ),
    );
  }

  String _formatearFecha(DateTime fecha) {
    final local = fecha.toLocal();

    String dos(int valor) => valor.toString().padLeft(2, '0');

    return '${dos(local.day)}/${dos(local.month)}/'
        '${local.year} ${dos(local.hour)}:'
        '${dos(local.minute)}';
  }

  Widget _contenido() {
    if (!_sesionValida) {
      return const Center(child: Text('Inicia sesión nuevamente.'));
    }

    if (_cargando) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null || _expediente == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.info_outline, size: 48),
              const SizedBox(height: 12),
              Text(
                _error ?? 'Expediente no disponible.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _cargar,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    final expediente = _expediente!;

    return Form(
      key: _formulario,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.assignment_ind_outlined,
                    size: 36,
                    color: Colors.teal,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    expediente.existe
                        ? 'Mi expediente clínico'
                        : 'Crea tu expediente clínico',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Registra únicamente información que '
                    'conozcas. Puedes dejar campos sin completar. '
                    'Esta información es proporcionada por ti '
                    'y no constituye una validación médica.',
                  ),
                  if (expediente.fechaActualizacion != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Última actualización: '
                      '${_formatearFecha(expediente.fechaActualizacion!)}',
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Tipo sanguíneo',
              prefixIcon: const Icon(
                Icons.bloodtype_outlined,
                color: Colors.teal,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _tipoSangre ?? '',
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('No especificado'),
                  ),
                  for (final tipo in DatosExpediente.tiposSangre)
                    DropdownMenuItem(value: tipo, child: Text(tipo)),
                ],
                onChanged: _ocupado
                    ? null
                    : (valor) {
                        setState(() {
                          _tipoSangre = valor == '' ? null : valor;
                        });
                      },
              ),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.folder_shared_outlined,
                color: Colors.teal,
                size: 32,
              ),
              title: const Text('Documentos m\u00e9dicos'),
              subtitle: const Text('Recetas, estudios y archivos PDF'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _ocupado || !_sesionValida
                  ? null
                  : () async {
                      final uid = _uid;

                      if (uid == null || !_sesionValida) {
                        return;
                      }

                      await Navigator.of(context).push(
                        RutaPrivada<void>(
                          uidEsperado: uid,
                          builder: (_) => DocumentosMedicosScreen(
                            pacienteId: expediente.pacienteId,
                            uidEsperado: uid,
                          ),
                        ),
                      );
                    },
            ),
          ),
          const SizedBox(height: 24),

          _campo(
            titulo: 'Alergias',
            ejemplo:
                'Alergias conocidas a medicamentos, '
                'alimentos u otras sustancias.',
            icono: Icons.warning_amber_outlined,
            controlador: _alergias,
          ),
          _campo(
            titulo: 'Enfermedades crónicas',
            ejemplo: 'Enfermedades previamente diagnosticadas.',
            icono: Icons.medical_services_outlined,
            controlador: _enfermedades,
          ),
          _campo(
            titulo: 'Antecedentes familiares',
            ejemplo: 'Antecedentes de salud relevantes.',
            icono: Icons.family_restroom,
            controlador: _antecedentes,
          ),
          _campo(
            titulo: 'Observaciones',
            ejemplo: 'Información adicional sobre tu salud.',
            icono: Icons.notes,
            controlador: _observaciones,
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.teal.shade700,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: _ocupado || (!_hayCambios && expediente.existe)
                ? null
                : _guardar,
            icon: const Icon(Icons.save_outlined),
            label: Text(_guardando ? 'Guardando...' : 'Guardar expediente'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Los médicos vinculados podrán consultar esta '
            'información únicamente con la autorización '
            'correspondiente.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_guardando && !_hayCambios,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || _ocupado) return;

        final confirmado = await _confirmar(
          titulo: 'Salir del expediente',
          mensaje:
              'Tienes cambios sin guardar. '
              '¿Deseas descartarlos?',
          accion: 'Salir',
        );

        if (!mounted || !confirmado) return;

        setState(() {
          _expediente = null;
        });

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            Navigator.of(context).pop();
          }
        });
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Datos médicos'),
          actions: [
            IconButton(
              tooltip: 'Actualizar expediente',
              onPressed: _ocupado || !_sesionValida ? null : _recargar,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_guardando) const LinearProgressIndicator(),
            Expanded(child: _contenido()),
          ],
        ),
      ),
    );
  }
}
