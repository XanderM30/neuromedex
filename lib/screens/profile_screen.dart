import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  User? get user => FirebaseAuth.instance.currentUser;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.teal.shade50,
      appBar: AppBar(
        title: Text(
          "Perfil",
          style: GoogleFonts.poppins(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            children: [
              // 👤 Avatar
              CircleAvatar(
                radius: 45,
                backgroundColor: Colors.teal,
                child: Text(
                  user?.email != null ? user!.email![0].toUpperCase() : "U",
                  style: const TextStyle(fontSize: 30, color: Colors.white),
                ),
              ),

              const SizedBox(height: 20),

              // 📄 Info card
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Información del usuario",
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),

                      Text("📧 Email: ${user?.email ?? "No disponible"}"),
                      const SizedBox(height: 5),

                      Text("🆔 UID: ${user?.uid ?? "No disponible"}"),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // 📊 botones de acciones
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.history, color: Colors.teal),
                      title: const Text("Historial de reportes"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {
                        // luego conectamos a screen de reportes
                      },
                    ),
                    const Divider(height: 1),

                    ListTile(
                      leading: const Icon(
                        Icons.health_and_safety,
                        color: Colors.teal,
                      ),
                      title: const Text("Datos médicos"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                      onTap: () {},
                    ),
                  ],
                ),
              ),

              const Spacer(),

              // 🚪 Logout
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.logout),
                  label: const Text("Cerrar sesión"),
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();

                    if (context.mounted) {
                      Navigator.pushNamedAndRemoveUntil(context, "/login", (route) => false);
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
