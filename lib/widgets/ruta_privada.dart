import 'package:flutter/material.dart';

import '../services/autorizacion_sesion_service.dart';
import 'proteccion_ruta_privada.dart';

class RutaPrivada<T> extends MaterialPageRoute<T> {
  static VoidCallback? alBloquearGlobal;

  RutaPrivada({
    required WidgetBuilder builder,
    String? uidEsperado,
    super.settings,
  }) : super(
         builder: _proteger(
           builder,
           uidEsperado ??
               AutorizacionSesionService.instancia.uidAutorizado ??
               '',
         ),
       );

  static WidgetBuilder _proteger(WidgetBuilder builder, String uidEsperado) {
    return (context) {
      return ProteccionRutaPrivada(
        builder: builder,
        uidEsperado: uidEsperado,
        alBloquear: () {
          if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
            return;
          }

          RutaPrivada.alBloquearGlobal?.call();
        },
      );
    };
  }
}
