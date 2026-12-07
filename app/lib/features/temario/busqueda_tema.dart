import 'dart:convert';
import 'dart:ui';

/// Búsqueda dentro del PDF de un tema (lupa y Ctrl+F del lector; Víctor,
/// 7/12/2026). El texto de cada página con la caja de cada palabra lo saca
/// `scripts/texto_pdf.py` al publicar (`<pdf sin .pdf>.texto.json`, junto al
/// PDF): la librería de PDF de la app no sabe leer el texto.
///
/// No distingue mayúsculas ni acentos («economia» encuentra «Economía») y une
/// las palabras partidas con guion al final de la línea («nego- ciación»).

/// Dirección del índice de texto de un PDF (la misma, con `.texto.json`).
String urlTextoDePdf(String urlPdf) => urlPdf.replaceFirst(RegExp(r'\.pdf(?=($|[?#]))', caseSensitive: false), '.texto.json');

/// Minúsculas y sin acentos, letra a letra (misma longitud que el original).
String plegar(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    b.write(_sinAcento[r] ?? String.fromCharCode(r));
  }
  return b.toString();
}

const Map<int, String> _sinAcento = {
  0xE1: 'a',
  0xE0: 'a',
  0xE4: 'a',
  0xE2: 'a',
  0xE3: 'a',
  0xE9: 'e',
  0xE8: 'e',
  0xEB: 'e',
  0xEA: 'e',
  0xED: 'i',
  0xEC: 'i',
  0xEF: 'i',
  0xEE: 'i',
  0xF3: 'o',
  0xF2: 'o',
  0xF6: 'o',
  0xF4: 'o',
  0xF5: 'o',
  0xFA: 'u',
  0xF9: 'u',
  0xFC: 'u',
  0xFB: 'u',
  0xF1: 'n',
  0xE7: 'c',
};

/// Una coincidencia: la página (desde 0), las cajas de sus palabras (en
/// proporción de la página, 0-1) y un trozo del texto alrededor.
class ResultadoBusqueda {
  const ResultadoBusqueda({required this.pagina, required this.cajas, required this.fragmento, required this.inicio, required this.fin});
  final int pagina;
  final List<Rect> cajas;
  final String fragmento;

  /// Dónde empieza y acaba lo encontrado dentro de [fragmento] (para resaltarlo).
  final int inicio, fin;
}

class _Pagina {
  _Pagina(this.palabras, this.cajas) {
    // Texto plegado de la página con las palabras unidas por un espacio; las
    // partidas con guion al final de línea se unen sin él.
    final b = StringBuffer();
    for (var i = 0; i < palabras.length; i++) {
      final w = palabras[i].replaceAll('ﬁ', 'fi').replaceAll('ﬂ', 'fl');
      final partida = w.length > 1 && w.endsWith('-') && i + 1 < palabras.length && RegExp(r'^[a-záéíóúñü]').hasMatch(palabras[i + 1]);
      final parte = partida ? w.substring(0, w.length - 1) : w;
      inicios.add(b.length);
      b.write(plegar(parte));
      finales.add(b.length);
      if (!partida && i + 1 < palabras.length) b.write(' ');
    }
    texto = b.toString();
  }

  final List<String> palabras;
  final List<Rect> cajas;
  final List<int> inicios = [], finales = [];
  late final String texto;
}

class IndiceTexto {
  IndiceTexto._(this._paginas);

  final List<_Pagina> _paginas;
  int get paginas => _paginas.length;

  static IndiceTexto desdeJson(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final ps = <_Pagina>[];
    for (final p in (j['paginas'] as List? ?? const [])) {
      final m = p as Map<String, dynamic>;
      final t = (m['t'] as String? ?? '');
      final palabras = t.isEmpty ? <String>[] : t.split(' ');
      final c = (m['c'] as List? ?? const []).cast<num>();
      final cajas = <Rect>[
        for (var i = 0; i + 3 < c.length && i ~/ 4 < palabras.length; i += 4) Rect.fromLTRB(c[i] / 10000, c[i + 1] / 10000, c[i + 2] / 10000, c[i + 3] / 10000),
      ];
      // Si no cuadran (no debería), se queda con las que tienen caja.
      ps.add(_Pagina(palabras.sublist(0, cajas.length), cajas));
    }
    return IndiceTexto._(ps);
  }

  /// Todas las coincidencias de [consulta], en orden (como mucho [maximo]).
  List<ResultadoBusqueda> buscar(String consulta, {int maximo = 500}) {
    final q = plegar(consulta.trim().replaceAll(RegExp(r'\s+'), ' '));
    if (q.length < 2) return const [];
    final out = <ResultadoBusqueda>[];
    for (var n = 0; n < _paginas.length && out.length < maximo; n++) {
      final p = _paginas[n];
      var desde = 0;
      while (out.length < maximo) {
        final i = p.texto.indexOf(q, desde);
        if (i < 0) break;
        final f = i + q.length;
        // Palabras que toca la coincidencia.
        final ws = [
          for (var w = 0; w < p.inicios.length; w++)
            if (p.inicios[w] < f && p.finales[w] > i) w
        ];
        if (ws.isNotEmpty) {
          final a = (ws.first - 6).clamp(0, p.palabras.length), b = (ws.last + 7).clamp(0, p.palabras.length);
          final antes = p.palabras.sublist(a, ws.first).join(' ');
          final hallado = p.palabras.sublist(ws.first, ws.last + 1).join(' ');
          final despues = p.palabras.sublist(ws.last + 1, b).join(' ');
          final fragmento = '${a > 0 ? '… ' : ''}$antes${antes.isEmpty ? '' : ' '}$hallado${despues.isEmpty ? '' : ' '}$despues${b < p.palabras.length ? ' …' : ''}';
          final ini = (a > 0 ? 2 : 0) + antes.length + (antes.isEmpty ? 0 : 1);
          out.add(ResultadoBusqueda(pagina: n, cajas: [for (final w in ws) p.cajas[w]], fragmento: fragmento, inicio: ini, fin: ini + hallado.length));
        }
        desde = f;
      }
    }
    return out;
  }
}
