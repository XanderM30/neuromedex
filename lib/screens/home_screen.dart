import '../widgets/ruta_privada.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/home_controller.dart';
import 'geolocation_screen.dart';
import '../widgets/campana_notificaciones.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  // ============================================================
  // CONTROLADORES
  // ============================================================

  final TextEditingController _symptomController = TextEditingController();

  late final HomeController _homeController;

  // ============================================================
  // ANIMACIONES
  // ============================================================

  late AnimationController _gradientController;
  late Animation<Color?> _backgroundAnimation;

  late AnimationController _greetingController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  // ============================================================
  // INICIALIZACIÓN
  // ============================================================

  @override
  void initState() {
    super.initState();

    _homeController = HomeController();

    _gradientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..repeat(reverse: true);

    _backgroundAnimation = ColorTween(
      begin: Colors.white,
      end: Colors.teal.shade50,
    ).animate(_gradientController);

    _greetingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
          CurvedAnimation(parent: _greetingController, curve: Curves.easeOut),
        );

    _fadeAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(_greetingController);

    _greetingController.forward();
  }

  // ============================================================
  // LIBERAR RECURSOS
  // ============================================================

  @override
  void dispose() {
    _gradientController.dispose();
    _greetingController.dispose();
    _symptomController.dispose();
    _homeController.dispose();

    super.dispose();
  }

  // ============================================================
  // SOLICITAR ANÁLISIS AL CONTROLADOR
  // ============================================================

  void _analyzeSymptoms() {
    FocusScope.of(context).unfocus();

    _homeController.analyzeSymptoms(_symptomController.text);
  }

  // ============================================================
  // ENTRADA DE SÍNTOMAS
  // ============================================================

  Widget buildSymptomInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.teal.shade100,
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _symptomController,
                  enabled: !_homeController.isAnalyzing,
                  maxLength: 2000,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: 'Describe tus síntomas...',
                    counterText: '',
                    prefixIcon: const Icon(Icons.search, color: Colors.teal),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _homeController.isAnalyzing ? null : _analyzeSymptoms,

            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.teal.shade600,
              disabledBackgroundColor: Colors.teal.shade300,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(25),
              ),
              elevation: 8,
              shadowColor: Colors.teal.withValues(alpha: 0.4),
            ),

            child: _homeController.isAnalyzing
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      ),

                      const SizedBox(width: 12),

                      Text(
                        'Analizando...',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  )
                : Text(
                    'Analizar síntomas',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  // ============================================================
  // TARJETA DE RESULTADOS
  // ============================================================

  Widget _buildResultCard() {
    final isAlert = _homeController.isAlert;

    final primaryColor = isAlert ? Colors.red.shade800 : Colors.teal.shade800;

    final backgroundColor = isAlert ? Colors.red.shade50 : Colors.teal.shade50;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isAlert ? Colors.red.shade300 : Colors.teal.shade100,
        ),
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isAlert
                    ? Icons.warning_amber_rounded
                    : Icons.health_and_safety_outlined,
                color: primaryColor,
                size: 28,
              ),

              const SizedBox(width: 10),

              Expanded(
                child: Text(
                  isAlert ? 'Alerta de salud' : 'Resultado del análisis',
                  style: GoogleFonts.poppins(
                    color: primaryColor,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),

              IconButton(
                tooltip: 'Cerrar resultado',
                onPressed: _homeController.isAnalyzing
                    ? null
                    : _homeController.clearResults,
                icon: Icon(Icons.close, color: primaryColor),
              ),
            ],
          ),

          const SizedBox(height: 12),

          SelectableText(
            _homeController.predictionResult,
            style: GoogleFonts.poppins(
              fontSize: 14,
              height: 1.6,
              color: isAlert ? Colors.red.shade900 : Colors.grey.shade800,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // RECOMENDACIONES DE SALUD
  // ============================================================

  final List<String> testTips = [
    'Bebe suficiente agua todos los días',
    'Realiza estiramientos por la mañana',
    'Duerme al menos 7 horas',
    'Evita el exceso de azúcar',
    'Camina 30 minutos diarios',
    'Incluye frutas y verduras en tu dieta',
    'Lávate las manos con frecuencia',
    'Practica técnicas de relajación',
    'Mantén una postura correcta',
    'Consulta a tu médico regularmente',
    'Usa protector solar al salir',
    'Evita el consumo excesivo de alcohol',
    'Realiza chequeos médicos anuales',
  ];

  // ============================================================
  // CARRUSEL DE RECOMENDACIONES
  // ============================================================

  Widget buildTipsCarousel() {
    return CarouselSlider(
      options: CarouselOptions(
        height: 120,
        autoPlay: true,
        enlargeCenterPage: true,
        viewportFraction: 0.85,
      ),

      items: testTips.map((tip) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 5),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.teal.shade300,
            borderRadius: BorderRadius.circular(15),
          ),

          child: Center(
            child: Text(
              tip,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w500,
                fontSize: 20,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        );
      }).toList(),
    );
  }

  // ============================================================
  // TARJETA DE GEOLOCALIZACIÓN
  // ============================================================

  Widget _buildMisMedicosCard() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(25),
      elevation: 5,
      shadowColor: Colors.teal.withValues(alpha: 0.3),
      child: InkWell(
        borderRadius: BorderRadius.circular(25),
        onTap: () {
          Navigator.pushNamed(context, '/mis-medicos');
        },
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.medical_services_outlined,
                  color: Colors.teal.shade700,
                  size: 35,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mis médicos',
                      style: GoogleFonts.poppins(
                        color: Colors.teal.shade800,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Solicitudes, vinculaciones y permisos',
                      style: GoogleFonts.poppins(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.teal.shade600,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideollamadasCard() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(25),
      elevation: 5,
      shadowColor: Colors.teal.withValues(alpha: 0.3),
      child: InkWell(
        borderRadius: BorderRadius.circular(25),
        onTap: () {
          Navigator.pushNamed(context, '/videollamadas');
        },
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.video_call_outlined,
                  color: Colors.teal.shade700,
                  size: 35,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Videollamadas',
                      style: GoogleFonts.poppins(
                        color: Colors.teal.shade800,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Consulta con tus médicos autorizados',
                      style: GoogleFonts.poppins(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.teal.shade600,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGeolocationCard() {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(25),
      elevation: 5,
      shadowColor: Colors.teal.withValues(alpha: 0.3),

      child: InkWell(
        borderRadius: BorderRadius.circular(25),

        onTap: () {
          Navigator.push(
            context,
            RutaPrivada(builder: (_) => const GeolocationScreen()),
          );
        },

        child: Padding(
          padding: const EdgeInsets.all(20),

          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(18),
                ),

                child: Icon(
                  Icons.location_on_outlined,
                  color: Colors.teal.shade700,
                  size: 35,
                ),
              ),

              const SizedBox(width: 15),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Geolocalización',
                      style: GoogleFonts.poppins(
                        color: Colors.teal.shade800,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      'Consulta tu ubicación actual',
                      style: GoogleFonts.poppins(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),

              Icon(
                Icons.arrow_forward_ios_rounded,
                color: Colors.teal.shade600,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ============================================================
  // TARJETA DEL ASISTENTE DE SALUD
  // ============================================================

  Widget _buildHealthAssistantCard() {
    return Container(
      padding: const EdgeInsets.all(20),

      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.teal.shade600, Colors.teal.shade800],
        ),
        borderRadius: BorderRadius.circular(25),
        boxShadow: [
          BoxShadow(
            color: Colors.teal.withValues(alpha: 0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),

      child: Row(
        children: [
          const Icon(Icons.health_and_safety, color: Colors.white, size: 50),

          const SizedBox(width: 15),

          Expanded(
            child: Text(
              'Asistente de salud con IA\n'
              'Orientación experimental de síntomas',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // AVISO MÉDICO
  // ============================================================

  Widget _buildMedicalNotice() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),

      child: Text(
        'Tus síntomas se enviarán al servidor para su análisis. '
        'Herramienta experimental de orientación. '
        'No sustituye una consulta médica. '
        'Ante una emergencia, llama al 911.',
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(
          fontSize: 11,
          color: Colors.grey.shade700,
          height: 1.5,
        ),
      ),
    );
  }

  // ============================================================
  // INTERFAZ PRINCIPAL
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        centerTitle: true,
        actions: const [CampanaNotificaciones()],

        title: Text(
          'NeuroMedX',
          style: GoogleFonts.lobster(
            fontSize: 32,
            fontWeight: FontWeight.bold,
            color: Colors.teal.shade800,
          ),
        ),
      ),

      body: AnimatedBuilder(
        animation: _backgroundAnimation,

        child: ListenableBuilder(
          listenable: _homeController,

          builder: (context, child) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),

              child: Column(
                children: [
                  const SizedBox(height: 5),

                  // Tarjeta principal de IA.
                  FadeTransition(
                    opacity: _fadeAnimation,

                    child: SlideTransition(
                      position: _slideAnimation,
                      child: _buildHealthAssistantCard(),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Entrada de síntomas.
                  buildSymptomInput(),

                  // Aviso médico.
                  _buildMedicalNotice(),

                  // Resultado del servidor.
                  if (_homeController.predictionResult.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    _buildResultCard(),
                  ],

                  const SizedBox(height: 20),

                  // Geolocalización.
                  _buildMisMedicosCard(),

                  const SizedBox(height: 20),

                  _buildVideollamadasCard(),

                  const SizedBox(height: 20),

                  _buildGeolocationCard(),

                  const SizedBox(height: 20),

                  // Recomendaciones.
                  if (testTips.isNotEmpty) buildTipsCarousel(),

                  const SizedBox(height: 20),
                ],
              ),
            );
          },
        ),

        builder: (context, child) {
          return Container(
            width: double.infinity,
            height: double.infinity,
            color: _backgroundAnimation.value ?? Colors.white,
            child: child,
          );
        },
      ),
    );
  }
}
