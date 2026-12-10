import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/vinculacion_medica.dart';
import '../services/sesion_paciente_service.dart';
import '../services/vinculaciones_service.dart';

class MisMedicosScreen extends StatefulWidget {
  const MisMedicosScreen({super.key});

  @override
  State<MisMedicosScreen> createState() => _MisMedicosScreenState();
}

class _MisMedicosScreenState extends State<MisMedicosScreen> {
  final _sesion = SesionPacienteService();
  final _servicio = VinculacionesService();

  String? _uid;
  String? _errorSolicitudes;
  String? _errorMedicos;

  bool _cargando = true;
  bool _ocupado = false;

  PaginaVinculaciones? _solicitudes;
  PaginaVinculaciones? _medicos;

  int _paginaSolicitudes = 1;
  int _paginaMedicos = 1;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    try {
      _uid = _sesion.obtenerUid();
      await _cargar();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _cargando = false;
        _errorSolicitudes = 'No existe una sesión válida.';
        _errorMedicos = _errorSolicitudes;
      });
    }
  }

  bool get _sesionValida =>
      _uid != null && FirebaseAuth.instance.currentUser?.uid == _uid;

  String _mensajeError(Object error) {
    if (error is FormatException) {
      return error.message;
    }

    if (error is Exception) {
      return error.toString().replaceFirst('Exception: ', '');
    }

    return 'No fue posible completar la operación.';
  }

  Future<void> _cargar() async {
    if (!mounted || !_sesionValida) return;

    setState(() {
      _cargando = true;
      _errorSolicitudes = null;
      _errorMedicos = null;
      _solicitudes = null;
      _medicos = null;
    });

    try {
      final datos = await _servicio.obtenerSolicitudes(
        uidEsperado: _uid!,
        pagina: _paginaSolicitudes,
      );

      if (!mounted || !_sesionValida) return;

      setState(() => _solicitudes = datos);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorSolicitudes = _mensajeError(error);
      });
    }

    try {
      final datos = await _servicio.obtenerMedicos(
        uidEsperado: _uid!,
        pagina: _paginaMedicos,
      );

      if (!mounted || !_sesionValida) return;

      setState(() => _medicos = datos);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMedicos = _mensajeError(error);
      });
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  Future<void> _ejecutar(
    Future<void> Function() operacion,
    String mensaje,
  ) async {
    if (_ocupado || _cargando || !_sesionValida) return;

    setState(() => _ocupado = true);

    try {
      await operacion();

      if (!mounted || !_sesionValida) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(mensaje)));
    } catch (error) {
      if (!mounted || !_sesionValida) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_mensajeError(error))));
    } finally {
      if (mounted && _sesionValida) {
        _paginaSolicitudes = 1;
        _paginaMedicos = 1;

        await _cargar();

        if (mounted) {
          setState(() => _ocupado = false);
        }
      }
    }
  }

  Future<bool> _confirmar(String titulo, String mensaje, String accion) async {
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
  }

  Future<void> _editarPermisos(VinculacionMedica relacion) async {
    if (_ocupado || _cargando || !_sesionValida) return;

    final permisos = await showDialog<PermisosClinicos>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoConsentimiento(relacion: relacion),
    );

    if (!mounted || permisos == null || !_sesionValida) return;

    await _ejecutar(() {
      if (relacion.pendiente) {
        return _servicio.aceptar(
          uidEsperado: _uid!,
          relacionId: relacion.id,
          permisos: permisos,
          consentimientoAceptado: true,
        );
      }

      return _servicio.actualizarPermisos(
        uidEsperado: _uid!,
        relacionId: relacion.id,
        permisos: permisos,
        consentimientoAceptado: true,
      );
    }, relacion.pendiente ? 'Vinculación aceptada.' : 'Permisos actualizados.');
  }

  Future<void> _rechazar(VinculacionMedica relacion) async {
    final confirmado = await _confirmar(
      'Rechazar solicitud',
      '¿Deseas rechazar la solicitud de '
          '${relacion.nombreCompleto}?',
      'Rechazar',
    );

    if (!mounted || !confirmado || !_sesionValida) return;

    await _ejecutar(
      () => _servicio.rechazar(uidEsperado: _uid!, relacionId: relacion.id),
      'Solicitud rechazada.',
    );
  }

  Future<void> _revocar(VinculacionMedica relacion) async {
    final confirmado = await _confirmar(
      'Revocar vinculación',
      'El médico perderá el acceso autorizado a tus datos '
          'y a las funciones de comunicación de esta vinculación. '
          'Esto no elimina los registros clínicos existentes.',
      'Revocar acceso',
    );

    if (!mounted || !confirmado || !_sesionValida) return;

    await _ejecutar(
      () => _servicio.revocar(uidEsperado: _uid!, relacionId: relacion.id),
      'Vinculación revocada.',
    );
  }

  Widget _tarjeta(VinculacionMedica relacion) {
    final bloqueado = _ocupado || _cargando;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(
                child: Icon(Icons.medical_services_outlined),
              ),
              title: Text(
                relacion.nombreCompleto,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(relacion.especialidad),
            ),
            if (relacion.activa) ...[
              Text(
                relacion.consentimientoVigente
                    ? 'Consentimiento vigente'
                    : 'Sin consentimiento vigente',
              ),
              const SizedBox(height: 8),
              for (final clave in PermisosClinicos.claves)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        relacion.permisos?.autorizado(clave) == true
                            ? Icons.check_circle_outline
                            : Icons.lock_outline,
                        size: 18,
                        color: relacion.permisos?.autorizado(clave) == true
                            ? Colors.teal
                            : Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(PermisosClinicos.etiquetas[clave]!)),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: bloqueado ? null : () => _editarPermisos(relacion),
                  icon: Icon(relacion.pendiente ? Icons.check : Icons.security),
                  label: Text(
                    relacion.pendiente
                        ? 'Revisar y aceptar'
                        : 'Administrar permisos',
                  ),
                ),
                OutlinedButton(
                  onPressed: bloqueado
                      ? null
                      : () => relacion.pendiente
                            ? _rechazar(relacion)
                            : _revocar(relacion),
                  child: Text(
                    relacion.pendiente ? 'Rechazar' : 'Revocar acceso',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _listado({
    required PaginaVinculaciones? datos,
    required String? error,
    required bool solicitudes,
  }) {
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.info_outline, size: 42),
              const SizedBox(height: 12),
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _ocupado || _cargando ? null : _cargar,
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (datos == null) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      onRefresh: () async {
        if (!_ocupado && !_cargando) {
          await _cargar();
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            solicitudes
                ? 'Solicitudes recibidas: ${datos.total}'
                : 'Médicos vinculados: ${datos.total}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          if (datos.relaciones.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  const Icon(
                    Icons.people_outline,
                    size: 56,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    solicitudes
                        ? 'No tienes solicitudes pendientes.'
                        : 'No tienes médicos vinculados.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          for (final relacion in datos.relaciones) _tarjeta(relacion),
          if (datos.totalPaginas > 1 || datos.pagina > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: _ocupado || _cargando || datos.pagina <= 1
                      ? null
                      : () {
                          if (solicitudes) {
                            _paginaSolicitudes--;
                          } else {
                            _paginaMedicos--;
                          }

                          _cargar();
                        },
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${datos.pagina} / ${datos.totalPaginas}'),
                IconButton(
                  onPressed:
                      _ocupado ||
                          _cargando ||
                          datos.pagina >= datos.totalPaginas
                      ? null
                      : () {
                          if (solicitudes) {
                            _paginaSolicitudes++;
                          } else {
                            _paginaMedicos++;
                          }

                          _cargar();
                        },
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (!_sesionValida) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mis médicos')),
            body: const Center(child: Text('Inicia sesión nuevamente.')),
          );
        }

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Mis médicos'),
              actions: [
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: _cargando || _ocupado ? null : _cargar,
                  icon: const Icon(Icons.refresh),
                ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.person_add_alt_1), text: 'Solicitudes'),
                  Tab(
                    icon: Icon(Icons.medical_services_outlined),
                    text: 'Vinculados',
                  ),
                ],
              ),
            ),
            body: Column(
              children: [
                if (_cargando || _ocupado) const LinearProgressIndicator(),
                Expanded(
                  child: TabBarView(
                    children: [
                      _listado(
                        datos: _solicitudes,
                        error: _errorSolicitudes,
                        solicitudes: true,
                      ),
                      _listado(
                        datos: _medicos,
                        error: _errorMedicos,
                        solicitudes: false,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DialogoConsentimiento extends StatefulWidget {
  final VinculacionMedica relacion;

  const _DialogoConsentimiento({required this.relacion});

  @override
  State<_DialogoConsentimiento> createState() => _DialogoConsentimientoState();
}

class _DialogoConsentimientoState extends State<_DialogoConsentimiento> {
  late PermisosClinicos _permisos;

  bool _aceptado = false;

  @override
  void initState() {
    super.initState();

    _permisos = widget.relacion.permisos ?? PermisosClinicos.vacios();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Consentimiento informado'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.relacion.nombreCompleto,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(widget.relacion.especialidad),
              const SizedBox(height: 16),
              const Text(
                'Selecciona qué información y funciones '
                'autorizas para este médico. Los permisos '
                'no seleccionados permanecerán desactivados.',
              ),
              const SizedBox(height: 12),
              for (final clave in PermisosClinicos.claves)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(PermisosClinicos.etiquetas[clave]!),
                  value: _permisos.autorizado(clave),
                  onChanged: (valor) {
                    setState(() {
                      _permisos = _permisos.cambiar(clave, valor);

                      _aceptado = false;
                    });
                  },
                ),
              const Divider(),
              const Text(
                'Puedes modificar estos permisos o revocar '
                'la vinculación posteriormente. La revocación '
                'no elimina información previamente registrada '
                'ni documentos que hayan sido descargados.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Consentimiento versión 1.2',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'He leído la información y autorizo '
                  'expresamente los permisos seleccionados.',
                ),
                value: _aceptado,
                onChanged: (valor) {
                  setState(() => _aceptado = valor ?? false);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: !_aceptado
              ? null
              : () => Navigator.pop(context, _permisos),
          child: Text(
            widget.relacion.pendiente
                ? 'Aceptar vinculación'
                : 'Guardar permisos',
          ),
        ),
      ],
    );
  }
}
