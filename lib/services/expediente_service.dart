import '../models/expediente_clinico.dart';
import '../models/vinculacion_medica.dart';
import 'sesion_paciente_service.dart';

class ExpedienteService {
  ExpedienteService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/pacientes/expediente';

  Future<ExpedienteClinico> obtener({required String uidEsperado}) async {
    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _ruta,
      uidEsperado: uidEsperado,
    );

    return ExpedienteClinico.fromJson(respuesta);
  }

  Future<ExpedienteClinico> guardar({
    required String uidEsperado,
    required String pacienteIdEsperado,
    required DatosExpediente datos,
  }) async {
    VinculacionMedica.validarId(pacienteIdEsperado);

    final cuerpo = datos.toJson();

    final respuesta = await _sesion.solicitar(
      metodo: 'PUT',
      ruta: _ruta,
      uidEsperado: uidEsperado,
      cuerpo: cuerpo,
    );

    final expediente = ExpedienteClinico.fromJson(respuesta);

    if (!expediente.existe || expediente.pacienteId != pacienteIdEsperado) {
      throw const FormatException(
        'No fue posible confirmar la actualización. '
        'Consulta nuevamente el expediente.',
      );
    }

    final guardados = expediente.datos.toJson();

    for (final campo in cuerpo.keys) {
      if (guardados[campo] != cuerpo[campo]) {
        throw const FormatException(
          'Los datos devueltos no coinciden con los enviados. '
          'Consulta nuevamente el expediente.',
        );
      }
    }

    return expediente;
  }
}
