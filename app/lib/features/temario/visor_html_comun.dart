import 'dart:convert';

/// Un resultado de la búsqueda en el HTML del tema: el trozo de texto y dónde
/// está lo encontrado dentro de él.
class FragmentoHtml {
  const FragmentoHtml(this.texto, this.inicio, this.fin);
  final String texto;
  final int inicio, fin;
}

/// Para buscar dentro del HTML del tema desde la barra de búsqueda (lo engancha
/// el visor: WebView en el móvil, iframe en el navegador). Las funciones de
/// JavaScript las añade `scriptBusquedaApp` (html_revisado.dart).
class ControladorHtml {
  /// Ejecuta JavaScript en el documento y devuelve el resultado como texto (lo pone el visor).
  Future<String?> Function(String js)? ejecutar;

  /// Ctrl+F, F3 o Escape pulsados dentro del documento: 'buscar', 'siguiente', 'anterior', 'cerrar'.
  void Function(String tipo)? alAviso;

  /// Pone el foco del teclado en el documento (flechas, AvPág…).
  void Function()? enfocar;

  Future<List<FragmentoHtml>> buscar(String texto) async {
    final r = await ejecutar?.call('window.tceeBuscar ? tceeBuscar(${jsonEncode(texto)}) : ""');
    return fragmentosDeRespuesta(r);
  }

  Future<void> ir(int n) async => ejecutar?.call('window.tceeIr && tceeIr($n)');
  Future<void> limpiar() async => ejecutar?.call('window.tceeLimpiar && tceeLimpiar()');
}

/// La respuesta de `tceeBuscar` (en Android llega como texto JSON entre comillas).
List<FragmentoHtml> fragmentosDeRespuesta(String? r) {
  if (r == null || r.isEmpty) return const [];
  try {
    Object? d = jsonDecode(r);
    if (d is String) d = d.isEmpty ? null : jsonDecode(d);
    if (d is! Map) return const [];
    return [
      for (final f in (d['f'] as List? ?? const []))
        if (f is Map) FragmentoHtml('${f['t'] ?? ''}', (f['i'] as num? ?? 0).toInt(), (f['j'] as num? ?? 0).toInt()),
    ];
  } catch (_) {
    return const [];
  }
}
