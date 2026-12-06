import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/reporte_error.dart';
import '../../theme/app_theme.dart';

/// Abre «Reportar un error» (desde Más, la pantalla de fallo o un aviso de que
/// algo no ha cargado), con el texto ya empezado si se sabe qué ha fallado.
void abrirReporteError(BuildContext context, {String detalle = '', String donde = ''}) {
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  nav?.push(MaterialPageRoute(builder: (_) => ReportarErrorPage(detalle: detalle, donde: donde)));
}

class ReportarErrorPage extends StatefulWidget {
  const ReportarErrorPage({super.key, this.detalle = '', this.donde = ''});
  final String detalle;
  final String donde;
  @override
  State<ReportarErrorPage> createState() => _ReportarErrorPageState();
}

class _ReportarErrorPageState extends State<ReportarErrorPage> {
  late final _texto = TextEditingController(text: widget.detalle.isEmpty ? '' : '${widget.detalle}\n\n');
  final _correo = TextEditingController();
  Map<String, dynamic>? _tecnico;
  bool _enviando = false;
  bool _enviado = false;
  String? _fallo;

  @override
  void initState() {
    super.initState();
    ReporteErrores.tecnico().then((t) {
      if (mounted) setState(() => _tecnico = t);
    });
  }

  @override
  void dispose() {
    _texto.dispose();
    _correo.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (_texto.text.trim().length < 3) {
      setState(() => _fallo = 'Escribe qué ha fallado.');
      return;
    }
    setState(() {
      _enviando = true;
      _fallo = null;
    });
    final error = await ReporteErrores.enviar(descripcion: _texto.text.trim(), correo: _correo.text.trim(), donde: widget.donde, tecnico: _tecnico);
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _enviado = error == null;
      _fallo = error == null ? null : 'No se ha podido enviar ($error). Escríbeme a contacto@victorgutierrezmarcos.es.';
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reportar un error')),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text('Cuéntame qué ha fallado y lo intentaré arreglar. Si quieres que te conteste, deja tu correo.', style: context.textos.bodyMedium),
            const SizedBox(height: 16),
            TextField(
              controller: _texto,
              enabled: !_enviado,
              minLines: 5,
              maxLines: 12,
              maxLength: 4000,
              decoration: const InputDecoration(labelText: '¿Qué ha pasado?', hintText: 'Por ejemplo: el tema 3.A.27 se queda cargando y no se abre', border: OutlineInputBorder(), alignLabelWithHint: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _correo,
              enabled: !_enviado,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Tu correo (opcional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Datos técnicos que se envían', style: context.textos.bodySmall),
              children: [
                SelectableText(
                  _tecnico == null ? '…' : const JsonEncoder.withIndent(' ').convert({'pantalla': widget.donde, ..._tecnico!}),
                  style: context.textos.labelSmall?.copyWith(fontFamily: 'monospace'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_enviado)
              Text('Recibido. Gracias: lo revisaré lo antes posible${_correo.text.trim().isEmpty ? '.' : ' y te escribiré.'}', style: context.textos.bodyMedium?.copyWith(color: context.esquema.primary))
            else
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _enviando ? null : _enviar,
                  icon: _enviando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send),
                  label: const Text('Enviar'),
                ),
              ),
            if (_fallo != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_fallo!, style: context.textos.bodySmall?.copyWith(color: context.esquema.error))),
          ]),
        ),
      );
}
