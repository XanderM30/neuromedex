import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/login_controller.dart';
import '../services/vinculacion_fcm_service.dart';
import '../services/api_service.dart';
import '../controllers/actualizaciones_controller.dart';
import '../widgets/ciclo_vida_actualizaciones.dart';
import '../widgets/aviso_actualizaciones.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  User? get user => FirebaseAuth.instance.currentUser;

  Future<void> _configurarNotificaciones(BuildContext context) async {
    final uid = user?.uid;

    if (uid == null) return;

    final activar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Notificaciones'),
        content: const Text(
          'Autoriza los avisos de NeuroMedX en este '
          'telefono. No se mostraran datos clinicos '
          'en las notificaciones push.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Desactivar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Activar'),
          ),
        ],
      ),
    );

    if (activar == null || !context.mounted) return;

    final servicio = VinculacionFcmService.instancia;

    try {
      if (activar) {
        await servicio.activar(uid);
      } else {
        await servicio.desactivar(uid);
      }

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            activar
                ? 'Notificaciones activadas.'
                : 'Notificaciones desactivadas.',
          ),
        ),
      );
    } catch (error) {
      debugPrint('[FCM] ERROR TIPO: ${error.runtimeType}');

      if (error is ApiHttpException) {
        debugPrint('[FCM] ERROR HTTP: ${error.codigo}');
      }
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No fue posible actualizar las notificaciones. '
            'Intentalo nuevamente.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: Text(
          "Perfil",
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              // 👤 Avatar
              CircleAvatar(
                radius: 45,
                backgroundColor: Colors.teal,
                child: Text(
                  user?.email != null ? user!.email![0].toUpperCase() : "U",
                  style: const TextStyle(fontSize: 30, color: Colors.white),
                ),
              ),

              const SizedBox(height: 20),

              // 📄 Info card
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Información del usuario",
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),

                      Text("📧 Email: ${user?.email ?? "No disponible"}"),
                      const SizedBox(height: 5),

                      Text("🆔 UID: ${user?.uid ?? "No disponible"}"),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // 📊 botones de acciones
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.medical_services_outlined,
                        color: Colors.teal,
                      ),
                      title: const Text('Mis médicos'),
                      subtitle: const Text('Vinculaciones y permisos'),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.pushNamed(context, '/mis-medicos');
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(
                        Icons.notifications_outlined,
                        color: Colors.teal,
                      ),
                      title: const Text('Notificaciones'),
                      subtitle: const Text('Activar o desactivar avisos'),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () => _configurarNotificaciones(context),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.history, color: Colors.teal),
                      title: const Text("Historial de reportes"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.pushNamed(context, '/reportes');
                      },
                    ),
                    const Divider(height: 1),

                    ListTile(
                      leading: const Icon(
                        Icons.health_and_safety,
                        color: Colors.teal,
                      ),
                      title: const Text("Datos médicos"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.pushNamed(context, '/expediente');
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(
                        Icons.video_call_outlined,
                        color: Colors.teal,
                      ),
                      title: const Text('Videollamadas'),
                      subtitle: const Text(
                        'Consulta con tus médicos autorizados',
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        Navigator.pushNamed(context, '/videollamadas');
                      },
                    ),
                    const Divider(height: 1),
                    const OpcionActualizaciones(),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // 🚪 Logout
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.logout),
                  label: const Text("Cerrar sesión"),

                  onPressed: () async {
                    try {
                      await LoginController().cerrarSesion();

                      // La navegacion se gestiona globalmente.
                    } catch (error) {
                      if (!context.mounted) return;

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            error.toString().replaceFirst('Exception: ', ''),
                          ),
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OpcionActualizaciones extends StatelessWidget {
  const OpcionActualizaciones({super.key});

  @override
  Widget build(BuildContext context) {
    final controlador = AmbitoActualizaciones.maybeOf(context);

    final habilitado = AmbitoActualizaciones.estaHabilitado(context);

    final estado =
        controlador?.estado ?? EstadoControladorActualizaciones.inicial;

    final disponible =
        habilitado && estado == EstadoControladorActualizaciones.disponible;

    final requerida =
        habilitado && estado == EstadoControladorActualizaciones.requerida;

    final color = requerida ? Colors.orange.shade900 : Colors.teal;

    final descripcion = !habilitado
        ? 'Pr\u00f3ximamente disponible'
        : switch (estado) {
            EstadoControladorActualizaciones.inicial =>
              'Consulta las nuevas versiones',
            EstadoControladorActualizaciones.consultando =>
              'Buscando actualizaciones',
            EstadoControladorActualizaciones.sinPublicaciones =>
              'Sin versiones publicadas',
            EstadoControladorActualizaciones.actualizado =>
              'Tienes la \u00faltima versi\u00f3n',
            EstadoControladorActualizaciones.disponible =>
              'Nueva versi\u00f3n disponible',
            EstadoControladorActualizaciones.requerida =>
              'Actualizaci\u00f3n requerida',
            EstadoControladorActualizaciones.versionSuperior =>
              'Versi\u00f3n instalada superior',
            EstadoControladorActualizaciones.noCompatible =>
              'Disponible para Android',
            EstadoControladorActualizaciones.error =>
              'No fue posible consultar',
          };

    return ListTile(
      key: const ValueKey('perfil_actualizaciones'),
      leading: Icon(
        requerida ? Icons.warning_amber_rounded : Icons.system_update,
        color: color,
      ),
      title: const Text('Actualizaciones'),
      subtitle: Text(
        descripcion,
        style: TextStyle(
          color: disponible || requerida ? color : null,
          fontWeight: disponible || requerida
              ? FontWeight.w600
              : FontWeight.normal,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (disponible || requerida) ...[
            Icon(Icons.circle, size: 10, color: color),
            const SizedBox(width: 8),
          ],
          const Icon(Icons.arrow_forward_ios, size: 16),
        ],
      ),
      onTap: controlador == null
          ? null
          : () {
              abrirActualizaciones(context);
            },
    );
  }
}
