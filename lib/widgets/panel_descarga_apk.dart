import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/actualizaciones_controller.dart';

class PanelDescargaApk extends StatelessWidget {
  final ActualizacionesController controlador;
  final bool habilitado;

  const PanelDescargaApk({
    super.key,
    required this.controlador,
    required this.habilitado,
  });

  @override
  Widget build(BuildContext context) {
    final estado = controlador.estadoDescarga;
    final progreso = controlador.progresoDescarga;

    final espera = (controlador.esperaDescargaRestante.inMilliseconds / 1000)
        .ceil();

    final (titulo, descripcion, icono, color) = switch (estado) {
      EstadoControladorDescarga.inicial => (
        'Descarga de actualizaci\u00f3n',
        'El archivo se comprobar\u00e1 antes de permitir su instalaci\u00f3n.',
        Icons.download,
        Colors.teal,
      ),
      EstadoControladorDescarga.preparando => (
        'Preparando descarga',
        'Comprobando el almacenamiento disponible.',
        Icons.storage,
        Colors.teal,
      ),
      EstadoControladorDescarga.descargando => (
        'Descargando actualizaci\u00f3n',
        'Recibiendo el archivo desde el servidor de NeuroMedX.',
        Icons.downloading,
        Colors.teal,
      ),
      EstadoControladorDescarga.verificando => (
        'Verificando integridad',
        'Comprobando la huella SHA-256 del archivo.',
        Icons.security,
        Colors.teal,
      ),
      EstadoControladorDescarga.integridadVerificada => (
        'Integridad verificada',
        'El archivo coincide con la huella SHA-256 publicada.',
        Icons.verified_user_outlined,
        Colors.teal,
      ),
      EstadoControladorDescarga.cancelando => (
        'Cancelando descarga',
        'Esperando la finalizaci\u00f3n segura de la operaci\u00f3n.',
        Icons.hourglass_empty,
        Colors.blueGrey,
      ),
      EstadoControladorDescarga.cancelada => (
        'Descarga cancelada',
        'Puedes iniciar nuevamente la descarga.',
        Icons.cancel_outlined,
        Colors.blueGrey,
      ),
      EstadoControladorDescarga.limpiando => (
        'Limpiando archivos',
        'Eliminando archivos temporales.',
        Icons.cleaning_services_outlined,
        Colors.teal,
      ),
      EstadoControladorDescarga.error => (
        'No fue posible completar la descarga',
        _mensajeError(controlador.errorDescarga),
        Icons.error_outline,
        Colors.red.shade700,
      ),
    };

    final mostrarInicio =
        controlador.permiteDescarga &&
        !controlador.descargaActiva &&
        !controlador.tieneArchivoVerificado &&
        (estado == EstadoControladorDescarga.inicial ||
            estado == EstadoControladorDescarga.cancelada ||
            estado == EstadoControladorDescarga.error);

    final etiquetaInicio = switch (estado) {
      EstadoControladorDescarga.error => 'Reintentar descarga',
      EstadoControladorDescarga.cancelada => 'Descargar nuevamente',
      _ => 'Descargar actualizaci\u00f3n',
    };

    return Card(
      key: const ValueKey('panel_descarga_apk'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(icono, color: color, size: 36),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                titulo,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(descripcion, textAlign: TextAlign.center),
            if (estado == EstadoControladorDescarga.descargando &&
                progreso != null) ...[
              const SizedBox(height: 16),
              Text(
                '${progreso.porcentaje.toStringAsFixed(1)} %',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  color: Colors.teal.shade800,
                ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                key: const ValueKey('progreso_descarga_apk'),
                value: progreso.fraccion,
                semanticsLabel: 'Progreso de descarga',
                semanticsValue: '${progreso.porcentaje.toStringAsFixed(1)} %',
              ),
              const SizedBox(height: 12),
              Text(
                '${progreso.mebibytesRecibidos.toStringAsFixed(2)} '
                'de ${progreso.mebibytesTotales.toStringAsFixed(2)} MiB',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                progreso.mebibytesPorSegundo == null
                    ? 'Calculando velocidad...'
                    : '${progreso.mebibytesPorSegundo!.toStringAsFixed(2)} MiB/s',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                progreso.segundosRestantes == null
                    ? 'Calculando tiempo restante...'
                    : 'Tiempo restante aproximado: '
                          '${progreso.segundosRestantes!.ceil()} s',
                textAlign: TextAlign.center,
              ),
            ] else if (controlador.descargaActiva) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(
                semanticsLabel: 'Operaci\u00f3n de actualizaci\u00f3n en curso',
              ),
            ],
            if (mostrarInicio) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('iniciar_descarga_apk'),
                onPressed: habilitado && controlador.puedeIniciarDescarga
                    ? () {
                        unawaited(controlador.iniciarDescarga());
                      }
                    : null,
                icon: const Icon(Icons.download),
                label: Text(etiquetaInicio),
              ),
              if (habilitado && espera > 0)
                Text(
                  'Podr\u00e1s reintentar la descarga en $espera s.',
                  textAlign: TextAlign.center,
                ),
              if (habilitado &&
                  estado == EstadoControladorDescarga.error &&
                  espera == 0 &&
                  !controlador.puedeIniciarDescarga)
                const Text(
                  'Consulta nuevamente las actualizaciones.',
                  textAlign: TextAlign.center,
                ),
              if (!habilitado)
                const Text(
                  'La descarga segura a\u00fan no est\u00e1 habilitada.',
                  textAlign: TextAlign.center,
                ),
            ],
            if (controlador.puedeCancelarDescarga) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey('cancelar_descarga_apk'),
                onPressed: () {
                  controlador.cancelarDescarga();
                },
                icon: const Icon(Icons.close),
                label: const Text('Cancelar descarga'),
              ),
            ],
            if (controlador.instalacionOcupada) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(
                semanticsLabel: 'Preparando instalacion segura',
              ),
            ],
            if (controlador.mensajeInstalacion != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  controlador.mensajeInstalacion!,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            if (controlador.errorInstalacion != null) ...[
              const SizedBox(height: 12),
              Text(
                'No fue posible completar la instalacion.\n'
                '${controlador.errorInstalacion}',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.red.shade700),
              ),
            ],
            if (controlador.instalacionActiva ||
                controlador.errorInstalacion != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('recuperar_instalacion_apk'),
                onPressed: habilitado && !controlador.instalacionOcupada
                    ? () {
                        unawaited(controlador.recuperarInstalacion());
                      }
                    : null,
                icon: const Icon(Icons.refresh),
                label: const Text('Comprobar estado de instalacion'),
              ),
            ],
            if (controlador.puedeConfirmarInstalacion) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('confirmar_instalacion_apk'),
                onPressed: habilitado
                    ? () {
                        unawaited(controlador.confirmarInstalacion());
                      }
                    : null,
                icon: const Icon(Icons.verified_user),
                label: const Text('Confirmar instalacion en Android'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Android solicitara tu autorizacion '
                'antes de instalar la actualizacion.',
                textAlign: TextAlign.center,
              ),
            ],
            if (controlador.puedeCancelarInstalacion) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('cancelar_instalacion_apk'),
                onPressed: habilitado
                    ? () async {
                        final cancelar = await showDialog<bool>(
                          context: context,
                          builder: (contextoDialogo) {
                            return AlertDialog(
                              title: const Text('Cancelar instalacion'),
                              content: const Text(
                                'Se solicitara cancelar '
                                'la actualizacion pendiente. '
                                'No se solicitara borrar '
                                'los datos de la aplicacion.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(contextoDialogo).pop(false);
                                  },
                                  child: const Text('Continuar instalacion'),
                                ),
                                FilledButton(
                                  onPressed: () {
                                    Navigator.of(contextoDialogo).pop(true);
                                  },
                                  child: const Text('Cancelar instalacion'),
                                ),
                              ],
                            );
                          },
                        );

                        if (!context.mounted ||
                            cancelar != true ||
                            !controlador.puedeCancelarInstalacion) {
                          return;
                        }

                        await controlador.cancelarInstalacion();
                      }
                    : null,
                icon: const Icon(Icons.cancel_outlined),
                label: const Text('Cancelar instalacion pendiente'),
              ),
            ],
            if (controlador.tieneArchivoVerificado) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('instalar_actualizacion_apk'),
                onPressed: habilitado && controlador.puedeInstalar
                    ? () {
                        unawaited(controlador.instalarActualizacion());
                      }
                    : null,
                icon: const Icon(Icons.system_update),
                label: const Text('Instalar actualizacion'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Se comprobara la identidad y la integridad del APK '
                'antes de solicitar la instalacion a Android.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('descartar_descarga_apk'),
                onPressed: controlador.puedeDescartarDescarga
                    ? () {
                        unawaited(controlador.descartarDescarga());
                      }
                    : null,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Descartar archivo'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _mensajeError(TipoErrorControladorDescarga? error) {
    return switch (error) {
      TipoErrorControladorDescarga.almacenamiento =>
        'No fue posible consultar el almacenamiento.',
      TipoErrorControladorDescarga.espacioInsuficiente =>
        'No hay espacio suficiente. Libera almacenamiento e int\u00e9ntalo nuevamente.',
      TipoErrorControladorDescarga.conexion =>
        'No fue posible conectar con el servidor.',
      TipoErrorControladorDescarga.tiempoAgotado =>
        'Se agot\u00f3 el tiempo de espera de la descarga.',
      TipoErrorControladorDescarga.servidor =>
        'El servidor no pudo proporcionar el archivo.',
      TipoErrorControladorDescarga.transferencia =>
        'La transferencia no cumple las condiciones de seguridad.',
      TipoErrorControladorDescarga.escritura =>
        'No fue posible guardar el archivo temporal.',
      TipoErrorControladorDescarga.integridad =>
        'El archivo no super\u00f3 la comprobaci\u00f3n de integridad.',
      TipoErrorControladorDescarga.limpieza =>
        'No fue posible completar la limpieza de archivos temporales.',
      TipoErrorControladorDescarga.inesperado ||
      null => 'Ocurri\u00f3 un error inesperado durante la operaci\u00f3n.',
    };
  }
}
