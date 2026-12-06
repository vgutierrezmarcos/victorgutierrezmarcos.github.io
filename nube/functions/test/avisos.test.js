import { test } from 'node:test';
import assert from 'node:assert/strict';
import { asuntoReporte, correoReporte, asuntoSugerencia, correoSugerencia } from '../src/avisos.js';

test('reporte: clave oficial en verde, la elegida marcada y la explicación', () => {
  const r = { examen: 'OEP2024', numero: 7, motivo: 'respuesta', elegida: 'b', comentario: 'Creo que es la c', nombre: 'Ana', correo: 'a@b.c' };
  const p = { enunciado: '¿Qué es <x>?', opciones: { a: 'uno', b: 'dos', c: 'tres' }, respuesta: ['c'], temas: ['3.A.8'] };
  const e = { clave: 'La c', desarrollo: 'Porque sí.\n\nY más.', opciones: { a: { texto: 'no' } }, fuentes: ['Varian'] };
  assert.equal(asuntoReporte(r), 'Reporte test · OEP2024 n.º 7 · La respuesta correcta está mal');
  const h = correoReporte(r, p, e);
  assert.match(h, /tres <b>\(clave oficial\)<\/b>/);
  assert.match(h, /dos <b>\(elegida\)<\/b>/);
  assert.match(h, /¿Qué es &lt;x&gt;\?/);
  assert.match(h, /<li><b>a\)<\/b> no<\/li>/);
});

test('sugerencia: asunto con tema y tipo, y nada del usuario', () => {
  const s = { tema: '3.A.8', recurso: 'tema', tipo: 'poco_claro', apartado: 'II.1', cita: 'texto', duda: 'no se entiende', propuesta: 'decir X', origen: 'conector', uid: 'NO-DEBE-SALIR' };
  assert.equal(asuntoSugerencia(s), 'Sugerencia nueva · 3.A.8 · tema · poco claro');
  const h = correoSugerencia(s, 'tcee');
  assert.match(h, /no se entiende/);
  assert.doesNotMatch(h, /NO-DEBE-SALIR/);
});
