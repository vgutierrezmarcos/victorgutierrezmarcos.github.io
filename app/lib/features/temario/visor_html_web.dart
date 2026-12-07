import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'visor_html_comun.dart';

export 'visor_html_comun.dart';

/// El HTML ya preparado (ver `prepararHtmlRevisado`) en un iframe con
/// `srcdoc`: su `<base href>` (la URL del HTML en el CDN) resuelve los
/// gráficos y estilos, y el script que lleva dentro mantiene los enlaces #…
/// en la página y abre los externos en otra pestaña. La búsqueda (lupa y
/// Ctrl+F) llama a las funciones de `scriptBusquedaApp` dentro del iframe.
class VisorHtml extends StatefulWidget {
  const VisorHtml({super.key, required this.html, required this.urlDocumento, this.controlador});
  final String html;
  final String urlDocumento;
  final ControladorHtml? controlador;

  @override
  State<VisorHtml> createState() => _VisorHtmlState();
}

class _VisorHtmlState extends State<VisorHtml> {
  web.HTMLIFrameElement? _iframe;
  late final JSFunction _oyente = ((web.Event e) {
    final m = e as web.MessageEvent;
    if (_iframe == null || m.source != _iframe!.contentWindow) return;
    final datos = m.data;
    if (datos == null || !datos.isA<JSObject>()) return;
    final tipo = (datos as JSObject).getProperty<JSAny?>('tcee'.toJS);
    if (tipo != null && tipo.isA<JSString>()) widget.controlador?.alAviso?.call((tipo as JSString).toDart);
  }).toJS;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('message', _oyente);
    _enganchar();
  }

  @override
  void didUpdateWidget(VisorHtml old) {
    super.didUpdateWidget(old);
    if (old.controlador != widget.controlador) _enganchar();
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _oyente);
    super.dispose();
  }

  void _enganchar() {
    final c = widget.controlador;
    if (c == null) return;
    c.ejecutar = (js) async {
      final w = _iframe?.contentWindow;
      if (w == null) return null;
      final r = (w as JSObject).callMethod<JSAny?>('eval'.toJS, js.toJS);
      return r != null && r.isA<JSString>() ? (r as JSString).toDart : null;
    };
    c.enfocar = () => _iframe?.contentWindow?.focus();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        key: ValueKey(widget.html.hashCode),
        tagName: 'iframe',
        onElementCreated: (e) {
          final iframe = e as web.HTMLIFrameElement;
          _iframe = iframe;
          iframe.style
            ..border = 'none'
            ..width = '100%'
            ..height = '100%'
            ..backgroundColor = 'white';
          iframe.title = 'Tema revisado';
          iframe.srcdoc = widget.html.toJS;
          // Al cargar, el foco al tema: las flechas y AvPág lo mueven sin tener que pinchar antes.
          iframe.onload = ((web.Event _) => iframe.contentWindow?.focus()).toJS;
        },
      );
}
