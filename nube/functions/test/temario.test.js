import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { atender, prefijoAcceso, LIMITE_MES, HORAS_ACCESO } from '../src/temario.js';
import { firmarGet } from '../src/r2.js';

const AHORA = 1_800_000_000;
const ficheros = { 'manifiesto.json': '{"temas":[]}', 'oposicion/temario/tercer-ejercicio/3A08.pdf': 'PDF' };
function dep(extra = {}) {
  let usados = 0;
  return {
    urlBase: 'https://g.example/temario', secreto: 'secreto', apiKey: 'k', ahora: () => AHORA,
    leer: async (k) => (k in ficheros ? new Response(ficheros[k], { headers: { 'content-length': String(ficheros[k].length) } }) : new Response('', { status: 404 })),
    contador: { usados: async () => usados, sumar: async (n) => { usados += n; } },
    fetchFn: async () => new Response(JSON.stringify({ users: [{ localId: 'u', providerUserInfo: [{ providerId: 'google.com' }] }] })),
    ...extra,
  };
}
const pide = (ruta, cab = {}, d = dep()) => atender({ metodo: 'GET', ruta, cabeceras: cab }, d);

test('la firma es la del Worker (HMAC con «temario:» y 16 bytes)', () => {
  const esperada = createHmac('sha256', 'temario:secreto').update('acceso:123').digest('hex').slice(0, 32);
  assert.equal(prefijoAcceso(123, 'secreto'), `123.${esperada}`);
});

test('manifiesto público, acceso con cuenta de Google, fichero con firma', async () => {
  const d = dep();
  assert.equal((await pide('/temario/manifiesto', {}, d)).estado, 200);
  assert.equal((await pide('/temario/acceso', {}, d)).estado, 401);
  const sinGoogle = dep({ fetchFn: async () => new Response(JSON.stringify({ users: [{ localId: 'u', providerUserInfo: [] }] })) });
  assert.equal((await pide('/temario/acceso', { authorization: 'Bearer t' }, sinGoogle)).estado, 401);
  const r = await pide('/temario/acceso', { authorization: 'Bearer t', origin: 'https://www.victorgutierrezmarcos.es' }, d);
  assert.equal(r.estado, 200);
  assert.equal(r.cabeceras['Access-Control-Allow-Origin'], 'https://www.victorgutierrezmarcos.es');
  const { base, expira } = JSON.parse(r.cuerpo);
  assert.equal(expira, AHORA + HORAS_ACCESO * 3600);
  assert.ok(base.startsWith('https://g.example/temario/t/'));
  const f = await pide(new URL(base + 'oposicion/temario/tercer-ejercicio/3A08.pdf').pathname.replace('/temario', ''), {}, d);
  assert.equal(f.estado, 200);
  assert.equal(f.cabeceras['Content-Type'], 'application/pdf');
  assert.equal(await new Response(f.cuerpo).text(), 'PDF');
  assert.equal((await pide(`/t/${prefijoAcceso(AHORA + 100, 'otro')}/oposicion/temario/tercer-ejercicio/3A08.pdf`, {}, d)).estado, 403);
  assert.equal((await pide(`/t/${prefijoAcceso(AHORA - 1, 'secreto')}/oposicion/temario/tercer-ejercicio/3A08.pdf`, {}, d)).estado, 403);
  assert.equal((await pide(`/t/${prefijoAcceso(AHORA + 100, 'secreto')}/manifiesto.json`, {}, d)).estado, 404);
  assert.equal((await pide(`/t/${prefijoAcceso(AHORA + 100, 'secreto')}/../x.pdf`, {}, d)).estado, 404);
});

test('freno: pasado el límite del mes, 503', async () => {
  const d = dep({ contador: { usados: async () => LIMITE_MES + 1, sumar: async () => {} } });
  assert.equal((await pide('/temario/manifiesto', {}, d)).estado, 503);
});

test('la firma S3 de R2 lleva credencial, región auto y cabeceras firmadas', () => {
  const { url, cabeceras } = firmarGet({ cuenta: 'c', bucket: 'b', clave: 'a b/ñ.pdf', id: 'ID', secreto: 'S', rango: 'bytes=0-9', ahora: new Date('2026-12-06T17:00:00Z') });
  assert.equal(url, 'https://c.r2.cloudflarestorage.com/b/a%20b/%C3%B1.pdf');
  assert.match(cabeceras.authorization, /^AWS4-HMAC-SHA256 Credential=ID\/20261206\/auto\/s3\/aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/);
});
