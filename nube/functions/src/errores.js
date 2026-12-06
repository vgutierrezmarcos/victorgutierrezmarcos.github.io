// «Reportar un error» de la web y de la app (Víctor, 6/12/2026: «si cualquier cosa no funciona, que
// puedan reportar un error para que se intente solucionar»).
//
//   POST /reportarError  { descripcion, donde, correo?, origen: web|app|app-web, tecnico: {…}, web?: '' }
//
// Va por Google Cloud (no por el Worker de Cloudflare) para que funcione aunque Cloudflare esté
// bloqueado y sin iniciar sesión. Guarda el reporte en Firestore (errores/{id}, sin acceso desde
// los clientes: solo la cuenta de servicio) y manda un correo a Víctor al momento. Contra el spam:
// campo trampa «web» (las personas no lo ven), tamaños máximos y como mucho MAX_POR_DIA por IP.

import { createHash } from 'node:crypto';

export const MAX_POR_DIA = 8;
const ORIGENES = ['https://www.victorgutierrezmarcos.es', 'https://victorgutierrezmarcos.es'];
const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]).replace(/\n/g, '<br>');
const corta = (s, n) => (typeof s === 'string' ? s.slice(0, n) : '');

export function cors(origen) {
  const local = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origen ?? '');
  return ORIGENES.includes(origen) || local
    ? { 'Access-Control-Allow-Origin': origen, 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', Vary: 'Origin' }
    : {};
}

/** Lo que se guarda: solo campos conocidos y con tamaño máximo. null si no vale. */
export function limpiar(c) {
  if (!c || typeof c !== 'object') return null;
  const descripcion = corta(c.descripcion, 4000).trim();
  if (descripcion.length < 3) return null;
  const correo = corta(c.correo, 200).trim();
  const t = c.tecnico && typeof c.tecnico === 'object' ? c.tecnico : {};
  const lista = (x, n, largo) => (Array.isArray(x) ? x.slice(-n).map((y) => corta(typeof y === 'string' ? y : JSON.stringify(y), largo)) : []);
  return {
    descripcion,
    donde: corta(c.donde, 500),
    correo: /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(correo) ? correo : '',
    origen: ['web', 'app', 'app-web'].includes(c.origen) ? c.origen : 'web',
    tecnico: {
      navegador: corta(t.navegador, 400),
      version: corta(t.version, 60),
      plataforma: corta(t.plataforma, 120),
      pantalla: corta(t.pantalla, 60),
      sesion: t.sesion === true,
      servidor: corta(t.servidor, 200),
      errores: lista(t.errores, 20, 600),
      peticiones: lista(t.peticiones, 20, 300),
    },
  };
}

export function asunto(r) {
  const que = r.descripcion.replace(/\s+/g, ' ').slice(0, 70);
  return `Error reportado (${r.origen}) · ${que}${r.descripcion.length > 70 ? '…' : ''}`;
}

export function cuerpo(r, id) {
  const t = r.tecnico;
  const fila = (k, v) => (v ? `<tr><td style="padding:2px 12px 2px 0;color:#666;vertical-align:top">${k}</td><td>${esc(v)}</td></tr>` : '');
  const lista = (titulo, xs) => (xs.length ? `<h3 style="color:#5F2987;margin-bottom:4px">${titulo}</h3><pre style="white-space:pre-wrap;font-size:12px;background:#f5f5f5;padding:8px">${esc(xs.join('\n'))}</pre>` : '');
  return `<div style="font-family:Georgia,serif;max-width:720px;color:#222">
<h2 style="color:#5F2987;margin-bottom:4px">Han reportado un error</h2>
<div style="border-left:4px solid #C9A227;padding:8px 12px;background:#faf7ee"><p style="margin:0">${esc(r.descripcion)}</p></div>
<table style="font-size:14px;border-collapse:collapse;margin-top:10px">
${fila('Dónde', r.donde)}${fila('Desde', r.origen)}${fila('Contestar a', r.correo || '(no ha dejado correo)')}
${fila('Versión', t.version)}${fila('Navegador', t.navegador)}${fila('Sistema', t.plataforma)}${fila('Pantalla', t.pantalla)}
${fila('Con sesión', t.sesion ? 'sí' : 'no')}${fila('Servidor de temas', t.servidor)}</table>
${lista('Errores recientes', t.errores)}${lista('Peticiones que fallaron', t.peticiones)}
<p style="color:#999;font-size:11px">Guardado en Firestore: errores/${esc(id)}. Lo manda la función «reportarError» (nube/functions/src/errores.js).</p></div>`;
}

/**
 * Atiende la petición. dep: { guardar(r) → id, correo(asunto, html, responderA), contarIp(hash) → n del día }.
 * Devuelve { estado, cabeceras, cuerpo }.
 */
export async function atender(peticion, dep) {
  const cab = cors(peticion.cabeceras.origin);
  const json = (c, estado) => ({ estado, cabeceras: { ...cab, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }, cuerpo: JSON.stringify(c) });
  if (peticion.metodo === 'OPTIONS') return { estado: 204, cabeceras: { ...cab, 'Access-Control-Max-Age': '86400' }, cuerpo: null };
  if (peticion.metodo !== 'POST') return json({ error: 'Método no admitido' }, 405);
  const c = peticion.cuerpo;
  if (c && typeof c === 'object' && c.web) return json({ ok: true }, 200); // trampa: un robot ha rellenado el campo oculto
  const r = limpiar(c);
  if (!r) return json({ error: 'Cuéntanos qué ha fallado.' }, 400);
  const ip = String(peticion.cabeceras['x-forwarded-for'] ?? '').split(',')[0].trim() || 'sin-ip';
  const dia = new Date().toISOString().slice(0, 10);
  const hash = createHash('sha256').update(`${ip}|${dia}`).digest('hex').slice(0, 32);
  if ((await dep.contarIp(hash)) > MAX_POR_DIA) return json({ error: 'Has mandado muchos reportes hoy. Inténtalo mañana o escribe a contacto@victorgutierrezmarcos.es.' }, 429);
  const id = await dep.guardar(r);
  await dep.correo(asunto(r), cuerpo(r, id), r.correo || null).catch((e) => console.error('correo', e.message));
  return json({ ok: true, id }, 200);
}
