import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_downloader/flutter_downloader.dart';
import 'package:neuromedex/screens/main_navigation.dart';
import 'screens/welcome_screen.dart';
import 'firebase_options.dart';
//import 'screens/welcome_screen.dart';
import 'screens/login_screen.dart';
import 'screens/register_screen.dart';
import 'screens/home_screen.dart';
import 'screens/profile_screen.dart';
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  ); // Asegúrate de tener tu archivo firebase_options.dart configurado correctamente
  //currentPlatform detecta automáticamente la plataforma en la que se está ejecutando la app (Android, iOS, web, etc.) y carga las opciones de Firebase correspondientes para esa plataforma. Esto es útil para evitar errores de configuración y asegurarse de que Firebase funcione correctamente en todas las plataformas soportadas por tu app.

  // Inicializar FlutterDownloader
  await FlutterDownloader.initialize(
    debug: true, // Cambiar a false en producción
    ignoreSsl: true, // Opcional, si tienes problemas con certificados SSL
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'NeuroMedex',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home:
          const WelcomeScreen(), 
          //const MainNavigation(), // Cambia a WelcomeScreen() si quieres mostrar la pantalla de bienvenida primero
      routes: {
        '/login': (context) => const LoginScreen(),
        '/register': (context) => const RegisterScreen(),
        '/home': (context) => const HomeScreen(),
        '/welcome': (context) => const WelcomeScreen(),
        '/main': (context) => const MainNavigation(),
        '/profile': (context) => const ProfileScreen(),
        
      },
    );
  }
}
