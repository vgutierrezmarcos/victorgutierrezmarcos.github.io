import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfx/pdfx.dart';
import 'package:tcee_app/features/temario/busqueda_tema.dart';
import 'package:tcee_app/features/temario/visor_tema.dart';

/// PDF de mentira: [n] páginas A4 sin imagen (render devuelve null: se ve el número).
class _Doc implements PdfDocument {
  _Doc(this.n);
  final int n;
  @override
  int get pagesCount => n;
  @override
  Future<PdfPage> getPage(int pageNumber, {bool autoCloseAndroid = false}) async => _Pagina();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Pagina implements PdfPage {
  @override
  double get width => 595;
  @override
  double get height => 842;
  @override
  Future<void> close() async {}
  @override
  Future<PdfPageImage?> render({required double width, required double height, PdfPageImageFormat format = PdfPageImageFormat.png, String? backgroundColor, Rect? cropRect, int quality = 100, bool forPrint = false, bool removeTempFile = true}) async => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late ControladorVisor control;
  late List<int> paginas;

  Future<void> abrir(WidgetTester t, {List<ResultadoBusqueda> resaltados = const []}) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    control = ControladorVisor();
    paginas = [];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: VisorTema(documento: _Doc(10), fuente: null, miUid: '', controlador: control, alCambiarPagina: paginas.add, resaltados: resaltados),
      ),
    ));
    await t.pumpAndSettle();
  }

  // La página que se ve (la última que ha avisado el visor; al abrir, la 1).
  int pagina() => paginas.isEmpty ? 1 : paginas.last;

  testWidgets('el teclado mueve el tema: AvPág, espacio, flechas, Inicio y Fin', (t) async {
    await abrir(t);
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    expect(pagina(), greaterThanOrEqualTo(3)); // dos pantallas de 740 px ≈ página 3 (cada una mide ~560)
    await t.sendKeyEvent(LogicalKeyboardKey.end);
    await t.pumpAndSettle();
    expect(pagina(), 10);
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.pumpAndSettle();
    expect(pagina(), 1);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(pagina(), 2);
    for (var i = 0; i < 8; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await t.pumpAndSettle();
    expect(pagina(), 1);
  });

  testWidgets('al soltar el dedo rápido sigue deslizándose y pasa varias páginas', (t) async {
    await abrir(t);
    await t.fling(find.byType(VisorTema), const Offset(0, -300), 4000);
    await t.pumpAndSettle();
    // 300 px arrastrados no llegan a la página 2; con la inercia, varias más.
    expect(pagina(), greaterThanOrEqualTo(4));
    // Un toque para la inercia: tras un lanzamiento y un toque, no sigue bajando.
    await t.fling(find.byType(VisorTema), const Offset(0, -200), 3000);
    await t.pump(const Duration(milliseconds: 50));
    await t.tapAt(const Offset(200, 400));
    final antes = pagina();
    await t.pumpAndSettle();
    expect(pagina(), lessThanOrEqualTo(antes + 1));
  });

  testWidgets('la barra lateral se arrastra hasta el final', (t) async {
    await abrir(t);
    await t.dragFrom(const Offset(395, 30), const Offset(0, 760));
    await t.pumpAndSettle();
    expect(pagina(), 10);
  });

  testWidgets('un resultado de la búsqueda lleva a su página', (t) async {
    const r = ResultadoBusqueda(pagina: 6, cajas: [Rect.fromLTRB(0.1, 0.5, 0.3, 0.52)], fragmento: 'x', inicio: 0, fin: 1);
    await abrir(t, resaltados: const [r]);
    control.mostrar(r);
    await t.pumpAndSettle();
    expect(pagina(), 7);
  });
}
