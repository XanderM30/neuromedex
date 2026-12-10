import 'package:flutter/material.dart';

import '../services/autorizacion_sesion_service.dart';
import '../services/recordatorios_medicacion_service.dart';

class RecordatoriosMedicacionScreen extends StatefulWidget {
  const RecordatoriosMedicacionScreen({super.key, required this.uidEsperado});

  final String uidEsperado;

  @override
  State<RecordatoriosMedicacionScreen> createState() =>
      _RecordatoriosMedicacionScreenState();
}

class _RecordatoriosMedicacionScreenState
    extends State<RecordatoriosMedicacionScreen> {
  final _servicio = RecordatoriosMedicacionService.instancia;

  final _autorizacion = AutorizacionSesionService.instancia;

  List<int> _horarios = [];

  bool _ocupado = false;
  String? _error;

  bool get _sesionValida => _autorizacion.permite(widget.uidEsperado);

  @override
  void initState() {
    super.initState();

    _autorizacion.addListener(_cambioSesion);

    _ejecutar(() async {});
  }

  void _cambioSesion() {
    if (!mounted || _sesionValida) return;

    setState(() {
      _horarios = [];
      _error = null;
    });
  }

  @override
  void dispose() {
    _autorizacion.removeListener(_cambioSesion);

    super.dispose();
  }

  Future<void> _ejecutar(Future<void> Function() operacion) async {
    if (_ocupado || !_sesionValida) return;

    setState(() {
      _ocupado = true;
      _error = null;
    });

    try {
      await operacion();

      final horarios = await _servicio.listar(widget.uidEsperado);

      if (!mounted || !_sesionValida) return;

      setState(() => _horarios = horarios);
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _error =
            'No fue posible actualizar los recordatorios. '
            'Revisa los permisos e intentalo nuevamente.';
      });
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _agregar() async {
    if (_ocupado || !_sesionValida) return;

    final horario = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
      helpText: 'Selecciona el horario indicado',
    );

    if (!mounted || !_sesionValida || horario == null) {
      return;
    }

    await _ejecutar(
      () => _servicio.agregar(
        uid: widget.uidEsperado,
        hora: horario.hour,
        minuto: horario.minute,
      ),
    );
  }

  String _formatear(int minutos) {
    final hora = TimeOfDay(hour: minutos ~/ 60, minute: minutos % 60);

    return hora.format(context);
  }

  Future<void> _eliminar(int minutos) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar recordatorio'),
        content: const Text('Se cancelara este aviso diario.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (!mounted || !_sesionValida || confirmar != true) {
      return;
    }

    await _ejecutar(
      () => _servicio.eliminar(uid: widget.uidEsperado, minutos: minutos),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final colores = tema.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Recordatorios')),
      body: !_sesionValida
          ? const Center(child: Text('Inicia sesion nuevamente.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: colores.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.alarm, size: 40, color: colores.primary),
                        const SizedBox(height: 12),
                        Text(
                          'Organiza tus horarios',
                          style: tema.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Configura avisos diarios segun '
                          'tu tratamiento indicado.',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (_ocupado) const LinearProgressIndicator(),
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: colores.error)),
                  OutlinedButton(
                    onPressed: _ocupado ? null : () => _ejecutar(() async {}),
                    child: const Text('Reintentar'),
                  ),
                ],
                if (_horarios.isEmpty && !_ocupado)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Todavia no tienes recordatorios.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final minutos in _horarios)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.medication_outlined,
                        color: colores.primary,
                      ),
                      title: Text(
                        _formatear(minutos),
                        style: tema.textTheme.titleLarge,
                      ),
                      subtitle: const Text('Todos los dias'),
                      trailing: IconButton(
                        tooltip: 'Eliminar recordatorio',
                        color: colores.error,
                        onPressed: _ocupado ? null : () => _eliminar(minutos),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed:
                      _ocupado ||
                          !_servicio.compatible ||
                          _horarios.length >= 20
                      ? null
                      : _agregar,
                  icon: const Icon(Icons.add_alarm),
                  label: const Text('Agregar recordatorio'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Los avisos pueden retrasarse por '
                  'las restricciones de Android. '
                  'No sustituyen las indicaciones '
                  'de tu profesional de salud.',
                  style: tema.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }
}
