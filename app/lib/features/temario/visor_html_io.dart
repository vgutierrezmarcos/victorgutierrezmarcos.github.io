import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'visor_html_comun.dart';

export 'visor_html_comun.dart';

/// El HTML ya preparado (ver `prepararHtmlRevisado`) en un WebView. Se carga
/// con [urlDocumento] (la del HTML en el CDN) como dirección base: así los
/// gráficos y estilos relativos se piden al CDN y los enlaces #… se quedan
/// en la página. Cualquier otra navegación se abre fuera de la app.
class VisorHtml extends StatefulWidget {
  const VisorHtml({super.key, required this.html, required this.urlDocumento, this.controlador});
  final String html;
  final String urlDocumento;

  /// Para buscar dentro del tema (lupa y Ctrl+F).
  final ControladorHtml? controlador;
  @override
  State<VisorHtml> createState() => _VisorHtmlState();
}

class _VisorHtmlState extends State<VisorHtml> {
  late final WebViewController _controlador;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _controlador = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      // Ctrl+F, F3 y Escape con el teclado dentro del documento (scriptBusquedaApp).
      ..addJavaScriptChannel('TceeApp', onMessageReceived: (m) => widget.controlador?.alAviso?.call(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _cargando = false);
        },
        onNavigationRequest: (peticion) {
          final url = peticion.url;
          // La propia página (y sus #…) se queda; lo demás, fuera.
          if (url.startsWith('about:') || url.startsWith('data:') || url.split('#').first == widget.urlDocumento) {
            return NavigationDecision.navigate;
          }
          final uri = Uri.tryParse(url);
          if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http' || uri.scheme == 'mailto')) {
            launchUrl(uri, mode: LaunchMode.externalApplication);
          }
          return NavigationDecision.prevent;
        },
      ))
      ..loadHtmlString(widget.html, baseUrl: widget.urlDocumento);
    _enganchar();
  }

  void _enganchar() {
    final c = widget.controlador;
    if (c == null) return;
    c.ejecutar = (js) async {
      final r = await _controlador.runJavaScriptReturningResult(js);
      return r is String ? r : '$r';
    };
    c.enfocar = () {};
  }

  @override
  void didUpdateWidget(VisorHtml old) {
    super.didUpdateWidget(old);
    if (old.controlador != widget.controlador) _enganchar();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        WebViewWidget(controller: _controlador),
        if (_cargando) const LinearProgressIndicator(minHeight: 2),
      ]);
}
