import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class NeuroMedXColors {
  static const primary = Color(0xFF009688);
  static const primary600 = Color(0xFF00897B);
  static const primary700 = Color(0xFF00796B);
  static const primary800 = Color(0xFF00695C);
  static const primary900 = Color(0xFF004D40);

  static const secondarySurface = Color(0xFFB2DFDB);
  static const background = Color(0xFFE0F2F1);
  static const surface = Colors.white;

  static const textPrimary = Color(0xFF212121);
  static const textSecondary = Color(0xFF757575);

  static const error = Color(0xFFD32F2F);
  static const success = Color(0xFF388E3C);
  static const warning = Color(0xFFF57C00);
  static const information = Color(0xFF1976D2);
}

abstract final class NeuroMedXTheme {
  static ThemeData aplicar(ThemeData base) {
    final esquema =
        ColorScheme.fromSeed(
          seedColor: NeuroMedXColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: NeuroMedXColors.primary700,
          onPrimary: Colors.white,
          secondary: NeuroMedXColors.primary600,
          surface: NeuroMedXColors.surface,
          error: NeuroMedXColors.error,
        );

    return base.copyWith(
      colorScheme: esquema,
      scaffoldBackgroundColor: NeuroMedXColors.background,

      textTheme: GoogleFonts.poppinsTextTheme(base.textTheme).apply(
        bodyColor: NeuroMedXColors.textPrimary,
        displayColor: NeuroMedXColors.textPrimary,
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: NeuroMedXColors.primary,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: GoogleFonts.poppins(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),

      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shadowColor: NeuroMedXColors.primary.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: NeuroMedXColors.primary700,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: NeuroMedXColors.primary700,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: NeuroMedXColors.primary700,
          side: const BorderSide(color: NeuroMedXColors.primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: NeuroMedXColors.primary700,
        ),
      ),

      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: NeuroMedXColors.primary,
      ),

      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: NeuroMedXColors.primary,
        unselectedItemColor: NeuroMedXColors.textSecondary,
      ),

      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: NeuroMedXColors.primary700,
        foregroundColor: Colors.white,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        prefixIconColor: NeuroMedXColors.primary,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: NeuroMedXColors.secondarySurface),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: NeuroMedXColors.primary,
            width: 2,
          ),
        ),
      ),
    );
  }
}
