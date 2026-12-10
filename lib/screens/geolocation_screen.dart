import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/geolocation_controller.dart';

class GeolocationScreen extends StatefulWidget {
  const GeolocationScreen({super.key});

  @override
  State<GeolocationScreen> createState() => _GeolocationScreenState();
}

class _GeolocationScreenState extends State<GeolocationScreen> {
  final GeolocationController _controller = GeolocationController();

  static const Color _primary = Color(0xFF00897B);

  @override
  void initState() {
    super.initState();
    _controller.obtenerUbicacion();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F7),

      appBar: AppBar(
        backgroundColor: _primary,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Geolocalización',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 20),
        ),
      ),

      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, child) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(),
                  const SizedBox(height: 20),
                  _buildMap(),
                  const SizedBox(height: 20),
                  _buildLocationCard(),
                  const SizedBox(height: 20),
                  _buildUpdateButton(),
                  const SizedBox(height: 16),
                  _buildPrivacyNotice(),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Encabezado de la pantalla
  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Mi ubicación',
          style: GoogleFonts.poppins(
            fontSize: 25,
            fontWeight: FontWeight.bold,
            color: _primary,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Consulta tu ubicación geográfica actual.',
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  // Mapa interactivo
  Widget _buildMap() {
    final coordinates = _controller.coordinates;

    return Container(
      height: 320,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: _controller.loading
            ? const Center(child: CircularProgressIndicator(color: _primary))
            : coordinates == null
            ? _buildMapPlaceholder()
            : FlutterMap(
                options: MapOptions(
                  initialCenter: coordinates,
                  initialZoom: 16,
                  minZoom: 3,
                  maxZoom: 19,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.neuromedex',
                    maxNativeZoom: 19,
                  ),

                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: coordinates,
                        radius: _controller.accuracy ?? 10,
                        useRadiusInMeter: true,
                        color: _primary.withValues(alpha: 0.15),
                        borderColor: _primary,
                        borderStrokeWidth: 1,
                      ),
                    ],
                  ),

                  MarkerLayer(
                    markers: [
                      Marker(
                        point: coordinates,
                        width: 50,
                        height: 50,
                        child: const Icon(
                          Icons.location_on,
                          color: _primary,
                          size: 45,
                        ),
                      ),
                    ],
                  ),

                  const RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution('OpenStreetMap contributors'),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  // Estado sin ubicación
  Widget _buildMapPlaceholder() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.location_off_outlined,
              size: 65,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 15),
            Text(
              _controller.error ?? 'Ubicación no disponible',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                _controller.abrirConfiguracionGPS();
              },
              child: const Text('Ajustes de ubicación'),
            ),
            TextButton(
              onPressed: () {
                _controller.abrirConfiguracionApp();
              },
              child: const Text('Ajustes de permisos'),
            ),
          ],
        ),
      ),
    );
  }

  // Tarjeta de información geográfica
  Widget _buildLocationCard() {
    final available = _controller.hasLocation;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.my_location, color: _primary, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  available
                      ? 'Ubicación disponible'
                      : 'Ubicación no disponible',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: _primary,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),
          const Divider(),

          _buildDataRow(
            'Latitud',
            _controller.latitude?.toStringAsFixed(6) ?? '--',
          ),

          _buildDataRow(
            'Longitud',
            _controller.longitude?.toStringAsFixed(6) ?? '--',
          ),

          _buildDataRow(
            'Precisión estimada',
            _controller.accuracy == null
                ? '--'
                : '${_controller.accuracy!.toStringAsFixed(1)} m',
          ),
        ],
      ),
    );
  }

  Widget _buildDataRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: Colors.grey.shade600,
            ),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  // Botón para actualizar las coordenadas
  Widget _buildUpdateButton() {
    return SizedBox(
      width: double.infinity,
      height: 55,
      child: ElevatedButton.icon(
        onPressed: _controller.loading ? null : _controller.obtenerUbicacion,
        icon: const Icon(Icons.refresh),
        label: Text(
          _controller.loading
              ? 'Obteniendo ubicación...'
              : 'Actualizar ubicación',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: _primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
    );
  }

  // Aviso de privacidad
  Widget _buildPrivacyNotice() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.shield_outlined, color: Colors.grey.shade600, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'NeuroMedX Connect no almacena ni comparte '
            'tus coordenadas con médicos. El proveedor '
            'del mapa recibe solicitudes de la zona visualizada.',
            style: GoogleFonts.poppins(
              fontSize: 11,
              color: Colors.grey.shade600,
            ),
          ),
        ),
      ],
    );
  }
}
