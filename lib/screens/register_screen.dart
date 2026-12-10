import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../controllers/register_controller.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen>
    with SingleTickerProviderStateMixin {
  final RegisterController _registerController = RegisterController();

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  String? _errorMessage;

  bool _isLoading = false;
  bool _verificationPending = false;

  late AnimationController _controller;
  late Animation<double> _fadeAnimation;

  // ============================================================
  // INICIALIZACION
  // ============================================================

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..forward();

    _fadeAnimation = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  // ============================================================
  // VERIFICAR CONECTIVIDAD
  // ============================================================

  Future<void> _comprobarInternet() async {
    final resultado = await Connectivity().checkConnectivity();

    if (resultado.contains(ConnectivityResult.none)) {
      throw Exception('No hay conexión a Internet.');
    }
  }

  // ============================================================
  // 1. REGISTRAR PACIENTE
  // ============================================================

  Future<void> _register() async {
    if (_isLoading) return;

    final nombre = _nameController.text.trim();
    final apellido = _lastNameController.text.trim();
    final correo = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmar = _confirmController.text;

    if (nombre.isEmpty ||
        apellido.isEmpty ||
        correo.isEmpty ||
        password.isEmpty ||
        confirmar.isEmpty) {
      setState(() {
        _errorMessage = 'Todos los campos son obligatorios.';
      });
      return;
    }

    if (password != confirmar) {
      setState(() {
        _errorMessage = 'Las contraseñas no coinciden.';
      });
      return;
    }

    setState(() {
      _errorMessage = null;
      _isLoading = true;
    });

    try {
      await _comprobarInternet();

      final resultado = await _registerController.registrarPaciente(
        nombre: nombre,
        apellido: apellido,
        correo: correo,
        password: password,
      );

      if (!mounted) return;

      if (resultado['estado'] == 'verificacion_pendiente') {
        setState(() {
          _verificationPending = true;
          _passwordController.clear();
          _confirmController.clear();
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Correo de verificación enviado.'),
            backgroundColor: Colors.green,
          ),
        );
      } else if (resultado['estado'] == 'correcto') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(resultado['mensaje'] ?? 'Registro completado.'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // ============================================================
  // 2. CONFIRMAR VERIFICACION DEL CORREO
  // ============================================================

  Future<void> _confirmarVerificacion() async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _comprobarInternet();

      final resultado = await _registerController.confirmarVerificacion(
        nombre: _nameController.text.trim(),
        apellido: _lastNameController.text.trim(),
      );

      if (!mounted) return;

      if (resultado['estado'] == 'verificacion_pendiente') {
        setState(() {
          _errorMessage = resultado['mensaje'];
        });
        return;
      }

      if (resultado['estado'] == 'correcto') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(resultado['mensaje'] ?? 'Registro completado.'),
            backgroundColor: Colors.green,
          ),
        );

        Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // ============================================================
  // 3. REENVIAR CORREO DE VERIFICACION
  // ============================================================

  Future<void> _reenviarVerificacion() async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _comprobarInternet();

      await _registerController.reenviarVerificacion();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Correo de verificación reenviado.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  // ============================================================
  // LIBERAR RECURSOS
  // ============================================================

  @override
  void dispose() {
    _controller.dispose();

    _nameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();

    super.dispose();
  }

  // ============================================================
  // CONSTRUCCION PRINCIPAL
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: AnimatedBuilder(
        animation: _fadeAnimation,
        builder: (context, child) {
          return Opacity(
            opacity: _fadeAnimation.value,
            child: Container(
              width: double.infinity,
              height: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black, Colors.teal.shade900],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: size.height),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 40),

                      // LOGO
                      _buildLogo(),

                      const SizedBox(height: 20),

                      // TITULO DINAMICO
                      Text(
                        _verificationPending ? 'Verificación' : 'Registro',
                        style: GoogleFonts.lobster(
                          fontSize: 40,
                          color: Colors.white,
                          shadows: [
                            Shadow(
                              color: Colors.tealAccent.shade100,
                              offset: const Offset(2, 2),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 30),

                      // ALTERNAR FORMULARIO Y VERIFICACION
                      if (_verificationPending)
                        _buildPantallaVerificacion()
                      else
                        _buildFormulario(),

                      const SizedBox(height: 40),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // LOGO
  // ============================================================

  Widget _buildLogo() {
    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        color: Colors.teal.shade400,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.tealAccent.shade100.withAlpha(150),
            blurRadius: 20,
            spreadRadius: 5,
          ),
        ],
      ),
      child: const Center(
        child: Icon(
          Icons.medical_services_rounded,
          color: Colors.white,
          size: 50,
        ),
      ),
    );
  }

  // ============================================================
  // 4. FORMULARIO DE REGISTRO
  // ============================================================

  Widget _buildFormulario() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          _buildTextField(
            controller: _nameController,
            icon: Icons.person,
            hint: 'Nombre',
          ),

          const SizedBox(height: 15),

          _buildTextField(
            controller: _lastNameController,
            icon: Icons.person_outline,
            hint: 'Apellido',
          ),

          const SizedBox(height: 15),

          _buildTextField(
            controller: _emailController,
            icon: Icons.email,
            hint: 'Correo electrónico',
          ),

          const SizedBox(height: 15),

          _buildTextField(
            controller: _passwordController,
            icon: Icons.lock,
            hint: 'Contraseña',
            obscure: true,
          ),

          const SizedBox(height: 15),

          _buildTextField(
            controller: _confirmController,
            icon: Icons.lock_outline,
            hint: 'Confirmar contraseña',
            obscure: true,
          ),

          const SizedBox(height: 20),

          if (_errorMessage != null) _buildErrorMessage(),

          const SizedBox(height: 10),

          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _register,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade400,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _isLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text(
                      'Registrar',
                      style: TextStyle(fontSize: 18, color: Colors.white),
                    ),
            ),
          ),

          const SizedBox(height: 20),

          TextButton(
            onPressed: _isLoading ? null : () => Navigator.pop(context),
            child: Text(
              '¿Ya tienes cuenta? Inicia sesión',
              style: TextStyle(color: Colors.tealAccent.withAlpha(200)),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 5. PANTALLA DE VERIFICACION
  // ============================================================

  Widget _buildPantallaVerificacion() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          const Icon(
            Icons.mark_email_unread_rounded,
            color: Colors.tealAccent,
            size: 85,
          ),

          const SizedBox(height: 25),

          Text(
            'Verifica tu correo electrónico',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 21,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),

          const SizedBox(height: 20),

          Text(
            'Hemos enviado un enlace de verificación a:',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 15),
          ),

          const SizedBox(height: 12),

          Text(
            _emailController.text.trim(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.tealAccent,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 25),

          Text(
            'Abre tu correo electrónico, pulsa el enlace de '
            'verificación y después regresa a NeuroMedX.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withAlpha(190),
              fontSize: 14,
              height: 1.5,
            ),
          ),

          const SizedBox(height: 25),

          if (_errorMessage != null) _buildErrorMessage(),

          const SizedBox(height: 10),

          // CONFIRMAR VERIFICACION
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _isLoading ? null : _confirmarVerificacion,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.teal.shade400,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _isLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text(
                      'Ya verifiqué mi correo',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
            ),
          ),

          const SizedBox(height: 15),

          // REENVIAR CORREO
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _isLoading ? null : _reenviarVerificacion,
              icon: const Icon(
                Icons.mark_email_read_outlined,
                color: Colors.tealAccent,
              ),
              label: const Text(
                'Reenviar correo',
                style: TextStyle(color: Colors.tealAccent),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.tealAccent),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),

          const SizedBox(height: 15),

          TextButton(
            onPressed: _isLoading
                ? null
                : () {
                    Navigator.pushNamedAndRemoveUntil(
                      context,
                      '/login',
                      (route) => false,
                    );
                  },
            child: Text(
              'Volver al inicio de sesión',
              style: TextStyle(color: Colors.white.withAlpha(180)),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // 6. MENSAJES DE ERROR
  // ============================================================

  Widget _buildErrorMessage() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        _errorMessage!,
        style: const TextStyle(color: Colors.redAccent, fontSize: 14),
        textAlign: TextAlign.center,
      ),
    );
  }

  // ============================================================
  // 7. COMPONENTE VISUAL DE LOS CAMPOS
  // ============================================================

  Widget _buildTextField({
    required TextEditingController controller,
    required IconData icon,
    required String hint,
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: Colors.white.withAlpha(150)),
        filled: true,
        fillColor: Colors.teal.shade700.withAlpha(100),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        prefixIcon: Icon(icon, color: Colors.white),
      ),
    );
  }
}
