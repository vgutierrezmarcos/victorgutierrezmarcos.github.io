// Copia en Google del servidor de temas revisados del Worker (mcp/worker/src/temarioPrivado.ts):
// mismas rutas, misma firma, mismo almacén. Es la tercera vía de la web y de la app cuando
// Cloudflare no contesta (bloqueos de LaLiga a IP de Cloudflare, 6/12/2026).
//
//   GET /temario/manifiesto             el índice (público)
//   GET /temario/acceso                 con «Authorization: Bearer <ID token de Firebase>» → { base, expira }
//   GET /t/<caducidad>.<firma>/<ruta>   el fichero, con Range
//
// Freno de gasto: como mucho LIMITE_MES bytes servidos al mes (contador en Firestore); pasado
// eso contesta 503 y la web y la app se quedan con Cloudflare.

import { createHmac } from 'node:crypto';

export const HORAS_ACCESO = 12;
export const LIMITE_MES = 30 * 1024 ** 3; // 30 GB ≈ 3,5 € de salida a Internet
const ORIGENES = ['https://www.victorgutierrezmarcos.es', 'https://victorgutierrezmarcos.es'];
const PROVEEDORES_CUENTA = ['google.com', 'apple.com'];
const TIPOS = {
  pdf: 'application/pdf',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  html: 'text/html; charset=utf-8',
  svg: 'image/svg+xml',
  png: 'image/png',
  webp: 'image/webp',
  jpg: 'image/jpeg',
  css: 'text/css; charset=utf-8',
  json: 'application/json; charset=utf-8',
  zip: 'application/zip',
};
const RUTA_VALIDA = /^(?!.*\.\.)(?!.*\/\/)[\w\-./ ()áéíóúñÁÉÍÓÚÑ]+\.(pdf|docx|html|svg|png|webp|jpg|css|json|zip)$/;

/** La misma firma que el Worker (prefijoAcceso). */
export function prefijoAcceso(caducidad, secreto) {
  const firma = createHmac('sha256', `temario:${secreto}`).update(`acceso:${caducidad}`).digest().subarray(0, 16).toString('hex');
  return `${caducidad}.${firma}`;
}

function iguales(a, b) {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

export function cors(origen) {
  const local = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origen ?? '');
  return ORIGENES.includes(origen) || local
    ? { 'Access-Control-Allow-Origin': origen, 'Access-Control-Allow-Headers': 'Authorization, Range', 'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS', 'Access-Control-Expose-Headers': 'Content-Length, Content-Range', Vary: 'Origin' }
    : {};
}

const json = (cuerpo, estado, cabeceras) => ({ estado, cabeceras: { ...cabeceras, 'Content-Type': TIPOS.json, 'Cache-Control': 'no-store' }, cuerpo: JSON.stringify(cuerpo) });

/** Igual que cuentaDelIdToken del Worker: solo cuentas de Google o Apple activas. */
export async function cuentaDelIdToken(apiKey, idToken, fetchFn = fetch) {
  const r = await fetchFn(`https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(apiKey)}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ idToken }),
  });
  if (!r.ok) return null;
  const c = await r.json().catch(() => ({}));
  const u = c.users?.[0];
  if (!u?.localId || u.disabled) return null;
  const p = (u.providerUserInfo ?? []).map((x) => x.providerId ?? '');
  return p.some((x) => PROVEEDORES_CUENTA.includes(x)) ? { uid: u.localId } : null;
}

/**
 * Atiende una petición. `peticion`: { metodo, ruta, cabeceras (en minúsculas) }.
 * `dep`: { urlBase, secreto, apiKey, leer(clave, rango) → Response de R2, contador: { usados(), sumar(n) },
 *          fetchFn, ahora() }.
 * Devuelve { estado, cabeceras, cuerpo } (cuerpo: texto, ReadableStream o null).
 */
export async function atender(peticion, dep) {
  const ahora = dep.ahora ?? (() => Math.floor(Date.now() / 1000));
  const cab = cors(peticion.cabeceras.origin);
  const ruta = peticion.ruta;
  if (peticion.metodo === 'OPTIONS') return { estado: 204, cabeceras: { ...cab, 'Access-Control-Max-Age': '86400' }, cuerpo: null };
  if (peticion.metodo !== 'GET' && peticion.metodo !== 'HEAD') return json({ error: 'Método no admitido' }, 405, cab);
  if (ruta === '/salud') return json({ ok: true }, 200, cab);

  if (ruta === '/temario/manifiesto' || ruta.startsWith('/t/')) {
    if ((await dep.contador.usados()) > LIMITE_MES) return json({ error: 'Esta vía está en pausa hasta el mes que viene.' }, 503, cab);
  }

  if (ruta === '/temario/manifiesto') return servir(peticion, dep, 'manifiesto.json', { ...cab, 'Cache-Control': 'public, max-age=300' });

  if (ruta === '/temario/acceso') {
    const token = /^Bearer\s+(.+)$/i.exec(peticion.cabeceras.authorization ?? '')?.[1];
    const usuario = token ? await cuentaDelIdToken(dep.apiKey, token, dep.fetchFn) : null;
    if (!usuario) return json({ error: 'Inicia sesión con Google para leer los temas revisados.' }, 401, cab);
    const caducidad = ahora() + HORAS_ACCESO * 3600;
    return json({ base: `${dep.urlBase}/t/${prefijoAcceso(caducidad, dep.secreto)}/`, expira: caducidad }, 200, cab);
  }

  if (ruta.startsWith('/t/')) {
    const m = /^\/t\/(\d+)\.([0-9a-f]{32})\/(.+)$/.exec(ruta);
    if (!m) return json({ error: 'No encontrado' }, 404, cab);
    const caducidad = Number(m[1]);
    if (caducidad < ahora()) return json({ error: 'El enlace ha caducado: vuelve a abrir el tema.' }, 403, cab);
    if (caducidad > ahora() + HORAS_ACCESO * 3600 + 60 || !iguales(m[2], prefijoAcceso(caducidad, dep.secreto).split('.')[1])) {
      return json({ error: 'Enlace no válido' }, 403, cab);
    }
    let clave;
    try {
      clave = decodeURIComponent(m[3]);
    } catch {
      return json({ error: 'No encontrado' }, 404, cab);
    }
    if (!RUTA_VALIDA.test(clave) || clave === 'manifiesto.json') return json({ error: 'No encontrado' }, 404, cab);
    return servir(peticion, dep, clave, { ...cab, 'Cache-Control': 'private, max-age=3600', 'X-Robots-Tag': 'noindex, nofollow' });
  }
  return json({ error: 'No encontrado' }, 404, cab);
}

async function servir(peticion, dep, clave, cabeceras) {
  const r = await dep.leer(clave, peticion.cabeceras.range);
  if (r.status === 404 || r.status === 403) return json({ error: 'No encontrado' }, 404, cabeceras);
  if (!r.ok) return json({ error: 'El almacén no contesta.' }, 502, cabeceras);
  const ext = clave.split('.').pop().toLowerCase();
  const nombre = clave.split('/').pop();
  const h = { ...cabeceras, 'Content-Type': TIPOS[ext] ?? 'application/octet-stream', 'Accept-Ranges': 'bytes' };
  for (const n of ['content-length', 'content-range', 'etag']) {
    const v = r.headers.get(n);
    if (v) h[n === 'etag' ? 'ETag' : n.replace(/(^|-)\w/g, (c) => c.toUpperCase())] = v;
  }
  if (ext === 'docx' || ext === 'zip') h['Content-Disposition'] = `attachment; filename*=UTF-8''${encodeURIComponent(nombre)}`;
  const largo = Number(r.headers.get('content-length') ?? 0);
  if (peticion.metodo === 'HEAD') {
    await r.body?.cancel?.();
    return { estado: r.status, cabeceras: h, cuerpo: null };
  }
  if (largo) await dep.contador.sumar(largo);
  return { estado: r.status, cabeceras: h, cuerpo: r.body };
}
