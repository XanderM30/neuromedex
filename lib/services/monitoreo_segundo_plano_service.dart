import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class MonitoreoSegundoPlanoService {
  static const MethodChannel _canal = MethodChannel(
    'neuromedx/monitoreo_segundo_plano',
  );

  bool get disponible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> iniciar() async {
    if (!disponible) return false;

    return await _canal.invokeMethod<bool>('iniciar') ?? false;
  }

  Future<void> detener() async {
    if (!disponible) return;

    await _canal.invokeMethod<void>('detener');
  }

  Future<bool> estaActivo() async {
    if (!disponible) return false;

    return await _canal.invokeMethod<bool>('estado') ?? false;
  }
}
