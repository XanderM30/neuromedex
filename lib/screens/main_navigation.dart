import 'package:flutter/material.dart';
import 'home_screen.dart';
import 'monitoring_screen.dart';
import 'medication_screen.dart';
import 'profile_screen.dart';
class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _currentIndex = 0;

  final List<Widget> _screens = [
    const HomeScreen(),
    const MonitoringScreen(),
    const MedicationScreen(),
    const ProfileScreen(),
  ];
  // esto es un widget que se encarga de mostrar las pantallas principales de la app, con una barra de navegación inferior para cambiar entre ellas. Cada pantalla es un widget diferente, y el índice actual se actualiza cuando el usuario toca un ícono en la barra de navegación.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: _screens),// IndexedStack mantiene el estado de cada pantalla aunque no esté visible, lo que es útil para que no se reinicien cada vez que cambias de pestaña.
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() => _currentIndex = index);
        },
        selectedItemColor: Colors.teal,
        unselectedItemColor: Colors.grey,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: "Inicio"),
          BottomNavigationBarItem(
            icon: Icon(Icons.favorite),
            label: "Monitoreo",
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.medication),
            label: "Medicación",
          ),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: "Perfil"),// luego lo mejoras 
        ],
      ),
    );
  }
}
