/// Adapta la página HTML de un tema revisado (la de la web, con su cabecera,
/// menús, buscador, aviso de cookies y Firebase) para leerla dentro de la app.
///
/// - Quita lo que es de la web: cabecera, menús, migas, pie, botones de
///   descarga (la app tiene los suyos), el párrafo con enlaces al resto de la
///   web y los scripts del sitio (buscador, cookies y Analytics, Firebase).
/// - Añade `<base href>` con la URL del HTML en el almacén privado del conector (dirección firmada): los gráficos (SVG) y
///   las hojas de estilo relativas se cargan de ahí con su tipo correcto
///   (raw.githubusercontent.com los serviría como texto y no se verían).
/// - Añade un script que lleva los enlaces internos (#…) al punto de la página
///   sin salir de ella y abre los externos fuera.
///
/// Se queda MathJax (fórmulas), el índice lateral y la licencia.
library;

/// Script del sitio que no se carga en la app (por el final de su ruta).
const _scriptsDeLaWeb = [
  'search-engine.js',
  'search-ui.js',
  'cookie-consent.js',
  'firebase-app.js',
  'firebase-auth.js',
  'firebase-firestore.js',
  'firebase-config.js',
  'auth.js',
  'app-banner.js',
];

const _estilosDeLaWeb = ['search-styles.css', 'cookie-consent.css'];

/// Estilo propio de la app: sin el margen de las páginas de la web, a todo el
/// ancho que haya (en la web el tema va a 1000 px; en el visor de la app, que
/// ya es una ventana aparte, se aprovecha la pantalla) y con el índice
/// plegado arriba (en el móvil no cabe al lado).
const _estiloApp = '''
<style id="tcee-app">
  body { margin: 0; }
  .main-content { padding: 0.5rem 1rem 2rem !important; margin-top: 0 !important; }
  .main-content::before { display: none !important; }
  .tema-layout { max-width: none; margin: 0; }
  @media (min-width: 1100px) { .tema-layout { grid-template-columns: 300px minmax(0, 1fr); gap: 1.5rem; } }
  .tema-documento { max-width: none; }
  img, svg { max-width: 100%; height: auto; }
  /* En el móvil nada puede ensanchar la página: fórmulas y tablas largas se
     desplazan por dentro. */
  html, body { overflow-x: hidden; }
  .tema-documento { min-width: 0; overflow-wrap: break-word; }
  mjx-container[display="true"] { display: block; overflow-x: auto; overflow-y: hidden; max-width: 100%; min-width: 0 !important; }
  table { display: block; max-width: 100%; overflow-x: auto; }
  pre { white-space: pre-wrap; }
</style>
''';

/// Enlaces dentro de la app: los #… desplazan la página (con `<base>`, el
/// navegador los tomaría por otra página); los demás se abren fuera.
const _scriptApp = '''
<script id="tcee-app-enlaces">
document.addEventListener('click', function (e) {
  var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
  if (!a) return;
  var href = a.getAttribute('href') || '';
  if (href.charAt(0) === '#') {
    e.preventDefault();
    var id = decodeURIComponent(href.slice(1));
    var destino = document.getElementById(id) || document.getElementsByName(id)[0];
    if (destino) destino.scrollIntoView({ behavior: 'smooth', block: 'start' });
    return;
  }
  if (/^(https?:|mailto:)/i.test(a.href)) {
    a.setAttribute('target', '_blank');
    a.setAttribute('rel', 'noopener');
  }
}, true);
</script>
''';

/// Búsqueda dentro del tema (lupa y Ctrl+F del lector; 7/12/2026): la app
/// llama a `tceeBuscar(texto)` (resalta y devuelve los fragmentos en JSON),
/// `tceeIr(n)` y `tceeLimpiar()`. Sin mayúsculas ni acentos. Ctrl+F, F3 y
/// Escape dentro del documento se avisan a la app (canal `TceeApp` en el
/// móvil; `postMessage` al marco padre en la web).
const scriptBusquedaApp = '''
<style id="tcee-app-busqueda-estilo">
mark.tcee-busq { background: rgba(255, 212, 0, .55); color: inherit; padding: 0; border-radius: 2px; }
mark.tcee-busq.tcee-actual { background: rgba(255, 152, 0, .85); outline: 2px solid #e65100; }
</style>
<script id="tcee-app-busqueda">
(function () {
  var marcas = [], actual = -1;
  function plegar(s) {
    var r = '';
    for (var i = 0; i < s.length; i++) {
      var c = s.charAt(i).toLowerCase(), d = c.normalize ? c.normalize('NFD').replace(/[\\u0300-\\u036f]/g, '') : c;
      r += d.length === 1 ? d : c.charAt(0);
    }
    return r;
  }
  function avisar(tipo) {
    if (window.TceeApp && window.TceeApp.postMessage) window.TceeApp.postMessage(tipo);
    else if (window.parent && window.parent !== window) window.parent.postMessage({ tcee: tipo }, '*');
  }
  document.addEventListener('keydown', function (e) {
    var k = (e.key || '').toLowerCase();
    if ((e.ctrlKey || e.metaKey) && k === 'f') { e.preventDefault(); avisar('buscar'); }
    else if (k === 'f3' || ((e.ctrlKey || e.metaKey) && k === 'g')) { e.preventDefault(); avisar(e.shiftKey ? 'anterior' : 'siguiente'); }
    else if (k === 'escape' && marcas.length) { avisar('cerrar'); }
  }, true);
  window.tceeLimpiar = function () {
    for (var i = 0; i < marcas.length; i++) {
      var m = marcas[i], p = m.parentNode;
      if (!p) continue;
      p.replaceChild(document.createTextNode(m.textContent), m);
      p.normalize();
    }
    marcas = []; actual = -1;
  };
  window.tceeIr = function (n) {
    if (!marcas.length) return -1;
    if (actual >= 0 && marcas[actual]) marcas[actual].classList.remove('tcee-actual');
    actual = ((n % marcas.length) + marcas.length) % marcas.length;
    marcas[actual].classList.add('tcee-actual');
    marcas[actual].scrollIntoView({ block: 'center', behavior: 'smooth' });
    return actual;
  };
  window.tceeBuscar = function (texto) {
    window.tceeLimpiar();
    var q = plegar(String(texto || '').replace(/\\s+/g, ' ').trim());
    if (q.length < 2) return JSON.stringify({ n: 0, f: [] });
    var raiz = document.querySelector('.tema-documento') || document.body;
    var w = document.createTreeWalker(raiz, NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) {
        var p = n.parentNode;
        if (!p || /^(SCRIPT|STYLE|NOSCRIPT)\$/.test(p.nodeName)) return NodeFilter.FILTER_REJECT;
        if (p.closest && p.closest('.tema-indice')) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var nodos = [], n, frag = [];
    while ((n = w.nextNode())) nodos.push(n);
    for (var i = 0; i < nodos.length && marcas.length < 500; i++) {
      var nodo = nodos[i], t = nodo.nodeValue, pl = plegar(t), pos = [], desde = 0, j;
      while ((j = pl.indexOf(q, desde)) >= 0) { pos.push(j); desde = j + q.length; }
      // De atrás adelante, para no mover las posiciones pendientes.
      var nuevas = [];
      for (var k = pos.length - 1; k >= 0; k--) {
        var resto = nodo.splitText(pos[k]);
        resto.splitText(q.length);
        var m = document.createElement('mark');
        m.className = 'tcee-busq';
        resto.parentNode.replaceChild(m, resto);
        m.appendChild(resto);
        var a = Math.max(0, pos[k] - 50), b = Math.min(t.length, pos[k] + q.length + 50);
        var antes = (a > 0 ? '… ' : '') + t.slice(a, pos[k]);
        nuevas.unshift({ m: m, f: { t: antes + t.slice(pos[k], pos[k] + q.length) + t.slice(pos[k] + q.length, b) + (b < t.length ? ' …' : ''), i: antes.length, j: antes.length + q.length } });
      }
      for (var x = 0; x < nuevas.length; x++) { marcas.push(nuevas[x].m); frag.push(nuevas[x].f); }
    }
    if (marcas.length) window.tceeIr(0);
    return JSON.stringify({ n: marcas.length, f: frag });
  };
})();
</script>
''';

/// [urlDocumento]: URL del HTML en el CDN (con el nombre del fichero). Con
/// [oscuro], la página sale en el tema oscuro de la web (`data-theme="dark"`
/// en `<html>`, que en la web pone search-ui.js: aquí no se carga).
String prepararHtmlRevisado(String html, {required String urlDocumento, bool oscuro = false}) {
  var h = html;

  // El modo claro u oscuro de la app, como lo entiende styles.css.
  final abreHtml = RegExp(r'<html\b([^>]*)>', caseSensitive: false).firstMatch(h);
  if (abreHtml != null) {
    final atributos = abreHtml.group(1)!.replaceAll(RegExp(r'\s*data-theme="[^"]*"'), '');
    h = h.replaceRange(abreHtml.start, abreHtml.end, '<html$atributos${oscuro ? ' data-theme="dark"' : ''}>');
  } else if (oscuro) {
    h = '<html data-theme="dark">$h</html>';
  }

  // Bloques de la web (cabecera, menús, migas, pie y botones de descarga).
  h = _quitarElemento(h, RegExp(r'<header\b[^>]*class="[^"]*\bsite-header\b'), 'header');
  h = _quitarElemento(h, RegExp(r'<nav\b[^>]*class="[^"]*\bmain-nav\b'), 'nav');
  h = _quitarElemento(h, RegExp(r'<nav\b[^>]*class="[^"]*\bsub-nav\b'), 'nav');
  h = _quitarElemento(h, RegExp(r'<nav\b[^>]*class="[^"]*\bbreadcrumb\b'), 'nav');
  h = _quitarElemento(h, RegExp(r'<footer\b[^>]*class="[^"]*\bsite-footer\b'), 'footer');
  h = _quitarElemento(h, RegExp(r'<div\b[^>]*class="[^"]*\btema-descargas\b'), 'div');
  h = _quitarElemento(h, RegExp(r'<section\b[^>]*class="[^"]*\btema-oposicion\b'), 'section');

  // Scripts y estilos del sitio.
  h = h.replaceAllMapped(RegExp(r'<script\b[^>]*\bsrc="([^"]*)"[^>]*>\s*</script>', caseSensitive: false), (m) {
    final src = m.group(1)!.split('?').first;
    return _scriptsDeLaWeb.any(src.endsWith) ? '' : m.group(0)!;
  });
  h = h.replaceAllMapped(RegExp(r'<link\b[^>]*>', caseSensitive: false), (m) {
    final l = m.group(0)!;
    final href = RegExp(r'href="([^"]*)"').firstMatch(l)?.group(1) ?? '';
    if (RegExp(r'rel="(canonical|icon)"').hasMatch(l)) return '';
    return _estilosDeLaWeb.any(href.endsWith) ? '' : l;
  });

  // <base> lo primero del <head>, para que valga para todo lo que sigue.
  final base = '<base href="${_atributo(urlDocumento)}">';
  final head = RegExp(r'<head\b[^>]*>', caseSensitive: false).firstMatch(h);
  h = head == null ? '$base$h' : h.replaceRange(head.end, head.end, '\n$base');

  final cierreHead = h.toLowerCase().indexOf('</head>');
  h = cierreHead < 0 ? '$_estiloApp$h' : h.replaceRange(cierreHead, cierreHead, _estiloApp);
  final cierreBody = h.toLowerCase().lastIndexOf('</body>');
  h = cierreBody < 0 ? '$h$_scriptApp$scriptBusquedaApp' : h.replaceRange(cierreBody, cierreBody, '$_scriptApp$scriptBusquedaApp');
  return h;
}

String _atributo(String s) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

/// Quita el primer elemento que empieza donde casa [apertura], hasta su
/// etiqueta de cierre (contando los anidados del mismo [tag]).
String _quitarElemento(String html, RegExp apertura, String tag) {
  final m = apertura.firstMatch(html);
  if (m == null) return html;
  final abre = RegExp('<$tag\\b', caseSensitive: false);
  final cierra = RegExp('</$tag\\s*>', caseSensitive: false);
  var nivel = 0;
  var i = m.start;
  while (i < html.length) {
    final a = _siguiente(abre, html, i);
    final c = _siguiente(cierra, html, i);
    if (c == null) return html; // mal formado: mejor no tocar
    if (a != null && a.start < c.start) {
      nivel++;
      i = a.end;
    } else {
      nivel--;
      i = c.end;
      if (nivel == 0) return html.replaceRange(m.start, i, '');
    }
  }
  return html;
}

Match? _siguiente(RegExp re, String s, int desde) {
  final it = re.allMatches(s, desde).iterator;
  return it.moveNext() ? it.current : null;
}
