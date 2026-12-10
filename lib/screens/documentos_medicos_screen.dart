import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/documento_medico.dart';
import '../services/documentos_service.dart';
import '../services/sesion_paciente_service.dart';

class DocumentosMedicosScreen extends StatefulWidget {
  final String pacienteId;
  final String uidEsperado;

  const DocumentosMedicosScreen({
    super.key,
    required this.pacienteId,
    required this.uidEsperado,
  });

  @override
  State<DocumentosMedicosScreen> createState() =>
      _DocumentosMedicosScreenState();
}

class _DocumentosMedicosScreenState extends State<DocumentosMedicosScreen> {
  final _servicio = DocumentosService();
  final _sesion = SesionPacienteService();

  final _documentos = <DocumentoMedico>[];

  StreamSubscription<User?>? _suscripcion;

  int _pagina = 0;
  int _total = 0;

  bool _hayMas = false;
  bool _ocupado = false;
  bool _invalidada = false;

  String? _error;
  String _categoria = 'receta';

  Uint8List? _pdf;
  DocumentoMedico? _documentoAbierto;

  bool get _sesionValida =>
      !_invalidada &&
      FirebaseAuth.instance.currentUser?.uid == widget.uidEsperado &&
      FirebaseAuth.instance.currentUser?.emailVerified == true;

  @override
  void initState() {
    super.initState();

    _suscripcion = FirebaseAuth.instance.userChanges().listen((usuario) {
      if (usuario?.uid != widget.uidEsperado ||
          usuario?.emailVerified != true) {
        _invalidar();
      }
    });

    if (_sesionValida) {
      _cargar();
    } else {
      _invalidada = true;
    }
  }

  void _invalidar() {
    if (!mounted || _invalidada) return;

    setState(() {
      _invalidada = true;
      _documentos.clear();
      _pdf = null;
      _documentoAbierto = null;
      _error = null;
      _total = 0;
      _pagina = 0;
      _hayMas = false;
      _ocupado = false;
    });
  }

  @override
  void dispose() {
    _suscripcion?.cancel();
    _pdf = null;
    _documentoAbierto = null;
    _documentos.clear();

    super.dispose();
  }

  void _mensaje(String mensaje) {
    if (!mounted || !_sesionValida) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _listar({required bool reiniciar}) async {
    final pagina = reiniciar ? 1 : _pagina + 1;

    final resultado = await _servicio.listar(
      uidEsperado: widget.uidEsperado,
      pagina: pagina,
      porPagina: 20,
    );

    if (!mounted || !_sesionValida) return;

    if (resultado.pacienteId != widget.pacienteId) {
      throw const FormatException('El listado no corresponde al paciente.');
    }

    setState(() {
      if (reiniciar) {
        _documentos.clear();
      }

      final existentes = _documentos.map((d) => d.id).toSet();

      for (final documento in resultado.documentos) {
        if (existentes.add(documento.id)) {
          _documentos.add(documento);
        }
      }

      _pagina = resultado.pagina;
      _total = resultado.total;
      _hayMas = resultado.hayMas;
      _error = null;
    });
  }

  Future<void> _cargar({bool reiniciar = true}) async {
    if (_ocupado || !_sesionValida) return;

    setState(() {
      _ocupado = true;
      _error = null;
    });

    try {
      await _listar(reiniciar: reiniciar);
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      setState(() {
        _error = 'No fue posible consultar los documentos.';
      });
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<bool> _confirmar({
    required String titulo,
    required String mensaje,
    required String accion,
  }) async {
    if (!mounted || !_sesionValida) return false;

    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (contexto) => AlertDialog(
            title: Text(titulo),
            content: Text(mensaje),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(contexto, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(contexto, true),
                child: Text(accion),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _subir() async {
    if (_ocupado || !_sesionValida) return;

    if (_total >= DocumentosService.maximoDocumentos) {
      _mensaje('Has alcanzado el l\u00edmite de documentos.');
      return;
    }

    setState(() => _ocupado = true);

    bool cargaIniciada = false;
    bool cargaConfirmada = false;

    try {
      // API compatible con file_picker 13.4.1.

      final archivo = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );

      if (!mounted || !_sesionValida || archivo == null) {
        return;
      }

      final tamano = archivo.lengthSync() ?? await archivo.length();

      if (!mounted || !_sesionValida) return;

      if (tamano != null &&
          (tamano < 10 || tamano > DocumentosService.limiteDocumento)) {
        _mensaje('Selecciona un PDF de hasta 5 MiB.');
        return;
      }

      // Lectura por bloques con limite de memoria.

      final acumulador = BytesBuilder(copy: false);

      await for (final bloque in archivo.readAsByteStream()) {
        if (!mounted || !_sesionValida) return;

        if (acumulador.length + bloque.length >
            DocumentosService.limiteDocumento) {
          _mensaje('El archivo supera el l\u00edmite de 5 MiB.');
          return;
        }

        acumulador.add(bloque);
      }

      final bytes = acumulador.takeBytes();
      final categoria = _categoria;

      if (tamano != null && bytes.length != tamano) {
        _mensaje(
          'El archivo cambio durante la lectura '
          'o no pudo leerse completamente.',
        );
        return;
      }

      DocumentosService.validarArchivo(
        nombre: archivo.name,
        categoria: categoria,
        bytes: bytes,
      );

      if (!mounted || !_sesionValida) return;

      final confirmado = await _confirmar(
        titulo: 'Subir documento',
        mensaje:
            '${archivo.name}\n\n'
            'Categor\u00eda: '
            '${DocumentoMedico.categorias[categoria]}\n\n'
            'Los m\u00e9dicos con permisos vigentes '
            'podr\u00e1n consultar este documento.',
        accion: 'Subir',
      );

      if (!mounted || !_sesionValida || !confirmado) {
        return;
      }

      cargaIniciada = true;

      await _servicio.subir(
        uidEsperado: widget.uidEsperado,
        pacienteIdEsperado: widget.pacienteId,
        nombre: archivo.name,
        categoria: categoria,
        bytes: bytes,
      );

      cargaConfirmada = true;

      if (!mounted || !_sesionValida) return;

      _mensaje('Documento cargado correctamente.');

      await _listar(reiniciar: true);
    } on ArgumentError {
      if (!mounted || !_sesionValida) return;

      if (cargaIniciada) {
        setState(() {
          _error = 'Actualiza el listado antes de repetir la carga.';
        });
      }

      _mensaje(
        cargaIniciada
            ? 'No se pudo confirmar la carga.'
            : 'El archivo seleccionado no es '
                  'un PDF permitido.',
      );
    } catch (_) {
      if (!mounted || !_sesionValida) return;

      if (cargaIniciada) {
        setState(() {
          _error = 'Actualiza el listado antes de subir otro documento.';
        });
      }

      _mensaje(
        cargaConfirmada
            ? 'Documento guardado. Actualiza el listado.'
            : cargaIniciada
            ? 'No se pudo confirmar la carga. '
                  'Actualiza antes de repetirla.'
            : 'No fue posible preparar el documento.',
      );
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _abrir(DocumentoMedico documento) async {
    if (_ocupado || !_sesionValida) return;

    setState(() => _ocupado = true);

    try {
      final bytes = await _servicio.descargar(
        uidEsperado: widget.uidEsperado,
        pacienteIdEsperado: widget.pacienteId,
        documento: documento,
      );

      if (!mounted || !_sesionValida) return;

      setState(() {
        _pdf = bytes;
        _documentoAbierto = documento;
      });
    } catch (_) {
      _mensaje('No fue posible recuperar el documento.');
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  void _cerrarPdf() {
    if (_ocupado) return;

    setState(() {
      _pdf = null;
      _documentoAbierto = null;
    });
  }

  Future<void> _exportar() async {
    final documento = _documentoAbierto;
    final bytes = _pdf;

    if (_ocupado || !_sesionValida || documento == null || bytes == null) {
      return;
    }

    setState(() => _ocupado = true);

    try {
      final confirmado = await _confirmar(
        titulo: 'Exportar documento',
        mensaje:
            'El archivo contiene informaci\u00f3n '
            'm\u00e9dica. Una copia fuera de la '
            'aplicaci\u00f3n ya no estar\u00e1 '
            'protegida por sus controles de acceso.',
        accion: 'Continuar',
      );

      if (!mounted || !_sesionValida || !confirmado) {
        return;
      }

      _sesion.verificarSesion(widget.uidEsperado);

      await Printing.sharePdf(bytes: bytes, filename: documento.nombre);
    } catch (_) {
      _mensaje('No fue posible exportar el documento.');
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  String _fecha(DateTime fecha) {
    final local = fecha.toLocal();

    String dos(int n) => n.toString().padLeft(2, '0');

    return '${dos(local.day)}/'
        '${dos(local.month)}/${local.year}';
  }

  Widget _listado() {
    return RefreshIndicator(
      onRefresh: () => _cargar(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.folder_shared_outlined,
                    size: 38,
                    color: Colors.teal,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Mis documentos m\u00e9dicos',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Organiza tus recetas, estudios '
                    'cl\u00ednicos y documentos '
                    'en formato PDF.',
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$_total de '
                    '${DocumentosService.maximoDocumentos}'
                    ' documentos',
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (_total / DocumentosService.maximoDocumentos)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Categor\u00eda del nuevo documento',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: _categoria,
                items: [
                  for (final categoria in DocumentoMedico.categorias.entries)
                    DropdownMenuItem(
                      value: categoria.key,
                      child: Text(categoria.value),
                    ),
                ],
                onChanged: _ocupado
                    ? null
                    : (valor) {
                        if (valor != null) {
                          setState(() => _categoria = valor);
                        }
                      },
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.teal.shade700,
              padding: const EdgeInsets.all(16),
            ),
            onPressed:
                _ocupado ||
                    _pagina == 0 ||
                    _error != null ||
                    _total >= DocumentosService.maximoDocumentos
                ? null
                : _subir,
            icon: const Icon(Icons.upload_file),
            label: const Text('Seleccionar y subir PDF'),
          ),
          const SizedBox(height: 8),
          const Text(
            'M\u00e1ximo 5 MiB por archivo '
            'y 100 MiB por cuenta.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Text(
            'Documentos registrados',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (_error != null) ...[
            Text(_error!),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : () => _cargar(),
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
          if (_documentos.isEmpty && !_ocupado && _error == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.folder_open_outlined, size: 54),
                  SizedBox(height: 12),
                  Text(
                    'Todav\u00eda no tienes '
                    'documentos registrados.',
                  ),
                ],
              ),
            ),
          for (final documento in _documentos)
            Card(
              child: ListTile(
                leading: const Icon(
                  Icons.picture_as_pdf_outlined,
                  color: Colors.red,
                  size: 32,
                ),
                title: Text(
                  documento.nombre,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${documento.categoriaVisible}\n'
                  '${_fecha(documento.fechaSubida)}'
                  ' - ${documento.tamanoVisible}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: _ocupado || !documento.esPdf
                    ? null
                    : () => _abrir(documento),
              ),
            ),
          if (_hayMas)
            OutlinedButton.icon(
              onPressed: _ocupado ? null : () => _cargar(reiniciar: false),
              icon: const Icon(Icons.expand_more),
              label: const Text('Cargar m\u00e1s documentos'),
            ),
        ],
      ),
    );
  }

  Widget _visor() {
    return PdfPreview(
      key: ValueKey(_documentoAbierto!.id),
      build: (_) async {
        if (!_sesionValida || _pdf == null) {
          throw StateError('Sesi\u00f3n no disponible.');
        }

        return _pdf!;
      },
      allowPrinting: false,
      allowSharing: false,
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final viendoPdf = _pdf != null && _sesionValida;

    return PopScope(
      canPop: !viendoPdf && !_ocupado,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && viendoPdf && !_ocupado) {
          _cerrarPdf();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(viendoPdf ? 'Documento PDF' : 'Documentos m\u00e9dicos'),
          leading: viendoPdf
              ? IconButton(
                  onPressed: _ocupado ? null : _cerrarPdf,
                  icon: const Icon(Icons.arrow_back),
                )
              : null,
          actions: [
            if (viendoPdf)
              IconButton(
                tooltip: 'Exportar PDF',
                onPressed: _ocupado ? null : _exportar,
                icon: const Icon(Icons.download_outlined),
              )
            else
              IconButton(
                tooltip: 'Actualizar documentos',
                onPressed: _ocupado || !_sesionValida ? null : () => _cargar(),
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        body: Column(
          children: [
            if (_ocupado) const LinearProgressIndicator(),
            Expanded(
              child: !_sesionValida
                  ? const Center(child: Text('Inicia sesi\u00f3n nuevamente.'))
                  : viendoPdf
                  ? _visor()
                  : _listado(),
            ),
          ],
        ),
      ),
    );
  }
}
