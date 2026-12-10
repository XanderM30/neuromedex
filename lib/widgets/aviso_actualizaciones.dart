import 'package:flutter/material.dart';

import '../controllers/actualizaciones_controller.dart';
import 'ciclo_vida_actualizaciones.dart';

bool _hayActualizacion(EstadoControladorActualizaciones? estado) {
  return estado == EstadoControladorActualizaciones.disponible ||
      estado == EstadoControladorActualizaciones.requerida;
}

void abrirActualizaciones(BuildContext context) {
  if (!context.mounted ||
      ModalRoute.of(context)?.isCurrent != true ||
      AmbitoActualizaciones.maybeOf(context) == null) {
    return;
  }

  Navigator.of(context).pushNamed<void>('/actualizaciones');
}

class AvisoActualizaciones extends StatelessWidget {
  final bool Function() permiteAcceso;

  const AvisoActualizaciones({super.key, required this.permiteAcceso});

  @override
  Widget build(BuildContext context) {
    final controlador = AmbitoActualizaciones.maybeOf(context);
    final habilitado = AmbitoActualizaciones.estaHabilitado(context);
    final estado = controlador?.estado;

    if (!habilitado || !permiteAcceso() || !_hayActualizacion(estado)) {
      return const SizedBox.shrink();
    }

    final requerida = estado == EstadoControladorActualizaciones.requerida;

    final color = requerida ? Colors.orange.shade900 : Colors.teal.shade800;

    return Material(
      key: const ValueKey('aviso_actualizaciones'),
      color: requerida ? Colors.orange.shade50 : Colors.teal.shade50,
      child: ListTile(
        leading: Icon(
          requerida ? Icons.warning_amber_rounded : Icons.system_update,
          color: color,
        ),
        title: Text(
          requerida
              ? 'Actualizaci\u00f3n requerida'
              : 'Nueva versi\u00f3n disponible',
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
        subtitle: const Text('Consulta las novedades de NeuroMedX.'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          if (!permiteAcceso() ||
              !AmbitoActualizaciones.estaHabilitado(context) ||
              !_hayActualizacion(
                AmbitoActualizaciones.maybeOf(context)?.estado,
              )) {
            return;
          }

          abrirActualizaciones(context);
        },
      ),
    );
  }
}

class IndicadorActualizacionesPerfil extends StatelessWidget {
  final bool accesoPermitido;

  const IndicadorActualizacionesPerfil({
    super.key,
    required this.accesoPermitido,
  });

  @override
  Widget build(BuildContext context) {
    final controlador = AmbitoActualizaciones.maybeOf(context);
    final habilitado = AmbitoActualizaciones.estaHabilitado(context);
    final estado = controlador?.estado;

    if (!habilitado || !accesoPermitido || !_hayActualizacion(estado)) {
      return const Icon(Icons.person);
    }

    final requerida = estado == EstadoControladorActualizaciones.requerida;

    return Semantics(
      label: requerida
          ? 'Actualizaci\u00f3n requerida'
          : 'Nueva versi\u00f3n disponible',
      child: Badge(
        key: const ValueKey('indicador_actualizaciones_perfil'),
        backgroundColor: requerida ? Colors.orange.shade900 : Colors.teal,
        child: const Icon(Icons.person),
      ),
    );
  }
}
