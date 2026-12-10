import 'package:flutter/material.dart';

import '../controllers/pulsera_controller.dart';

class VinculacionPulseraScreen extends StatelessWidget {
  final PulseraController controller;

  const VinculacionPulseraScreen({super.key, required this.controller});

  Future<void> _confirmarDesconexion(BuildContext context) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar pulsera'),
        content: const Text(
          'El monitoreo en tiempo real se detendrá. '
          'La reconexión automática quedará pausada '
          'durante esta sesión hasta que decidas reanudarla.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );

    if (confirmar != true ||
        !context.mounted ||
        controller.cerrado ||
        controller.ocupado) {
      return;
    }

    await controller.desconectar();
  }

  Future<void> _confirmarOlvidar(BuildContext context) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Olvidar pulsera'),
        content: const Text(
          'Se eliminará la vinculación guardada en '
          'NeuroMedX Connect y se cerrará la conexión. '
          'El emparejamiento de Android y la propiedad '
          'del dispositivo no se eliminarán.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
            child: const Text('Olvidar'),
          ),
        ],
      ),
    );

    if (confirmar != true ||
        !context.mounted ||
        controller.cerrado ||
        controller.ocupado) {
      return;
    }

    await controller.olvidarPulsera();
  }

  Widget _estadoPulsera() {
    final conectado = controller.conectado;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.teal.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.watch, size: 65, color: Colors.teal.shade700),
            ),
            const SizedBox(height: 16),
            const Text(
              'NeuroMedX Connect',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: conectado ? Colors.green.shade50 : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    conectado ? Icons.bluetooth_connected : Icons.bluetooth,
                    size: 18,
                    color: conectado
                        ? Colors.green.shade700
                        : Colors.grey.shade700,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      controller.descripcionEstado,
                      style: TextStyle(
                        color: conectado
                            ? Colors.green.shade700
                            : Colors.grey.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (controller.ocupado) ...[
              const SizedBox(height: 20),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _instruccion(String numero, String descripcion) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: Colors.teal.shade50,
            foregroundColor: Colors.teal.shade700,
            child: Text(numero, style: const TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(descripcion)),
        ],
      ),
    );
  }

  Widget _instrucciones() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Cómo conectar tu pulsera',
              style: TextStyle(
                color: Colors.teal.shade700,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            _instruccion('1', 'Enciende tu pulsera NeuroMedX.'),
            _instruccion('2', 'Activa Bluetooth y mantén la pulsera cerca.'),
            _instruccion('3', 'Busca y selecciona tu dispositivo.'),
            _instruccion(
              '4',
              'Si Android solicita un PIN, introduce '
                  'el código asignado a tu pulsera.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _monitoreoSegundoPlano() {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: Icon(Icons.phonelink_lock, color: Colors.teal.shade700),
            title: const Text('Monitoreo en segundo plano'),
            subtitle: Text(
              controller.segundoPlanoActivo
                  ? 'Servicio Android activo.'
                  : 'Permite continuar el monitoreo '
                        'al bloquear el teléfono.',
            ),
            value: controller.segundoPlanoActivo,
            activeThumbColor: Colors.teal,
            onChanged:
                controller.ocupado ||
                    controller.cambiandoSegundoPlano ||
                    !controller.puedeVincular ||
                    (!controller.conectado && !controller.segundoPlanoActivo)
                ? null
                : controller.cambiarSegundoPlano,
          ),
          if (controller.cambiandoSegundoPlano) const LinearProgressIndicator(),
          if (controller.avisoSegundoPlano != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(controller.avisoSegundoPlano!),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              'Android puede limitar la ejecución '
              'en segundo plano. No sustituye '
              'un sistema de vigilancia clínica.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _diagnostico() {
    final m = controller.medicion;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(Icons.settings_bluetooth, color: Colors.teal.shade700),
        title: const Text('Diagnóstico Bluetooth'),
        subtitle: const Text('Información técnica'),
        initiallyExpanded: false,
        childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          _datoTecnico('Paquetes válidos', '${controller.paquetesValidos}'),
          _datoTecnico(
            'Paquetes rechazados',
            '${controller.paquetesRechazados}',
          ),
          _datoTecnico('Paquetes perdidos', '${controller.paquetesPerdidos}'),
          _datoTecnico(
            'Paquetes duplicados',
            '${controller.paquetesDuplicados}',
          ),
          _datoTecnico('Secuencia', '${m?.secuencia ?? "--"}'),
          _datoTecnico(
            'Tiempo ESP32',
            m == null ? '--' : '${m.tiempoEsp32Ms} ms',
          ),
        ],
      ),
    );
  }

  Widget _datoTecnico(String nombre, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(nombre)),
          Text(valor, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.cerrado) {
          return Scaffold(
            appBar: AppBar(title: const Text('Mi pulsera')),
            body: const Center(
              child: Text('La sesión Bluetooth ha finalizado.'),
            ),
          );
        }

        final conectado = controller.conectado;

        return Scaffold(
          backgroundColor: Colors.teal.shade50,
          appBar: AppBar(
            title: Text(conectado ? 'Mi pulsera' : 'Agregar pulsera'),
            centerTitle: true,
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _estadoPulsera(),
              const SizedBox(height: 12),

              if (controller.error != null)
                Card(
                  color: Colors.red.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      controller.error!,
                      style: TextStyle(color: Colors.red.shade900),
                    ),
                  ),
                ),

              if (controller.tienePulseraGuardada)
                const Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.bookmark_added_outlined,
                      color: Colors.teal,
                    ),
                    title: Text('Pulsera guardada'),
                    subtitle: Text('Asociada a tu cuenta en este teléfono.'),
                  ),
                ),

              if (controller.tienePulseraGuardada &&
                  controller.segundoPlanoDisponible)
                _monitoreoSegundoPlano(),

              if (!controller.puedeVincular && !controller.ocupado)
                OutlinedButton.icon(
                  onPressed: controller.cargarVinculacion,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar consulta'),
                ),

              if (!conectado && controller.tienePulseraGuardada) ...[
                Card(
                  child: ListTile(
                    leading: Icon(
                      controller.reconexionAutomatica
                          ? Icons.sync
                          : Icons.pause_circle_outline,
                      color: Colors.teal,
                    ),
                    title: Text(
                      controller.reconexionAutomatica
                          ? 'Reconexión automática activa'
                          : 'Reconexión automática pausada',
                    ),
                    subtitle: Text(
                      controller.reconexionAutomatica
                          ? 'Buscando recuperar la conexión.'
                          : 'Puedes reanudar la conexión.',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: controller.ocupado
                      ? null
                      : controller.reanudarReconexion,
                  icon: const Icon(Icons.bluetooth_connected),
                  label: const Text('Conectar mi pulsera'),
                ),
                if (controller.reconexionAutomatica)
                  TextButton.icon(
                    onPressed: controller.ocupado
                        ? null
                        : controller.pausarReconexion,
                    icon: const Icon(Icons.pause),
                    label: const Text('Pausar reconexión'),
                  ),
              ],

              if (!conectado && controller.puedeVincular) ...[
                _instrucciones(),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: controller.ocupado ? null : controller.buscar,
                  icon: const Icon(Icons.bluetooth_searching),
                  label: Text(
                    controller.tienePulseraGuardada
                        ? 'Buscar mi pulsera'
                        : 'Buscar pulsera',
                  ),
                ),
                if (controller.dispositivos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Dispositivos encontrados',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.teal.shade700,
                      ),
                    ),
                  ),
                ...controller.dispositivos.map((resultado) {
                  final nombre = resultado.device.platformName;

                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.watch, color: Colors.teal),
                      title: Text(
                        nombre.isEmpty ? 'Pulsera NeuroMedX' : nombre,
                      ),
                      subtitle: Text('Señal: ${resultado.rssi} dBm'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: controller.ocupado
                          ? null
                          : () => controller.conectar(resultado),
                    ),
                  );
                }),
              ],

              if (conectado) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          color: Colors.teal.shade700,
                          size: 38,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Vinculación segura',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Tu pulsera permanecerá conectada '
                          'al regresar a monitoreo, mientras '
                          'la conexión Bluetooth esté disponible.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: controller.ocupado
                      ? null
                      : () => Navigator.pop(context),
                  icon: const Icon(Icons.favorite_outline),
                  label: const Text('Volver a monitoreo'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: controller.ocupado
                      ? null
                      : () => _confirmarDesconexion(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade700),
                  ),
                  icon: const Icon(Icons.bluetooth_disabled),
                  label: const Text('Desconectar pulsera'),
                ),
              ],

              if (controller.tienePulseraGuardada) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: controller.ocupado
                      ? null
                      : () => _confirmarOlvidar(context),
                  icon: const Icon(Icons.link_off),
                  label: const Text('Olvidar pulsera'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red.shade700,
                  ),
                ),
              ],

              const SizedBox(height: 16),
              _diagnostico(),

              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'NeuroMedX Connect\n'
                  'Dispositivo experimental de monitoreo. '
                  'No sustituye equipos médicos validados.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
