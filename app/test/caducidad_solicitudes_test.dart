import 'package:flutter_test/flutter_test.dart';
import 'package:tcee_app/data/models/red.dart';

/// Caducidad de las búsquedas de preparador y de las peticiones de clase
/// suelta (Víctor, 8/12/2026): 2 semanas desde que se publican o se renuevan
/// (las clases sueltas, también al pasar la hora de la clase).
void main() {
  final hoy = DateTime(2026, 12, 8, 10);

  test('búsqueda: la ven los preparadores 2 semanas desde que se publica o se renueva', () {
    final b = Busqueda(id: 'b', alumno: 'a', creada: hoy, updatedAt: hoy);
    expect(b.caduca, DateTime(2026, 12, 22, 10));
    expect(b.vigente(hoy.add(const Duration(days: 13))), isTrue);
    expect(b.vigente(hoy.add(const Duration(days: 15))), isFalse);
    expect(b.caducada(hoy.add(const Duration(days: 15))), isTrue);
    // Cerrada: no la ven aunque no haya caducado.
    expect(Busqueda(id: 'b', alumno: 'a', creada: hoy, updatedAt: hoy, estado: 'cerrada').vigente(hoy), isFalse);
    // Al renovarla (copyWith pone updatedAt = ahora), vuelve a contar desde hoy.
    expect(b.copyWith().caduca.isAfter(b.caduca), isTrue);
    expect(diaDeMes(b.caduca), '22 de diciembre');
  });

  test('clase suelta: 2 semanas o hasta la clase, lo que llegue antes', () {
    final pronto = Sustitucion(id: 's', alumno: 'a', fecha: hoy.add(const Duration(days: 3)), creada: hoy, updatedAt: hoy);
    expect(pronto.caduca, pronto.fecha); // la clase es antes de las 2 semanas
    expect(pronto.renovable, isFalse);
    expect(pronto.disponible(hoy), isTrue);
    expect(pronto.disponible(hoy.add(const Duration(days: 4))), isFalse);

    final lejos = Sustitucion(id: 's', alumno: 'a', fecha: hoy.add(const Duration(days: 40)), creada: hoy, updatedAt: hoy);
    expect(lejos.caduca, DateTime(2026, 12, 22, 10));
    expect(lejos.renovable, isTrue);
    expect(lejos.disponible(hoy.add(const Duration(days: 15))), isFalse);
    // Aunque haya caducado para el tablón, la clase sigue en pie (vigente) y se puede renovar.
    expect(lejos.vigente(hoy.add(const Duration(days: 15))), isTrue);
  });
}
