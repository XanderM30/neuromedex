import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/sesion_persistente_service.dart';
import '../services/autorizacion_sesion_service.dart';

class ValidacionSesionScreen extends StatefulWidget {
  const ValidacionSesionScreen({super.key});

  @override
  State<ValidacionSesionScreen> createState() => _ValidacionSesionScreenState();
}

class _ValidacionSesionScreenState extends State<ValidacionSesionScreen> {
  final _servicio = AutorizacionSesionService.instancia;

  ResultadoSesionPersistente? _resultado;

  bool _validando = true;
  bool _cerrando = false;

  String? _error;

  int _generacion = 0;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _validar();
      }
    });
  }

  Future<void> _validar() async {
    if (_cerrando || _servicio.cierrePendiente) return;

    final generacion = ++_generacion;

    setState(() {
      _validando = true;
      _resultado = null;
      _error = null;
    });

    final resultado = await _servicio.validar();

    if (!mounted ||
        generacion != _generacion ||
        _servicio.cierrePendiente ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    if (resultado.autorizada) {
      final usuario = FirebaseAuth.instance.currentUser;

      if (usuario != null &&
          usuario.uid == resultado.uid &&
          _servicio.permite(usuario.uid) &&
          usuario.emailVerified) {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil('/main', (route) => false);

        return;
      }

      setState(() {
        _validando = false;
        _resultado = const ResultadoSesionPersistente(
          estado: EstadoSesionPersistente.invalida,
          mensaje: 'La sesi\u00f3n cambi\u00f3 durante la validaci\u00f3n.',
        );
      });

      return;
    }

    if (resultado.estado == EstadoSesionPersistente.sinSesion &&
        FirebaseAuth.instance.currentUser == null) {
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (route) => false);

      return;
    }

    setState(() {
      _resultado = resultado;
      _validando = false;
    });
  }

  Future<void> _cerrarSesion() async {
    if (_cerrando || _validando) return;

    ++_generacion;

    setState(() {
      _cerrando = true;
      _error = null;
    });

    try {
      await _servicio.cerrarSesion();

      // El navegador global confirma el destino final.
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _cerrando = false;
        _error =
            'No fue posible cerrar la sesi\u00f3n. '
            'Int\u00e9ntalo nuevamente.';
      });
    }
  }

  @override
  void dispose() {
    ++_generacion;
    super.dispose();
  }

  IconData get _icono {
    switch (_resultado?.estado) {
      case EstadoSesionPersistente.correoNoVerificado:
        return Icons.mark_email_unread_outlined;

      case EstadoSesionPersistente.invalida:
        return Icons.lock_outline;

      case EstadoSesionPersistente.noDisponible:
        return Icons.cloud_off_outlined;

      default:
        return Icons.health_and_safety_outlined;
    }
  }

  String get _titulo {
    if (_validando) {
      return 'Validando tu sesi\u00f3n...';
    }

    if (_cerrando) {
      return 'Cerrando sesi\u00f3n...';
    }

    switch (_resultado?.estado) {
      case EstadoSesionPersistente.correoNoVerificado:
        return 'Verifica tu correo';

      case EstadoSesionPersistente.invalida:
        return 'Sesi\u00f3n no autorizada';

      default:
        return 'No se pudo validar tu sesi\u00f3n';
    }
  }

  @override
  Widget build(BuildContext context) {
    final ocupado = _validando || _cerrando;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.black, Colors.teal.shade900],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 100,
                        height: 100,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.teal.shade400,
                        ),
                        child: Icon(_icono, color: Colors.white, size: 48),
                      ),

                      const SizedBox(height: 24),

                      Text(
                        'NeuroMedX',
                        style: GoogleFonts.lobster(
                          color: Colors.white,
                          fontSize: 40,
                        ),
                      ),

                      const SizedBox(height: 36),

                      if (ocupado) ...[
                        const CircularProgressIndicator(
                          color: Colors.tealAccent,
                        ),
                        const SizedBox(height: 24),
                      ],

                      Text(
                        _titulo,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      const SizedBox(height: 12),

                      Text(
                        ocupado
                            ? 'Estableciendo una conexi\u00f3n segura.'
                            : _resultado?.mensaje ??
                                  'Int\u00e9ntalo nuevamente.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          color: Colors.white70,
                          fontSize: 14,
                          height: 1.5,
                        ),
                      ),

                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      ],

                      if (!ocupado) ...[
                        const SizedBox(height: 28),

                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _validar,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Reintentar'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 12),

                        TextButton(
                          onPressed: _cerrarSesion,
                          child: const Text(
                            'Cerrar sesi\u00f3n',
                            style: TextStyle(color: Colors.tealAccent),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
