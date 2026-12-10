import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/medication_controller.dart';
import '../services/autorizacion_sesion_service.dart';
import 'recordatorios_medicacion_screen.dart';

class MedicationScreen extends StatefulWidget {
  const MedicationScreen({super.key});

  @override
  State<MedicationScreen> createState() => _MedicationScreenState();
}

class _MedicationScreenState extends State<MedicationScreen>
    with TickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();

  late final MedicationController _medicationController;

  late AnimationController _gradientController;
  late AnimationController _cardController;

  late Animation<Color?> _backgroundAnimation;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    _medicationController = MedicationController();
    _medicationController.addListener(_onControllerChanged);

    _setupAnimations();
    _cardController.forward();
  }

  void _onControllerChanged() {
    if (!mounted) return;

    setState(() {});

    if (!_medicationController.loading) {
      _cardController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _medicationController.removeListener(_onControllerChanged);
    _medicationController.dispose();

    _gradientController.dispose();
    _cardController.dispose();
    _controller.dispose();

    super.dispose();
  }

  void _setupAnimations() {
    _gradientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..repeat(reverse: true);

    _backgroundAnimation = ColorTween(
      begin: Colors.teal.shade100,
      end: Colors.teal.shade50,
    ).animate(_gradientController);

    _cardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );

    _fadeAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _cardController, curve: Curves.easeIn));

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _cardController, curve: Curves.easeOut));
  }

  // ============================================================
  // BÚSQUEDA
  // ============================================================

  Future<void> _buscarMedicamento() async {
    await _medicationController.buscarMedicamento(_controller.text);
  }

  // ============================================================
  // RESULTADOS
  // ============================================================

  Widget _buildSearchResults() {
    if (_medicationController.loading) {
      return Column(
        children: [
          const SizedBox(height: 30),
          const CircularProgressIndicator(color: Colors.teal),
          const SizedBox(height: 15),
          Text(
            'BETO está analizando el texto...',
            style: GoogleFonts.poppins(
              fontSize: 14,
              color: Colors.teal.shade800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Conectando con NeuroMedX',
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: Colors.teal.shade600,
            ),
          ),
        ],
      );
    }

    if (_medicationController.error != null) {
      return Card(
        color: Colors.red.shade50,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, color: Colors.red.shade700),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _medicationController.error!,
                  style: TextStyle(color: Colors.red.shade900),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!_medicationController.hasSearched) {
      return const SizedBox.shrink();
    }

    if (_medicationController.resultados.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.search_off, size: 42, color: Colors.teal.shade300),
            const SizedBox(height: 8),
            const Text(
              'No se detectaron medicamentos en el texto.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return Column(
      children: _medicationController.resultados.map((m) {
        final medicamento = m['medicamento'];
        final texto = m['texto'] ?? 'Sin nombre';
        final confianza = m['confianza'];

        final coincide = m['coincide_catalogo'] == true;

        final medicamentoId = m['medicamento_id'];
        final tipoCoincidencia = m['tipo_coincidencia'];
        final estadoCatalogo = m['estado_catalogo'];

        final double confianzaValor = confianza is num
            ? confianza.toDouble()
            : 0.0;

        return FadeTransition(
          opacity: _fadeAnimation,
          child: SlideTransition(
            position: _slideAnimation,
            child: Card(
              margin: const EdgeInsets.symmetric(vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.medication,
                          color: Colors.teal.shade700,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            medicamento?.toString() ?? texto.toString(),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    _buildInfoRow('Mención detectada', texto.toString()),
                    _buildInfoRow(
                      'Confianza BETO',
                      '${(confianzaValor * 100).toStringAsFixed(1)}%',
                    ),
                    _buildInfoRow(
                      'Coincidencia en catálogo',
                      coincide ? 'Sí' : 'No',
                    ),
                    if (medicamentoId != null)
                      _buildInfoRow(
                        'ID del medicamento',
                        medicamentoId.toString(),
                      ),
                    if (tipoCoincidencia != null)
                      _buildInfoRow(
                        'Tipo de coincidencia',
                        tipoCoincidencia.toString(),
                      ),
                    if (estadoCatalogo != null)
                      _buildInfoRow(
                        'Estado del catálogo',
                        estadoCatalogo.toString(),
                      ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: coincide
                            ? Colors.green.shade50
                            : Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        coincide
                            ? 'Medicamento identificado en el catálogo NeuroMedX.'
                            : 'Mención detectada, pero sin coincidencia confirmada en el catálogo.',
                        style: TextStyle(
                          fontSize: 12,
                          color: coincide
                              ? Colors.green.shade900
                              : Colors.orange.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildInfoRow(String titulo, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 155,
            child: Text(
              '$titulo:',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(child: Text(valor)),
        ],
      ),
    );
  }

  // ============================================================
  // INTERFAZ PRINCIPAL
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _gradientController,
      builder: (context, child) {
        return Scaffold(
          backgroundColor: _backgroundAnimation.value,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 20),
                  Column(
                    children: [
                      Text(
                        'Buscador inteligente',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal.shade800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Detección inteligente de medicamentos con BETO',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: Colors.teal.shade600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Escribe el texto que deseas analizar',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      color: Colors.teal.shade600,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _buscarMedicamento(),
                    decoration: InputDecoration(
                      hintText: 'Ej. Tomé paracetamol de 500 mg',
                      prefixIcon: const Icon(Icons.search, color: Colors.teal),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 18,
                        horizontal: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _controller.clear();
                          _medicationController.limpiar();
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _medicationController.loading
                          ? null
                          : _buscarMedicamento,
                      icon: const Icon(Icons.psychology),
                      label: const Text('Analizar con BETO'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.teal.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _buildSearchResults(),
                  const SizedBox(height: 20),
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.alarm_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: const Text('Recordatorios de medicacion'),
                      subtitle: const Text('Configura tus horarios diarios'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        final uid =
                            AutorizacionSesionService.instancia.uidAutorizado;

                        if (uid == null) return;

                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                RecordatoriosMedicacionScreen(uidEsperado: uid),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
