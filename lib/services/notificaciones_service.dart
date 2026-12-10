import '../models/notificacion.dart';
import 'sesion_paciente_service.dart';

class NotificacionesService {
  NotificacionesService({SesionPacienteService? sesion})
    : _sesion = sesion ?? SesionPacienteService();

  final SesionPacienteService _sesion;

  static const _ruta = '/notificaciones';

  static const cantidadPorPagina = 20;
  static const maximoPorPagina = 100;

  Future<String> obtenerUsuarioId({required String uidEsperado}) async {
    _sesion.verificarSesion(uidEsperado);

    final perfil = await _sesion.obtenerPerfil();

    _sesion.verificarSesion(uidEsperado);

    return DatosNotificacion.id(perfil['id']);
  }

  void _verificarUsuario(String recibido, String esperado) {
    DatosNotificacion.id(esperado);

    if (recibido != esperado) {
      throw const FormatException('La cuenta recibida no coincide.');
    }
  }

  Future<PaginaNotificaciones> listar({
    required String uidEsperado,
    required String usuarioIdEsperado,
    int pagina = 1,
    int porPagina = cantidadPorPagina,
    bool soloNoLeidas = false,
  }) async {
    DatosNotificacion.id(usuarioIdEsperado);

    if (pagina < 1 ||
        pagina > 10000 ||
        porPagina < 1 ||
        porPagina > maximoPorPagina) {
      throw ArgumentError('Paginacion no valida.');
    }

    _sesion.verificarSesion(uidEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: _ruta,
      uidEsperado: uidEsperado,
      parametros: {
        'pagina': pagina.toString(),
        'por_pagina': porPagina.toString(),
        'solo_no_leidas': soloNoLeidas.toString(),
      },
    );

    _sesion.verificarSesion(uidEsperado);

    final resultado = PaginaNotificaciones.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    if (resultado.pagina != pagina ||
        resultado.porPagina != porPagina ||
        resultado.soloNoLeidas != soloNoLeidas) {
      throw const FormatException('La pagina recibida no coincide.');
    }

    return resultado;
  }

  Future<ContadorNotificaciones> contarNoLeidas({
    required String uidEsperado,
    required String usuarioIdEsperado,
  }) async {
    DatosNotificacion.id(usuarioIdEsperado);

    _sesion.verificarSesion(uidEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'GET',
      ruta: '$_ruta/no-leidas',
      uidEsperado: uidEsperado,
    );

    _sesion.verificarSesion(uidEsperado);

    final resultado = ContadorNotificaciones.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    return resultado;
  }

  Future<ResultadoLecturaNotificacion> marcarLeida({
    required String uidEsperado,
    required String usuarioIdEsperado,
    required Notificacion notificacion,
  }) async {
    final id = DatosNotificacion.id(notificacion.id);

    _verificarUsuario(notificacion.usuarioId, usuarioIdEsperado);

    _sesion.verificarSesion(uidEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_ruta/$id/leer',
      uidEsperado: uidEsperado,
    );

    _sesion.verificarSesion(uidEsperado);

    final resultado = ResultadoLecturaNotificacion.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    if (resultado.id != id || !resultado.leida) {
      throw const FormatException('La confirmacion de lectura no coincide.');
    }

    return resultado;
  }

  Future<ResultadoLecturaGeneral> marcarTodasLeidas({
    required String uidEsperado,
    required String usuarioIdEsperado,
  }) async {
    DatosNotificacion.id(usuarioIdEsperado);

    _sesion.verificarSesion(uidEsperado);

    final respuesta = await _sesion.solicitar(
      metodo: 'POST',
      ruta: '$_ruta/leer-todas',
      uidEsperado: uidEsperado,
    );

    _sesion.verificarSesion(uidEsperado);

    final resultado = ResultadoLecturaGeneral.fromJson(respuesta);

    _verificarUsuario(resultado.usuarioId, usuarioIdEsperado);

    return resultado;
  }
}
