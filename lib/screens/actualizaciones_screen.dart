import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/actualizaciones_controller.dart';
import '../widgets/ciclo_vida_actualizaciones.dart';
import '../widgets/panel_descarga_apk.dart';

class ActualizacionesScreen extends StatefulWidget {
  const ActualizacionesScreen({super.key});

  @override
  State<ActualizacionesScreen> createState() => _ActualizacionesScreenState();
}

class _ActualizacionesScreenState extends State<ActualizacionesScreen> {
  Timer? _temporizador;

  void _sincronizarTemporizador(bool necesario) {
    if (!necesario) {
      _temporizador?.cancel();
      _temporizador = null;
      return;
    }

    if (_temporizador != null) return;

    _temporizador = Timer(const Duration(seconds: 1), () {
      _temporizador = null;

      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controlador = AmbitoActualizaciones.of(context);

    final instalada = controlador.versionInstalada;
    final ultima = controlador.resultado?.ultimaVersion;

    final (titulo, descripcion, icono, color) = _informacionEstado(
      controlador.estado,
    );

    final espera = (controlador.esperaRestante.inMilliseconds / 1000).ceil();

    final habilitado = AmbitoActualizaciones.estaHabilitado(context);

    _sincronizarTemporizador(
      habilitado &&
          (espera > 0 || controlador.esperaDescargaRestante > Duration.zero) &&
          !controlador.consultando &&
          TickerMode.valuesOf(context).enabled,
    );

    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: Text(
          'Actualizaciones',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 40,
                        backgroundColor: color.withValues(alpha: 0.12),
                        child: Icon(icono, size: 42, color: color),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'NeuroMedX Connect',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        titulo,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(descripcion, textAlign: TextAlign.center),
                      if (controlador.consultando) ...[
                        const SizedBox(height: 20),
                        const LinearProgressIndicator(),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _encabezado('Informaci\u00f3n de la aplicaci\u00f3n'),
                      const SizedBox(height: 12),
                      _dato(
                        'Versi\u00f3n instalada',
                        instalada?.versionNombre ?? 'Sin consultar',
                      ),
                      const Divider(),
                      _dato(
                        'C\u00f3digo de versi\u00f3n',
                        instalada?.versionCodigo.toString() ?? 'Sin consultar',
                      ),
                      const Divider(),
                      _dato('Canal', instalada?.canal ?? 'Sin consultar'),
                      if (ultima != null) ...[
                        const Divider(),
                        _dato('\u00daltima versi\u00f3n', ultima.nombre),
                        const Divider(),
                        _dato(
                          'Tama\u00f1o del APK',
                          '${(ultima.tamanoBytes / 1048576).toStringAsFixed(2)} MiB',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (controlador.permiteDescarga && ultima != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _encabezado('Novedades de la versi\u00f3n'),
                        const SizedBox(height: 12),
                        SelectableText(ultima.notas),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (controlador.instalacionActiva ||
                  controlador.mensajeInstalacion != null ||
                  controlador.errorInstalacion != null ||
                  controlador.permiteDescarga ||
                  controlador.descargaActiva ||
                  controlador.tieneArchivoVerificado ||
                  controlador.estadoDescarga !=
                      EstadoControladorDescarga.inicial) ...[
                PanelDescargaApk(
                  controlador: controlador,
                  habilitado: habilitado,
                ),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: habilitado && controlador.puedeConsultarManualmente
                    ? () {
                        unawaited(controlador.consultarManualmente());
                      }
                    : null,
                icon: const Icon(Icons.refresh),
                label: const Text('Buscar actualizaciones'),
              ),
              if (!habilitado)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'La consulta de actualizaciones a\u00fan no est\u00e1 habilitada.',
                    textAlign: TextAlign.center,
                  ),
                )
              else if (espera > 0 && !controlador.consultando)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Podr\u00e1s consultar nuevamente en $espera s.',
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 24),
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: Colors.teal,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Distribuci\u00f3n oficial de NeuroMedX',
                      style: TextStyle(color: Colors.teal),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _encabezado(String texto) {
    return Text(
      texto,
      style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w600),
    );
  }

  Widget _dato(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(etiqueta)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  (String, String, IconData, Color) _informacionEstado(
    EstadoControladorActualizaciones estado,
  ) {
    return switch (estado) {
      EstadoControladorActualizaciones.inicial => (
        'Actualizaciones',
        'Consulta si existe una nueva versi\u00f3n.',
        Icons.system_update,
        Colors.teal,
      ),
      EstadoControladorActualizaciones.consultando => (
        'Buscando actualizaciones',
        'Consultando el servidor de NeuroMedX.',
        Icons.sync,
        Colors.teal,
      ),
      EstadoControladorActualizaciones.sinPublicaciones => (
        'Sin publicaciones',
        'No existen versiones publicadas en este canal.',
        Icons.inventory_2_outlined,
        Colors.blueGrey,
      ),
      EstadoControladorActualizaciones.actualizado => (
        'Est\u00e1s al d\u00eda',
        'Tienes instalada la \u00faltima versi\u00f3n publicada.',
        Icons.verified_outlined,
        Colors.teal,
      ),
      EstadoControladorActualizaciones.disponible => (
        'Nueva versi\u00f3n disponible',
        'Existe una actualizaci\u00f3n para tu aplicaci\u00f3n.',
        Icons.system_update,
        Colors.teal,
      ),
      EstadoControladorActualizaciones.requerida => (
        'Actualizaci\u00f3n requerida',
        'Tu versi\u00f3n est\u00e1 por debajo de la versi\u00f3n m\u00ednima establecida.',
        Icons.warning_amber_rounded,
        Colors.orange.shade900,
      ),
      EstadoControladorActualizaciones.versionSuperior => (
        'Versi\u00f3n superior',
        'Tu versi\u00f3n es posterior a la publicada en este canal.',
        Icons.shield_outlined,
        Colors.teal,
      ),
      EstadoControladorActualizaciones.noCompatible => (
        'Plataforma no compatible',
        'El actualizador est\u00e1 disponible para Android.',
        Icons.devices_other,
        Colors.blueGrey,
      ),
      EstadoControladorActualizaciones.error => (
        'No fue posible consultar',
        'Int\u00e9ntalo nuevamente cuando est\u00e9 disponible.',
        Icons.cloud_off,
        Colors.red.shade700,
      ),
    };
  }
}
