import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'sintomas_controller.dart';

class HomeController extends ChangeNotifier {
  final SintomasController _sintomasController = SintomasController();

  final FlutterTts _flutterTts = FlutterTts();

  bool _isAnalyzing = false;
  bool _isDisposed = false;
  bool _isAlert = false;

  String _predictionResult = '';

  bool get isAnalyzing => _isAnalyzing;
  bool get isAlert => _isAlert;
  String get predictionResult => _predictionResult;

  late final Future<void> _ttsReady;

  HomeController() {
    _ttsReady = _initializeTts();
  }

  // ============================================================
  // CONFIGURACIÓN DE VOZ
  // ============================================================

  Future<void> _initializeTts() async {
    try {
      await _flutterTts.setLanguage('es-MX');
      await _flutterTts.setSpeechRate(0.5);
      await _flutterTts.setVolume(1.0);
      await _flutterTts.setPitch(1.0);
    } catch (_) {
      debugPrint('No se pudo configurar la voz.');
    }
  }

  Future<void> _stopVoice() async {
    try {
      await _flutterTts.stop();
    } catch (_) {
      debugPrint('No se pudo detener la voz.');
    }
  }

  Future<void> _speak(String text) async {
    try {
      await _ttsReady;

      if (_isDisposed || text.isEmpty) return;

      await _flutterTts.speak(text);
    } catch (_) {
      debugPrint('Error de reproducción de voz.');
    }
  }

  // ============================================================
  // ACTUALIZACIÓN DE ESTADOS
  // ============================================================

  void _notify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  // ============================================================
  // ANÁLISIS DE SÍNTOMAS MEDIANTE FASTAPI
  // ============================================================

  Future<void> analyzeSymptoms(String text) async {
    if (_isAnalyzing || _isDisposed) return;

    final texto = text.trim();

    if (texto.isEmpty || texto.length > 2000) {
      _predictionResult = texto.isEmpty
          ? 'Describe tus síntomas primero.'
          : 'La descripción no debe superar los 2000 caracteres.';

      _isAlert = false;
      _notify();
      await _stopVoice();
      return;
    }

    _isAnalyzing = true;
    _isAlert = false;
    _predictionResult = '';

    _notify();

    try {
      await _stopVoice();

      if (_isDisposed) return;

      final resultado = await _sintomasController.analizarSintomas(texto);

      if (_isDisposed) return;

      _predictionResult = _formatResult(resultado);

      _notify();

      await _speak(_predictionResult);
    } catch (e) {
      if (_isDisposed) return;

      _isAlert = false;

      final detalle = e is Exception
          ? e.toString().replaceFirst('Exception: ', '')
          : 'Ocurrió un error inesperado.';

      _predictionResult =
          'No se pudo completar el análisis.\n\n'
          '$detalle\n\n'
          'Si presentas síntomas graves, busca atención '
          'médica inmediatamente.';
    } finally {
      if (!_isDisposed) {
        _isAnalyzing = false;
        _notify();
      }
    }
  }

  // ============================================================
  // INTERPRETACIÓN DE RESULTADOS
  // ============================================================

  String _formatResult(Map<String, dynamic> resultado) {
    final estado = resultado['estado']?.toString() ?? '';

    final advertencia = resultado['advertencia']?.toString() ?? '';

    final alarmas = resultado['alarmas'];
    final aclaracion = resultado['aclaracion'];

    final mensaje = StringBuffer();

    // Las alertas tienen prioridad sobre las sugerencias.

    _isAlert =
        estado == 'posible_emergencia' ||
        (alarmas is Map && alarmas['alarma_detectada'] == true);

    if (_isAlert) {
      mensaje.writeln(
        estado == 'posible_emergencia'
            ? 'POSIBLE EMERGENCIA'
            : 'ATENCIÓN MÉDICA URGENTE',
      );

      mensaje.writeln();

      mensaje.writeln(
        advertencia.isNotEmpty
            ? advertencia
            : 'Busca atención médica sin demora. '
                  'Si los síntomas son graves, llama al 911.',
      );

      return mensaje.toString().trim();
    }

    switch (estado) {
      case 'resultados_orientativos':
        mensaje.writeln('Resultados orientativos:');
        mensaje.writeln();

        final resultados = resultado['resultados'];

        if (resultados is List && resultados.isNotEmpty) {
          for (final item in resultados) {
            if (item is Map && item['enfermedad'] != null) {
              mensaje.writeln('• ${item['enfermedad']}');
            }
          }
        } else {
          mensaje.writeln('No hay resultados disponibles.');
        }
        break;

      case 'manifestaciones_contradictorias':
        mensaje.writeln(
          'Se encontraron síntomas contradictorios. '
          'Revisa tu descripción.',
        );
        break;

      case 'sin_manifestaciones_positivas':
        mensaje.writeln(
          'No se reconocieron síntomas presentes. '
          'Describe cómo te sientes.',
        );
        break;

      case 'fuera_del_rango_evaluado':
        mensaje.writeln(
          'La descripción supera el rango evaluado '
          'por el modelo experimental. '
          'Consulta a un profesional de salud.',
        );
        break;

      case 'requiere_aclaracion':
      case 'combinacion_desconocida':
        mensaje.writeln(
          aclaracion is Map
              ? aclaracion['mensaje']?.toString() ??
                    'No fue posible completar el análisis.'
              : 'No fue posible completar el análisis.',
        );

        if (aclaracion is Map && aclaracion['texto_pendiente'] != null) {
          mensaje.writeln();

          mensaje.writeln(
            'Información por aclarar: '
            '${aclaracion['texto_pendiente']}',
          );
        }
        break;

      case 'sin_resultados_sobre_umbral':
        mensaje.writeln(
          'No se encontraron resultados suficientes. '
          'Esto no descarta ninguna enfermedad.',
        );
        break;

      default:
        mensaje.writeln('No fue posible interpretar el resultado.');
    }

    mensaje.writeln();

    mensaje.writeln(
      advertencia.isNotEmpty
          ? advertencia
          : 'Modelo experimental. Los resultados no '
                'constituyen un diagnóstico médico ni '
                'descartan enfermedades.',
    );

    return mensaje.toString().trim();
  }

  // ============================================================
  // LIMPIAR RESULTADOS
  // ============================================================

  void clearResults() {
    if (_isDisposed || _isAnalyzing) return;

    _predictionResult = '';
    _isAlert = false;

    _stopVoice();
    _notify();
  }

  // ============================================================
  // LIBERAR RECURSOS
  // ============================================================

  @override
  void dispose() {
    _isDisposed = true;

    _stopVoice();

    super.dispose();
  }
}
