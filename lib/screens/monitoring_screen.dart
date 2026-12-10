import '../widgets/ruta_privada.dart';
import '../controllers/pulsera_controller.dart';
import '../models/medicion_pulsera.dart';
import 'vinculacion_pulsera_screen.dart';

import 'package:flutter/material.dart';
import '../widgets/tarjeta_sincronizacion_pulsera.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class HealthRecord {
  final String type;
  final int value;
  final DateTime date;

  HealthRecord({required this.type, required this.value, required this.date});
}

class MonitoringScreen extends StatefulWidget {
  final PulseraController controller;

  const MonitoringScreen({super.key, required this.controller});

  @override
  State<MonitoringScreen> createState() => _MonitoringScreenState();
}

class _MonitoringScreenState extends State<MonitoringScreen> {
  MedicionPulsera? _ultimaProcesada;

  final List<double> heartHistory = [];
  final List<HealthRecord> records = [];

  MedicionPulsera? get _medicion {
    final controller = widget.controller;

    if (controller.cerrado || !controller.recibiendo) {
      return null;
    }

    return controller.medicion;
  }

  bool get connected =>
      !widget.controller.cerrado && widget.controller.conectado;

  String get connectionMessage => widget.controller.cerrado
      ? 'Sesión Bluetooth finalizada'
      : widget.controller.descripcionEstado;

  double? get heartRate {
    final m = _medicion;

    if (m == null ||
        !m.contactoEstable ||
        !m.calidadOptica ||
        !m.bpmValida ||
        m.posibleArtefacto ||
        m.datosSimulados) {
      return null;
    }

    return m.frecuenciaCardiaca;
  }

  int? get spo2 {
    final m = _medicion;

    if (m == null ||
        !m.contactoEstable ||
        !m.calidadOptica ||
        !m.spo2Valida ||
        m.posibleArtefacto ||
        m.datosSimulados) {
      return null;
    }

    return m.spo2;
  }

  DateTime? get lastUpdate => _medicion?.fechaRecepcion;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_actualizarMediciones);
  }

  void _actualizarMediciones() {
    if (!mounted) return;

    setState(() {
      if (widget.controller.cerrado) {
        heartHistory.clear();
        records.clear();
        _ultimaProcesada = null;
        return;
      }

      final m = _medicion;

      if (m == null) {
        heartHistory.clear();
        _ultimaProcesada = null;
        return;
      }

      if (identical(m, _ultimaProcesada)) return;

      _ultimaProcesada = m;

      final bpm = heartRate;

      if (bpm != null) {
        heartHistory.add(bpm);

        if (heartHistory.length > 30) {
          heartHistory.removeAt(0);
        }
      }
    });
  }

  Color getHeartColor() {
    return heartRate == null ? Colors.grey : Colors.teal.shade700;
  }

  String getStatus() {
    if (!connected) return 'Pulsera desconectada';
    if (_medicion == null) return 'Esperando mediciones';
    if (heartRate == null) return 'Lectura no disponible';
    return 'Lectura recibida';
  }

  @override
  void dispose() {
    widget.controller.removeListener(_actualizarMediciones);
    super.dispose();
  }

  // TARJETAS

  Widget buildCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.withValues(alpha: 0.2),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: Colors.teal.shade700,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  // ESTADO DE CONEXIÓN

  bool _abriendoVinculacion = false;

  Future<void> abrirVinculacionPulsera() async {
    final controller = widget.controller;

    if (_abriendoVinculacion || controller.cerrado) return;

    _abriendoVinculacion = true;

    try {
      await Navigator.of(context).push<void>(
        RutaPrivada(
          builder: (context) => ListenableBuilder(
            listenable: controller,
            builder: (context, _) => PopScope(
              canPop: !controller.ocupado || controller.cerrado,
              child: VinculacionPulseraScreen(controller: controller),
            ),
          ),
        ),
      );
    } finally {
      _abriendoVinculacion = false;
    }
  }

  Widget buildConnectionStatus() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
          color: connected ? Colors.green : Colors.red,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            connectionMessage,
            style: GoogleFonts.poppins(
              color: connected ? Colors.green : Colors.red,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  // FRECUENCIA CARDÍACA

  Widget buildHeartRate() {
    return Column(
      children: [
        Icon(Icons.favorite, color: getHeartColor(), size: 50),
        Text(
          heartRate == null ? "-- BPM" : "${heartRate!.toStringAsFixed(1)} BPM",
          style: GoogleFonts.poppins(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: getHeartColor(),
          ),
        ),
        Text(getStatus(), style: GoogleFonts.poppins(color: Colors.grey)),
      ],
    );
  }

  // OXÍGENO

  Widget buildSpO2() {
    return Column(
      children: [
        const Icon(Icons.air, color: Colors.blue, size: 45),
        Text(
          spo2 == null ? "-- %" : "$spo2 %",
          style: GoogleFonts.poppins(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: Colors.blue,
          ),
        ),
        const Text("Saturación de oxígeno"),
      ],
    );
  }

  // MOVIMIENTO

  Widget buildMovement() {
    final m = _medicion;
    final valido = m?.movimientoValido == true;

    return Column(
      children: [
        Icon(Icons.directions_walk, size: 42, color: Colors.teal.shade700),
        const SizedBox(height: 10),
        Text(
          valido ? m!.nombreMovimiento : 'Sin datos',
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: Colors.teal.shade700,
          ),
        ),
        const Divider(),
        _filaMedicion(
          'Aceleración',
          valido && m?.aceleracion != null
              ? '${m!.aceleracion!.toStringAsFixed(3)} g'
              : '--',
        ),
        _filaMedicion(
          'Velocidad angular',
          valido && m?.velocidadAngular != null
              ? '${m!.velocidadAngular!.toStringAsFixed(1)} °/s'
              : '--',
        ),
      ],
    );
  }

  Widget _filaMedicion(String nombre, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(nombre, style: GoogleFonts.poppins(fontSize: 13)),
          ),
          Text(valor, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _indicadorCalidad(String nombre, bool? estado) {
    final color = estado == null
        ? Colors.grey
        : estado
        ? Colors.green.shade700
        : Colors.orange.shade800;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(
            estado == null
                ? Icons.remove_circle_outline
                : estado
                ? Icons.check_circle_outline
                : Icons.info_outline,
            color: color,
            size: 21,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(nombre, style: GoogleFonts.poppins(fontSize: 13)),
          ),
          Text(
            estado == null
                ? '--'
                : estado
                ? 'Sí'
                : 'No',
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget buildQuality() {
    final m = _medicion;

    return Column(
      children: [
        _indicadorCalidad('Contacto estable', m?.contactoEstable),
        _indicadorCalidad('Calidad óptica válida', m?.calidadOptica),
        _indicadorCalidad(
          'Reposo estable',
          m?.movimientoValido == true ? m!.reposoEstable : null,
        ),
        _indicadorCalidad(
          'Sin artefactos detectados',
          m == null ? null : !m.posibleArtefacto,
        ),
        const Divider(),
        const Text(
          'Prototipo experimental. Las mediciones no '
          'constituyen un diagnóstico clínico.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
  }

  // AGREGAR REGISTROS MANUALES

  void showAddRecordDialog(String type) {
    if (widget.controller.cerrado) return;

    final controller = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            "Agregar ${type == "glucosa" ? "Glucosa" : "Ritmo Cardíaco"}",
          ),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(hintText: "Ingresa valor"),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancelar"),
            ),
            ElevatedButton(
              onPressed: () {
                final value = int.tryParse(controller.text);

                if (value != null &&
                    value > 0 &&
                    mounted &&
                    !widget.controller.cerrado) {
                  setState(() {
                    records.add(
                      HealthRecord(
                        type: type,
                        value: value,
                        date: DateTime.now(),
                      ),
                    );
                  });

                  Navigator.pop(context);
                }
              },
              child: const Text("Guardar"),
            ),
          ],
        );
      },
    );
  }

  // EXPORTAR PDF

  Future<void> exportToPDF() async {
    if (widget.controller.cerrado) return;

    final pdf = pw.Document();

    final glucosa = records.where((r) => r.type == "glucosa").toList();
    final ritmo = records.where((r) => r.type == "ritmo").toList();

    pdf.addPage(
      pw.MultiPage(
        margin: const pw.EdgeInsets.all(24),
        build: (context) => [
          pw.Center(
            child: pw.Text(
              "NeuroMedX - Reporte de Salud",
              style: pw.TextStyle(
                fontSize: 24,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.teal,
              ),
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Center(
            child: pw.Text(
              "Fecha: ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}",
              style: const pw.TextStyle(fontSize: 12),
            ),
          ),
          pw.Divider(),

          pw.Text(
            "Frecuencia Cardíaca Actual",
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            "${heartRate?.toStringAsFixed(1) ?? 'Sin datos'} BPM\nEstado: ${getStatus()}",
          ),
          pw.SizedBox(height: 10),

          pw.Text("SpO2: ${spo2 ?? 'Sin datos'} %"),
          pw.Text(
            "Mediciones experimentales. "
            "No constituyen un diagnóstico clínico.",
          ),

          pw.SizedBox(height: 20),
          pw.Text(
            "Historial de Glucosa",
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),

          ...glucosa.map(
            (g) => pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 4),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.teal50,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("${g.value} mg/dL"),
                  pw.Text("${g.date.day}/${g.date.month}"),
                ],
              ),
            ),
          ),

          pw.SizedBox(height: 20),
          pw.Text(
            "Historial de Ritmo Cardíaco",
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),

          ...ritmo.map(
            (r) => pw.Container(
              margin: const pw.EdgeInsets.symmetric(vertical: 4),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfColors.teal50,
                borderRadius: pw.BorderRadius.circular(8),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("${r.value} BPM"),
                  pw.Text("${r.date.day}/${r.date.month}"),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    await Printing.layoutPdf(onLayout: (format) async => pdf.save());
  }

  // LISTA DE HISTORIAL

  Widget buildRecordList(String type) {
    final filtered = records.where((r) => r.type == type).toList().reversed;

    return Column(
      children: filtered.map((record) {
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.teal.shade50,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "${record.value} ${type == "glucosa" ? "mg/dL" : "BPM"}",
                style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
              ),
              Text(
                "${record.date.day}/${record.date.month}",
                style: GoogleFonts.poppins(color: Colors.grey),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // SECCIONES MANUALES

  Widget buildGlucoseSection() {
    return buildCard(
      title: "Nivel de Azúcar",
      child: Column(
        children: [
          ElevatedButton(
            onPressed: () => showAddRecordDialog("glucosa"),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
            child: const Text("Agregar registro"),
          ),
          const SizedBox(height: 10),
          buildRecordList("glucosa"),
        ],
      ),
    );
  }

  Widget buildHeartManualSection() {
    return buildCard(
      title: "Registro de Ritmo Cardíaco",
      child: Column(
        children: [
          ElevatedButton(
            onPressed: () => showAddRecordDialog("ritmo"),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
            child: const Text("Agregar registro"),
          ),
          const SizedBox(height: 10),
          buildRecordList("ritmo"),
        ],
      ),
    );
  }

  // HISTORIAL EN TIEMPO REAL

  Widget buildHistory() {
    if (heartHistory.isEmpty) {
      return const Text("Esperando nuevas mediciones...");
    }

    return SizedBox(
      height: 100,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: heartHistory.map((value) {
          return Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              height: (value / 220 * 100).clamp(0, 100).toDouble(),
              decoration: BoxDecoration(
                color: Colors.teal,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // INTERFAZ

  @override
  Widget build(BuildContext context) {
    if (widget.controller.cerrado) {
      return const Scaffold(
        body: Center(child: Text('La sesión de monitoreo ha finalizado.')),
      );
    }

    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: Text(
          "Monitoreo de Salud",
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              FilledButton.icon(
                onPressed: widget.controller.cerrado
                    ? null
                    : abrirVinculacionPulsera,
                icon: const Icon(Icons.bluetooth),
                label: Text(
                  connected
                      ? 'Administrar pulsera'
                      : 'Agregar pulsera NeuroMedX',
                ),
              ),
              const SizedBox(height: 12),

              buildConnectionStatus(),

              if (lastUpdate != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    "Última actualización: "
                    "${lastUpdate!.hour.toString().padLeft(2, '0')}:"
                    "${lastUpdate!.minute.toString().padLeft(2, '0')}:"
                    "${lastUpdate!.second.toString().padLeft(2, '0')}",
                    style: GoogleFonts.poppins(
                      color: Colors.grey,
                      fontSize: 12,
                    ),
                  ),
                ),

              const SizedBox(height: 10),

              ElevatedButton.icon(
                onPressed: widget.controller.cerrado ? null : exportToPDF,
                icon: const Icon(Icons.picture_as_pdf),
                label: const Text("Exportar PDF"),
              ),

              const SizedBox(height: 12),

              TarjetaSincronizacionPulsera(controller: widget.controller),

              const SizedBox(height: 12),

              buildCard(
                title: "Frecuencia Cardíaca (Tiempo Real)",
                child: buildHeartRate(),
              ),

              buildCard(title: "Oxígeno en Sangre (SpO2)", child: buildSpO2()),

              buildCard(
                title: "Movimiento de la Pulsera",
                child: buildMovement(),
              ),

              buildCard(title: 'Calidad de medición', child: buildQuality()),

              buildGlucoseSection(),

              buildHeartManualSection(),

              buildCard(
                title: "Historial cardíaco reciente",
                child: buildHistory(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
