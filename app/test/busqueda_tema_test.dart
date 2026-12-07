import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tcee_app/features/temario/busqueda_tema.dart';
import 'package:tcee_app/features/temario/visor_html_comun.dart';

String _indice(List<String> paginas) => jsonEncode({
      'v': 1,
      'paginas': [
        for (final t in paginas)
          {
            't': t,
            'c': [for (var i = 0; i < t.split(' ').length; i++) ...[i * 100, 1000, i * 100 + 90, 1200]],
          },
      ],
    });

void main() {
  test('la dirección del texto sale de la del PDF', () {
    expect(urlTextoDePdf('https://x/a/3A27.pdf'), 'https://x/a/3A27.texto.json');
    expect(urlTextoDePdf('https://x/t/1.ab/oposicion/temario/3A27-repaso.pdf'), 'https://x/t/1.ab/oposicion/temario/3A27-repaso.texto.json');
    expect(urlTextoDePdf('https://x/a/b.PDF?v=2'), 'https://x/a/b.texto.json?v=2');
  });

  test('sin mayúsculas ni acentos, con varias palabras y en varias páginas', () {
    final i = IndiceTexto.desdeJson(_indice(['La Economía de la información', 'teoría económica y economia']));
    expect(i.paginas, 2);
    final r = i.buscar('economia');
    expect(r.map((x) => x.pagina), [0, 1]); // «económica» no es «economía»
    expect(i.buscar('ECONOMÍA DE LA').length, 1);
    expect(i.buscar('de la').first.cajas.length, 2);
    expect(i.buscar('x'), isEmpty); // menos de dos letras
    expect(i.buscar('nada que ver'), isEmpty);
  });

  test('une las palabras partidas con guion al final de la línea', () {
    final i = IndiceTexto.desdeJson(_indice(['modelos de nego- ciación salarial']));
    final r = i.buscar('negociación');
    expect(r.length, 1);
    expect(r.first.cajas.length, 2);
    // Un guion de verdad («Heckscher-Ohlin») no se toca.
    expect(IndiceTexto.desdeJson(_indice(['modelo Heckscher-Ohlin'])).buscar('heckscher-ohlin').length, 1);
  });

  test('fragmento con lo encontrado señalado', () {
    final i = IndiceTexto.desdeJson(_indice(['uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece']));
    final r = i.buscar('ocho').first;
    expect(r.fragmento.substring(r.inicio, r.fin), 'ocho');
    expect(r.fragmento, startsWith('… '));
    expect(r.cajas.first.left, closeTo(0.07, 0.001));
  });

  test('la respuesta del HTML (también como texto entre comillas, como llega en Android)', () {
    const crudo = '{"n":1,"f":[{"t":"… la economía","i":5,"j":13}]}';
    expect(fragmentosDeRespuesta(crudo).single.texto, '… la economía');
    expect(fragmentosDeRespuesta(jsonEncode(crudo)).single.inicio, 5);
    expect(fragmentosDeRespuesta(''), isEmpty);
    expect(fragmentosDeRespuesta('no es json'), isEmpty);
  });

  test('un índice de verdad (scripts/texto_pdf.py): 3.A.27 anterior', () {
    final f = File('../oposicion/temario/tercer-ejercicio/anterior/3A27.texto.json');
    if (!f.existsSync()) return;
    final i = IndiceTexto.desdeJson(f.readAsStringSync());
    expect(i.paginas, greaterThan(20));
    final r = i.buscar('salarios de eficiencia');
    expect(r, isNotEmpty);
    for (final x in r) {
      for (final c in x.cajas) {
        expect(c.left >= 0 && c.right <= 1 && c.top >= 0 && c.bottom <= 1 && c.width > 0 && c.height > 0, isTrue);
      }
    }
    expect(i.buscar('SHAPIRO').length, greaterThan(0));
  });
}
