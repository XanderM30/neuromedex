import 'package:flutter/material.dart';

import '../controllers/pulsera_controller.dart';
import '../services/coordinador_sincronizacion_pulsera.dart';

class TarjetaSincronizacionPulsera extends StatelessWidget {
  final PulseraController controller;

  const TarjetaSincronizacionPulsera({super.key, required this.controller});

  String get _descripcion {
    if (!controller.sincronizacionDisponible) {
      return 'Sincronizaci?n no disponible';
    }

    switch (controller.estadoSincronizacion) {
      case EstadoSincronizacionPulsera.desactivada:
        return 'Sincronizaci?n desactivada';
      case EstadoSincronizacionPulsera.esperando:
        return 'Esperando mediciones';
      case EstadoSincronizacionPulsera.enviando:
        return 'Sincronizando mediciones';
      case EstadoSincronizacionPulsera.sincronizada:
        return 'Mediciones sincronizadas';
      case EstadoSincronizacionPulsera.pendiente:
        return 'Eventos pendientes de env?o';
      case EstadoSincronizacionPulsera.pausada:
        return 'Sincronizaci?n pausada';
    }
  }

  IconData get _icono {
    if (!controller.sincronizacionDisponible) {
      return Icons.cloud_off_outlined;
    }

    switch (controller.estadoSincronizacion) {
      case EstadoSincronizacionPulsera.desactivada:
        return Icons.cloud_off_outlined;
      case EstadoSincronizacionPulsera.esperando:
        return Icons.cloud_queue_outlined;
      case EstadoSincronizacionPulsera.enviando:
        return Icons.sync;
      case EstadoSincronizacionPulsera.sincronizada:
        return Icons.cloud_done_outlined;
      case EstadoSincronizacionPulsera.pendiente:
        return Icons.cloud_upload_outlined;
      case EstadoSincronizacionPulsera.pausada:
        return Icons.pause_circle_outline;
    }
  }

  String _formatearFecha(BuildContext context, DateTime? fecha) {
    if (fecha == null) return 'Ninguna';

    final local = fecha.toLocal();

    final formato = MaterialLocalizations.of(context);

    return '${formato.formatShortDate(local)} '
        '${formato.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  Widget _contador(BuildContext context, String etiqueta, int cantidad) {
    final tema = Theme.of(context);

    return Container(
      width: 132,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFE0F2F1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            '$cantidad',
            style: tema.textTheme.headlineSmall?.copyWith(
              color: const Color(0xFF00796B),
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            etiqueta,
            textAlign: TextAlign.center,
            style: tema.textTheme.bodySmall?.copyWith(
              color: const Color(0xFF004D40),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        final tema = Theme.of(context);

        final disponible = controller.sincronizacionDisponible;

        final activa = controller.sincronizacionActiva;

        final enviando = controller.sincronizacionEnCurso;

        return Card(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.cloud_outlined,
                      color: Color(0xFF00796B),
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Sincronizaci?n de pulsera',
                        style: tema.textTheme.titleMedium?.copyWith(
                          color: const Color(0xFF00796B),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: disponible
                        ? const Color(0xFFE0F2F1)
                        : const Color(0xFFFFF3E0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _icono,
                            color: disponible
                                ? const Color(0xFF00796B)
                                : const Color(0xFFE65100),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _descripcion,
                              style: const TextStyle(
                                color: Color(0xFF212121),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (!disponible) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'La pulsera requiere una '
                          'asociaci?n segura con el '
                          'servidor.',
                          style: TextStyle(color: Color(0xFF795548)),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (enviando)
                  const LinearProgressIndicator(color: Color(0xFF009688)),
                Center(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _contador(
                        context,
                        'Eventos pendientes',
                        controller.eventosPendientes,
                      ),
                      _contador(
                        context,
                        'Eventos confirmados',
                        controller.eventosSincronizados,
                      ),
                      _contador(
                        context,
                        'Mediciones enviadas',
                        controller.medicionesSincronizadas,
                      ),
                      _contador(
                        context,
                        'Eventos descartados',
                        controller.eventosDescartados,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '?ltima sincronizaci?n: '
                  '${_formatearFecha(context, controller.ultimaSincronizacion)}',
                  style: tema.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (activa &&
                    controller.estadoSincronizacion ==
                        EstadoSincronizacionPulsera.pausada)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: enviando
                          ? null
                          : controller.reanudarSincronizacion,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reanudar env?os'),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: activa ? controller.detenerSincronizacion : null,
                    icon: Icon(
                      activa ? Icons.stop_circle_outlined : Icons.lock_outline,
                    ),
                    label: Text(
                      activa
                          ? 'Detener sincronizaci?n'
                          : 'Activar sincronizaci?n',
                    ),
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
