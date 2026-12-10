import 'widgets/ciclo_vida_actualizaciones.dart';
import 'theme/neuromedx_theme.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:neuromedex/screens/main_navigation.dart';
import 'screens/welcome_screen.dart';
import 'firebase_options.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/mis_medicos_screen.dart';
import 'screens/expediente_screen.dart';
import 'screens/mensajes_screen.dart';
import 'screens/notificaciones_screen.dart';
import 'screens/reportes_screen.dart';
import 'screens/videollamadas_screen.dart';
import 'screens/actualizaciones_screen.dart';
import 'widgets/receptor_videollamadas.dart';
import 'widgets/proteccion_ruta_privada.dart';
import 'widgets/ruta_privada.dart';
import 'screens/validacion_sesion_screen.dart';
import 'services/autorizacion_sesion_service.dart';
import 'services/notificaciones_nativas_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Iniciar la observacion de identidad antes de navegar.
  AutorizacionSesionService.instancia;

  // Preparar canales sin solicitar permisos ni tokens FCM.
  try {
    await NotificacionesNativasService.instancia.inicializar().timeout(
      const Duration(seconds: 5),
    );
  } catch (_) {
    // Un fallo de notificaciones no impide iniciar la aplicacion.
    debugPrint('No fue posible inicializar los canales.');
  }

  runApp(CicloVidaActualizaciones(child: MyApp()));
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  static final _navigatorKey = GlobalKey<NavigatorState>();

  static final _observadorVideollamadas = ObservadorVideollamadas();

  bool _cierreObservado = false;

  String? _destinoReinicio;

  final _autorizacion = AutorizacionSesionService.instancia;

  String? _ultimoUidAutorizado;

  bool _reinicioPendiente = false;

  @override
  void initState() {
    super.initState();

    _ultimoUidAutorizado = _autorizacion.uidAutorizado;
    _cierreObservado = _autorizacion.cierrePendiente;

    RutaPrivada.alBloquearGlobal = _redirigirValidacion;

    _autorizacion.addListener(_cambioAutorizacion);
  }

  void _cambioAutorizacion() {
    if (!mounted) return;

    final anterior = _ultimoUidAutorizado;
    final actual = _autorizacion.uidAutorizado;

    final cierreActual = _autorizacion.cierrePendiente;

    if (cierreActual && !_cierreObservado) {
      FocusManager.instance.primaryFocus?.unfocus();
    }

    final cierreCompletado = _cierreObservado && !cierreActual;

    _ultimoUidAutorizado = actual;
    _cierreObservado = cierreActual;

    if (cierreCompletado) {
      _programarReinicio('/login');
      return;
    }

    if (anterior != null && anterior != actual && !cierreActual) {
      _programarReinicio('/validacion-sesion');
      return;
    }

    setState(() {});
  }

  void _programarReinicio(String destino) {
    if (!mounted) return;

    if (_destinoReinicio != '/login') {
      _destinoReinicio = destino;
    }

    if (_reinicioPendiente) return;

    setState(() {
      _reinicioPendiente = true;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      try {
        if (_autorizacion.cierrePendiente) {
          return;
        }

        final navigator = _navigatorKey.currentState;

        if (navigator == null || !navigator.mounted) {
          return;
        }

        final destinoActual = _destinoReinicio;

        if (destinoActual == null) return;

        final Widget pantalla;

        if (destinoActual == '/login') {
          pantalla = const LoginScreen();
        } else if (destinoActual == '/main' && _autorizacion.autorizada) {
          pantalla = _rutaPrivada((context) => const MainNavigation());
        } else {
          pantalla = const ValidacionSesionScreen();
        }

        final nombreRuta = destinoActual == '/main' && !_autorizacion.autorizada
            ? '/validacion-sesion'
            : destinoActual;

        navigator.pushAndRemoveUntil<void>(
          PageRouteBuilder<void>(
            settings: RouteSettings(name: nombreRuta),
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (context, animation, secondary) {
              return pantalla;
            },
          ),
          (route) => false,
        );
      } finally {
        _destinoReinicio = null;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() {
              _reinicioPendiente = false;
            });
          }
        });

        WidgetsBinding.instance.ensureVisualUpdate();
      }
    });

    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _redirigirValidacion() {
    if (_autorizacion.cierrePendiente || _reinicioPendiente) {
      return;
    }

    _programarReinicio(
      _autorizacion.autorizada ? '/main' : '/validacion-sesion',
    );
  }

  Widget _rutaPrivada(WidgetBuilder builder) {
    return ProteccionRutaPrivada(
      builder: builder,
      uidEsperado: _autorizacion.uidAutorizado ?? '',
      alBloquear: _redirigirValidacion,
    );
  }

  Future<void> _reintentarCierre() async {
    try {
      await _autorizacion.cerrarSesion();
    } catch (_) {
      // El servicio conserva el bloqueo y permite reintentar.
    }
  }

  Widget _pantallaCierre() {
    final cerrando = _autorizacion.cerrandoSesion;

    return Material(
      color: const Color(0xFF004D40),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (cerrando)
                    const CircularProgressIndicator(color: Color(0xFFB2DFDB))
                  else
                    const Icon(
                      Icons.lock_outline_rounded,
                      color: Color(0xFFB2DFDB),
                      size: 64,
                    ),
                  const SizedBox(height: 28),
                  const Text(
                    'NeuroMedX',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    cerrando
                        ? 'Cerrando sesi\u00f3n...'
                        : 'Cierre de sesi\u00f3n pendiente',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    cerrando
                        ? 'Estamos liberando los recursos '
                              'de forma segura.'
                        : 'Debes completar el cierre de '
                              'sesi\u00f3n antes de continuar.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),
                  if (!cerrando) ...[
                    const SizedBox(height: 28),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _reintentarCierre,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Completar cierre de sesi\u00f3n'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF009688),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    RutaPrivada.alBloquearGlobal = null;

    _autorizacion.removeListener(_cambioAutorizacion);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [_observadorVideollamadas],
      builder: (context, child) {
        final cierrePendiente = _autorizacion.cierrePendiente;

        final bloquear = _reinicioPendiente || cierrePendiente;

        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: bloquear,
              child: ExcludeSemantics(
                excluding: bloquear,
                child: IgnorePointer(
                  ignoring: bloquear,
                  child: ReceptorVideollamadas(
                    navigatorKey: _navigatorKey,
                    observador: _observadorVideollamadas,
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            if (cierrePendiente)
              Positioned.fill(child: _pantallaCierre())
            else if (_reinicioPendiente)
              const Positioned.fill(
                child: ColoredBox(
                  color: Color(0xFFE0F2F1),
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF009688)),
                  ),
                ),
              ),
          ],
        );
      },
      debugShowCheckedModeBanner: false,
      title: 'NeuroMedex',
      theme: NeuroMedXTheme.aplicar(
        ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
          useMaterial3: true,
        ),
      ),
      home: const WelcomeScreen(),
      // const MainNavigation(),

      routes: {
        '/login': (context) => const LoginScreen(),
        '/validacion-sesion': (context) => const ValidacionSesionScreen(),
        '/register': (context) => const RegisterScreen(),
        '/home': (context) => _rutaPrivada((context) => const HomeScreen()),
        '/welcome': (context) => const WelcomeScreen(),
        '/main': (context) => _rutaPrivada((context) => const MainNavigation()),
        '/profile': (context) =>
            _rutaPrivada((context) => const ProfileScreen()),
        '/mis-medicos': (context) =>
            _rutaPrivada((context) => const MisMedicosScreen()),
        '/expediente': (context) =>
            _rutaPrivada((context) => const ExpedienteScreen()),
        '/mensajes': (context) =>
            _rutaPrivada((context) => const MensajesScreen()),
        '/notificaciones': (context) =>
            _rutaPrivada((context) => const NotificacionesScreen()),
        '/reportes': (context) =>
            _rutaPrivada((context) => const ReportesScreen()),
        '/videollamadas': (context) =>
            _rutaPrivada((context) => const VideollamadasScreen()),
        '/actualizaciones': (context) =>
            _rutaPrivada((context) => const ActualizacionesScreen()),
      },
    );
  }
}
