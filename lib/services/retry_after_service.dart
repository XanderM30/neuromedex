import 'dart:io' show HttpDate;

class RetryAfterService {
  RetryAfterService._();

  static const maximo = Duration(days: 1);

  static final _patronNumerico = RegExp(r'^[0-9]+$');

  static Duration interpretar(
    String? valor, {
    required Duration predeterminado,
    required DateTime Function() ahora,
  }) {
    final texto = valor?.trim();

    if (texto == null || texto.isEmpty || texto.length > 128) {
      return predeterminado;
    }

    if (_patronNumerico.hasMatch(texto)) {
      final segundos = int.tryParse(texto);

      if (segundos == null) {
        return maximo;
      }

      return Duration(seconds: segundos.clamp(1, maximo.inSeconds).toInt());
    }

    try {
      final fecha = HttpDate.parse(texto).toUtc();
      final diferencia = fecha.difference(ahora().toUtc());

      if (diferencia <= Duration.zero) {
        return const Duration(seconds: 1);
      }

      if (diferencia >= maximo) {
        return maximo;
      }

      return Duration(seconds: (diferencia.inMicroseconds / 1000000).ceil());
    } on Exception {
      return predeterminado;
    }
  }
}
