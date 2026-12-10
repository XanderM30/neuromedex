import 'package:geolocator/geolocator.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

class GeolocationController extends ChangeNotifier {
  Position? _position;
  bool _loading = false;
  bool _disposed = false;
  String? _error;

  // Estado de la ubicación
  Position? get position => _position;
  bool get loading => _loading;
  String? get error => _error;

  bool get hasLocation => _position != null;

  double? get latitude => _position?.latitude;
  double? get longitude => _position?.longitude;
  double? get accuracy => _position?.accuracy;

  // Coordenadas para el mapa
  LatLng? get coordinates {
    final position = _position;

    if (position == null) return null;

    return LatLng(
      position.latitude,
      position.longitude,
    );
  }

  // Notificar cambios de forma segura
  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  // Obtener la ubicación actual
  Future<void> obtenerUbicacion() async {
    if (_loading || _disposed) return;

    _loading = true;
    _error = null;
    _position = null;

    _notify();

    try {
      // Verificar que el GPS esté activado
      final servicioActivo =
          await Geolocator.isLocationServiceEnabled();

      if (!servicioActivo) {
        _error = 'Activa los servicios de ubicación.';
        return;
      }

      // Verificar permisos
      LocationPermission permiso =
          await Geolocator.checkPermission();

      // Solicitar permiso si es necesario
      if (permiso == LocationPermission.denied) {
        permiso = await Geolocator.requestPermission();
      }

      if (permiso == LocationPermission.denied) {
        _error = 'El permiso de ubicación fue denegado.';
        return;
      }

      if (permiso == LocationPermission.deniedForever) {
        _error =
            'Habilita el permiso de ubicación desde los ajustes.';
        return;
      }

      // Obtener coordenadas actuales
      _position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
    } catch (e) {
      _error = 'No fue posible obtener la ubicación.';
      debugPrint('Error de geolocalización: $e');
    } finally {
      _loading = false;
      _notify();
    }
  }

  // Abrir configuración del GPS
  Future<bool> abrirConfiguracionGPS() async {
    return await Geolocator.openLocationSettings();
  }

  // Abrir configuración de permisos
  Future<bool> abrirConfiguracionApp() async {
    return await Geolocator.openAppSettings();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}