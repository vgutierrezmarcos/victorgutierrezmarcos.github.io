import { test } from 'node:test';
import assert from 'node:assert/strict';
import { tocaLanzar } from '../src/proceso.js';

test('en horario de oficina de Madrid, siempre; fuera, solo cada media hora', () => {
  assert.equal(tocaLanzar(new Date('2026-12-07T09:14:00Z')), true); // lunes 10:14 en Madrid
  assert.equal(tocaLanzar(new Date('2026-12-07T19:58:00Z')), true); // lunes 20:58
  assert.equal(tocaLanzar(new Date('2026-12-07T20:14:00Z')), false); // lunes 21:14
  assert.equal(tocaLanzar(new Date('2026-12-07T20:30:00Z')), true); // lunes 21:30
  assert.equal(tocaLanzar(new Date('2026-12-06T10:14:00Z')), false); // domingo 11:14
  assert.equal(tocaLanzar(new Date('2026-12-06T10:01:00Z')), true); // domingo 11:01
  assert.equal(tocaLanzar(new Date('2026-07-06T06:00:00Z')), true); // lunes 8:00 en verano (UTC+2)
  assert.equal(tocaLanzar(new Date('2026-07-06T05:58:00Z')), false); // lunes 7:58 en verano
});
