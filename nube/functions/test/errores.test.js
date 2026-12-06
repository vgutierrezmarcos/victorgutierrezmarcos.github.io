import { test } from 'node:test';
import assert from 'node:assert/strict';
import { atender, limpiar, MAX_POR_DIA } from '../src/errores.js';

function dep(n = 1) {
  const d = { guardados: [], correos: [] };
  d.guardar = async (r) => { d.guardados.push(r); return 'id1'; };
  d.correo = async (a, h, resp) => { d.correos.push({ a, h, resp }); };
  d.contarIp = async () => n;
  return d;
}
const pide = (cuerpo, d, extra = {}) => atender({ metodo: 'POST', cabeceras: { origin: 'https://www.victorgutierrezmarcos.es', 'x-forwarded-for': '1.2.3.4', ...extra }, cuerpo }, d);

test('guarda, avisa por correo y contesta ok', async () => {
  const d = dep();
  const r = await pide({ descripcion: 'El tema 3.A.27 no carga', donde: 'https://www…/3A27.html', correo: 'ana@x.es', origen: 'web', tecnico: { errores: ['TypeError: x'], sesion: true } }, d);
  assert.equal(r.estado, 200);
  assert.equal(r.cabeceras['Access-Control-Allow-Origin'], 'https://www.victorgutierrezmarcos.es');
  assert.equal(d.guardados.length, 1);
  assert.match(d.correos[0].a, /^Error reportado \(web\) · El tema 3\.A\.27 no carga$/);
  assert.equal(d.correos[0].resp, 'ana@x.es');
  assert.match(d.correos[0].h, /TypeError: x/);
});

test('sin descripción, 400; trampa rellenada, ok sin guardar; demasiados, 429', async () => {
  assert.equal((await pide({ descripcion: ' ' }, dep())).estado, 400);
  const d = dep();
  assert.equal((await pide({ descripcion: 'hola hola', web: 'spam' }, d)).estado, 200);
  assert.equal(d.guardados.length, 0);
  assert.equal((await pide({ descripcion: 'hola hola' }, dep(MAX_POR_DIA + 1))).estado, 429);
});

test('limpia: correo no válido fuera, campos desconocidos fuera, tamaños máximos', () => {
  const r = limpiar({ descripcion: 'x'.repeat(5000), correo: 'no-es-correo', raro: 1, tecnico: { errores: Array(50).fill('e') } });
  assert.equal(r.descripcion.length, 4000);
  assert.equal(r.correo, '');
  assert.equal(r.raro, undefined);
  assert.equal(r.tecnico.errores.length, 20);
});
