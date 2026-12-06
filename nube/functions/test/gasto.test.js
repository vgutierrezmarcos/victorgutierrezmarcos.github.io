import { test } from 'node:test';
import assert from 'node:assert/strict';
import { procesar, LIMITE } from '../src/gasto.js';

function dep(inicial) {
  const d = { guardado: inicial, correos: [], cortes: 0 };
  d.estado = { leer: async () => d.guardado, guardar: async (e) => { d.guardado = e; } };
  d.desglose = async () => [{ servicio: 'Cloud Run', concepto: 'Salida a Internet', coste: 0.08 }];
  d.cortar = async () => { d.cortes++; };
  d.correo = async (asunto, html) => { d.correos.push({ asunto, html }); };
  return d;
}
const msg = (coste, atributos) => ({ datos: { costAmount: coste, costIntervalStart: '2026-12-01T08:00:00Z' }, atributos });

test('avisa con cada subida, no si no cambia, y dice cuánto queda', async () => {
  const d = dep();
  assert.equal((await procesar(msg(0), d)).aviso, false);
  assert.equal(d.correos.length, 0);
  assert.equal((await procesar(msg(0.03), d)).aviso, true);
  assert.match(d.correos[0].asunto, /0,03 € este mes, quedan 4,97 €/);
  assert.match(d.correos[0].html, /Salida a Internet/);
  assert.equal((await procesar(msg(0.03), d)).aviso, false);
  assert.equal((await procesar(msg(1.2), d)).aviso, true);
  assert.equal(d.correos.length, 2);
});

test('corta una vez al llegar al límite', async () => {
  const d = dep({ mes: '2026-12', ultimo: 4.9, cortado: false });
  const h = await procesar(msg(LIMITE + 0.2), d);
  assert.equal(h.corte, true);
  assert.equal(d.cortes, 1);
  assert.match(d.correos[0].asunto, /cortado/);
  await procesar(msg(LIMITE + 0.5), d);
  assert.equal(d.cortes, 1);
});

test('mes nuevo: vuelve a empezar', async () => {
  const d = dep({ mes: '2026-11', ultimo: 5.1, cortado: true });
  assert.equal((await procesar(msg(0.01), d)).aviso, true);
  assert.equal(d.guardado.cortado, false);
});

test('simulacro: ni corta ni guarda, y el asunto lo dice', async () => {
  const d = dep({ mes: '2026-12', ultimo: 1, cortado: false });
  const h = await procesar(msg(5, { simulacro: '1' }), d);
  assert.equal(h.corte, true);
  assert.equal(d.cortes, 0);
  assert.equal(d.guardado.ultimo, 1);
  assert.match(d.correos[0].asunto, /^\[Prueba\]/);
  assert.match(d.correos[0].html, /aquí se cortaría/);
});

test('si no puede cortar, aviso urgente y no se da por cortado', async () => {
  const d = dep({ mes: '2026-12', ultimo: 4, cortado: false });
  d.cortar = async () => { throw new Error('403'); };
  await assert.rejects(procesar(msg(5.3), d));
  assert.match(d.correos[0].asunto, /URGENTE/);
  assert.equal(d.guardado.cortado, false);
});
