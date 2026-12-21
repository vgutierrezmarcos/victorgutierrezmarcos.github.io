// Conector remoto MCP «Oposición TCEE · DCE»: Cloudflare Worker que es a la vez
// servidor de autorización OAuth 2.1 (PKCE, registro dinámico de clientes, metadatos
// RFC 8414 y RFC 9728; lo hace @cloudflare/workers-oauth-provider sobre OAUTH_KV) y
// servidor MCP (Streamable HTTP sin estado, con el SDK oficial) que lee y escribe los
// datos del opositor en Firestore con su propio ID token de Firebase.
//
// Flujo de conexión (ver ../README.md):
//   IA → GET /authorize (consentimiento) → POST /authorize (acepta) → login.html de la
//   web (Google) → POST /callback/sesion (tokens de Firebase) → GET /callback → de vuelta a la IA.

import { atenderBancoApp } from './bancoApp';
import { atenderTemario } from './temarioPrivado';
import { atenderDecisiones } from './decisiones';
import { OAuthProvider, AuthorizationError, CimdFetchError, OAuthError, type OAuthHelpers, type OAuthProviderOptions, type OAuthResourceContext } from '@cloudflare/workers-oauth-provider';
import { cifrar, descifrar, sha256 } from './cifrado';
import { type EntornoConexion, anotarConexion, iaDe, olvidarConexion } from './conexion';
import { Contenido } from './contenido';
import { type PreguntaBanco, bancoPropioDe, temasDePreguntas } from './datos';
import { datosDelIdToken, renovarIdToken } from './firebase';
import { Firestore, type Json } from './firestore';
import { htmlATexto, leerApuntesDrive } from './drive';
import type { BancoPaises, MediosPrensa } from './practica';
import { type Banco, type Contexto, ErrorSesion, type IndiceFuentes, type Oposicion, type PaqueteTextos } from './herramientas';
import { responderMcp } from './mcp';
import { paginaConsentimiento, paginaError, paginaMudanza, paginaPortada, traducirErrorOAuth } from './paginas';

export interface Env {
  OAUTH_KV: KVNamespace;
  SESIONES: KVNamespace;
  CONTENIDO: KVNamespace;
  OAUTH_PROVIDER: OAuthHelpers;
  FIREBASE_API_KEY: string;
  FIREBASE_PROJECT: string;
  URL_WORKER: string;
  URL_LOGIN: string;
  URL_PREGUNTAS: string;
  /** oposicion/proceso.json de la web (los documentos de cada proceso selectivo). */
  URL_PROCESO: string;
  /** Carpeta de la skill desplegada en la web (con barra final): de ahí lee leer_skill. */
  URL_SKILL: string;
  /** Índice de fuentes por tema (scripts/fuentes-temas.py). */
  URL_FUENTES: string;
  /** Banco de países de los dictámenes de práctica (scripts/paises-dictamen.py). */
  URL_PAISES: string;
  /** Medios de prensa por idioma con sus fuentes RSS (scripts/prensa.py). */
  URL_PRENSA: string;
  ORIGENES_LOGIN: string;
  CLAVE_CIFRADO: string;
  /** Almacén privado (R2) de los temas revisados: solo sale por /t/… con la sesión (temarioPrivado.ts). */
  TEMARIO?: R2Bucket;
  /** Secreto de subida al almacén del temario (scripts/temario-privado.py). */
  ADMIN_TEMARIO?: string;
  /** Contadores anónimos de uso (Workers Analytics Engine): herramienta, IA, oposición, resultado y duración. Sin uid ni contenido. */
  USO?: AnalyticsEngineDataset;
}

/** Lo que guarda la biblioteca OAuth (cifrado) con cada concesión y entrega en ctx.props. */
interface Props {
  uid: string;
  email: string;
  /** Refresh token de Firebase cifrado con CLAVE_CIFRADO. */
  refresh: string;
}

const ALCANCE = 'opositor';
const TTL_PENDIENTE = 600; // s: lo que dura la sesión de login entre la web y el Worker
const TTL_ID_TOKEN = 3000; // s: caché del ID token de Firebase (dura 3600)

const html = (cuerpo: string, estado = 200, cabeceras?: Headers): Response => {
  const h = new Headers(cabeceras);
  h.set('Content-Type', 'text/html; charset=utf-8');
  h.set('Cache-Control', 'no-store');
  return new Response(cuerpo, { status: estado, headers: h });
};

const urlMcp = (env: Env) => `${env.URL_WORKER.replace(/\/$/, '')}/mcp`;

// ------------------------------------------------------------ Sesión del opositor

/** Un ID token vigente del opositor: de la caché (cifrado en SESIONES) o renovado con su refresh token. */
async function idTokenDe(env: Env, props: Props): Promise<string> {
  const clave = `id:${await sha256(props.uid)}`;
  const guardado = await env.SESIONES.get(clave, 'text');
  if (guardado) {
    try {
      return await descifrar(guardado, env.CLAVE_CIFRADO);
    } catch {
      /* clave cambiada: se renueva */
    }
  }
  const refresh = await descifrar(props.refresh, env.CLAVE_CIFRADO);
  const r = await renovarIdToken(env.FIREBASE_API_KEY, refresh);
  if (!r.ok) throw new ErrorSesion(r.motivo === 'invalido' ? `Firebase ya no acepta el acceso (${r.detalle})` : `Firebase no responde (${r.detalle})`);
  if (r.uid !== props.uid) throw new ErrorSesion('el token no corresponde a esta cuenta');
  await env.SESIONES.put(clave, await cifrar(r.idToken, env.CLAVE_CIFRADO), { expirationTtl: TTL_ID_TOKEN });
  return r.idToken;
}

let fuentesEnMemoria: { url: string; indice: IndiceFuentes } | null = null;
let paisesEnMemoria: { url: string; hasta: number; banco: BancoPaises } | null = null;
let bancoEnMemoria: { url: string; banco: Banco } | null = null;
let bancoPropioEnMemoria: { hasta: number; preguntas: Map<number, PreguntaBanco> } | null = null;

/** El banco propio (no oficial), del KV de contenido exclusivo; en memoria diez minutos. */
async function bancoPropio(env: Env): Promise<Map<number, PreguntaBanco>> {
  if (bancoPropioEnMemoria && bancoPropioEnMemoria.hasta > Date.now()) return bancoPropioEnMemoria.preguntas;
  const preguntas = bancoPropioDe((await env.CONTENIDO.get('banco/preguntas.json', 'json')) as Parameters<typeof bancoPropioDe>[0]);
  bancoPropioEnMemoria = { hasta: Date.now() + 600_000, preguntas };
  return preguntas;
}

/** El banco de preguntas de la web, en la caché de Cloudflare un día y en memoria mientras viva el aislado. */
async function bancoDePreguntas(env: Env): Promise<Banco> {
  if (bancoEnMemoria?.url === env.URL_PREGUNTAS) return bancoEnMemoria.banco;
  const r = await fetch(env.URL_PREGUNTAS, { cf: { cacheTtl: 86_400, cacheEverything: true } });
  if (!r.ok) return { temas: new Map(), respuestas: new Map(), preguntas: new Map() };
  const banco = temasDePreguntas((await r.json()) as Parameters<typeof temasDePreguntas>[0]);
  bancoEnMemoria = { url: env.URL_PREGUNTAS, banco };
  return banco;
}

function contextoDe(env: Env, props: Props, clientId = '', espera?: (p: Promise<unknown>) => void): Contexto {
  const conexion = async (): Promise<EntornoConexion> => ({
    marcas: env.SESIONES,
    huella: await sha256(props.uid),
    cuenta: async () => new Firestore(env.FIREBASE_PROJECT, await idTokenDe(env, props), `users/${props.uid}`),
  });
  return {
    medir(d) {
      // La marca de conexión de la cuenta (qué IA y cuándo), para la burbuja de la app: una vez al día y sin retrasar la respuesta.
      if (d.ok && d.herramienta !== 'desconectar') {
        const anotar = async () => anotarConexion(await conexion(), iaDe(clientId ? await env.OAUTH_PROVIDER.lookupClient(clientId).catch(() => null) : null), new Date().toISOString());
        espera?.(anotar().catch(() => undefined));
      }
      if (!env.USO) return;
      const apuntar = async () => env.USO!.writeDataPoint({ indexes: [d.herramienta], blobs: [d.herramienta, await this.cliente(), d.oposicion, d.ok ? 'ok' : 'error'], doubles: [d.ms] });
      const p = apuntar().catch(() => undefined);
      espera?.(p);
    },
    senal(d) {
      if (!env.USO) return;
      // Mismo conjunto que el uso, con el índice «senal»: material y tipo de duda, nada del usuario ni de lo que escribió.
      const apuntar = async () => env.USO!.writeDataPoint({ indexes: ['senal'], blobs: ['senal', await this.cliente(), d.oposicion, d.recurso, d.tema, d.apartado.slice(0, 120), d.tipo], doubles: [1] });
      espera?.(apuntar().catch(() => undefined));
    },
    uid: props.uid,
    email: props.email,
    async cliente() {
      // El nombre lo pone el propio cliente al registrarse: se limpia y se acorta.
      const info = clientId ? await env.OAUTH_PROVIDER.lookupClient(clientId).catch(() => null) : null;
      const nombre = (info?.clientName ?? '').replace(/[^\p{L}\p{N} .·()-]/gu, '').trim().slice(0, 40);
      return nombre || 'IA';
    },
    async almacenEn(raiz: string) {
      return new Firestore(env.FIREBASE_PROJECT, await idTokenDe(env, props), raiz);
    },
    async almacen(oposicion: Oposicion) {
      return new Firestore(env.FIREBASE_PROJECT, await idTokenDe(env, props), Firestore.raizDe(props.uid, oposicion));
    },
    banco: () => bancoDePreguntas(env),
    bancoPropio: () => bancoPropio(env),
    async dificultad() {
      const r = await fetch(new URL('dificultad.json', env.URL_PREGUNTAS).toString(), { cf: { cacheTtl: 86_400, cacheEverything: true } });
      return r.ok ? (((await r.json()) as { preguntas?: Record<string, { v?: number; a?: number }> }).preguntas ?? {}) : {};
    },
    async explicaciones(examen: string) {
      if (!/^[\w-]{4,60}$/.test(examen)) return {};
      // Material exclusivo: del almacén privado (ya no está en la web desde el 26/11/2026).
      const o = await env.TEMARIO?.get(`oposicion/temario/primer-ejercicio/test/explicaciones/${examen}.json`);
      if (!o) return {};
      return ((await o.json()) as { explicaciones?: Record<string, { clave?: string }> }).explicaciones ?? {};
    },
    async proceso() {
      const r = await fetch(env.URL_PROCESO, { cf: { cacheTtl: 900, cacheEverything: true } });
      return r.ok ? ((await r.json()) as Json) : null;
    },
    contenido: new Contenido(env.CONTENIDO),
    async textos(tema: string) {
      return (await env.CONTENIDO.get(`textos/${tema}`, 'json')) as PaqueteTextos | null;
    },
    async pagina(url: string) {
      const r = await fetch(url, { cf: { cacheTtl: 86_400, cacheEverything: true } });
      return r.ok ? htmlATexto(await r.text()) : null;
    },
    apuntes: (id: string) => leerApuntesDrive(id, (url) => fetch(url, { cf: { cacheTtl: 86_400, cacheEverything: true } })),
    async fuentes() {
      if (fuentesEnMemoria?.url === env.URL_FUENTES) return fuentesEnMemoria.indice;
      const r = await fetch(env.URL_FUENTES, { cf: { cacheTtl: 3_600, cacheEverything: true } });
      if (!r.ok) throw new Error(`no se ha podido leer el índice de fuentes (${r.status})`);
      const indice = (await r.json()) as IndiceFuentes;
      fuentesEnMemoria = { url: env.URL_FUENTES, indice };
      return indice;
    },
    async paises() {
      // Casi 1 MB: en memoria una hora mientras viva el aislado (cambia una vez por semana como mucho).
      if (paisesEnMemoria?.url === env.URL_PAISES && paisesEnMemoria.hasta > Date.now()) return paisesEnMemoria.banco;
      const r = await fetch(env.URL_PAISES, { cf: { cacheTtl: 3_600, cacheEverything: true } });
      if (!r.ok) throw new Error(`no se ha podido leer el banco de países (${r.status})`);
      const banco = (await r.json()) as BancoPaises;
      paisesEnMemoria = { url: env.URL_PAISES, hasta: Date.now() + 3_600_000, banco };
      return banco;
    },
    async prensa() {
      const r = await fetch(env.URL_PRENSA, { cf: { cacheTtl: 3_600, cacheEverything: true } });
      if (!r.ok) throw new Error(`no se ha podido leer la lista de medios (${r.status})`);
      return (await r.json()) as MediosPrensa;
    },
    async rss(url: string) {
      // Solo las fuentes de la lista de medios (lo comprueba la herramienta); media hora en la caché de Cloudflare.
      try {
        const r = await fetch(url, {
          headers: { 'User-Agent': 'Mozilla/5.0 (compatible; victorgutierrezmarcos.es prensa)', Accept: 'application/rss+xml, application/atom+xml, application/xml, text/xml, */*' },
          cf: { cacheTtl: 1_800, cacheEverything: true },
          signal: AbortSignal.timeout(8_000),
        });
        return r.ok ? await r.text() : null;
      } catch {
        return null;
      }
    },
    async skill(ruta: string) {
      const r = await fetch(env.URL_SKILL + ruta, { cf: { cacheTtl: 600, cacheEverything: true } });
      return r.ok ? r.text() : null;
    },
    async figura(ruta: string) {
      // Las del banco propio («banco:310811.webp») están en el KV de contenido exclusivo; las oficiales, en la web.
      const delBanco = /^banco:([\w.-]+)$/.exec(ruta);
      const r = delBanco ? null : await fetch(new URL(ruta, env.URL_PREGUNTAS).toString(), { cf: { cacheTtl: 86_400, cacheEverything: true } });
      const datos = delBanco ? await env.CONTENIDO.get(`banco/img/${delBanco[1]}`, 'arrayBuffer') : r!.ok ? await r!.arrayBuffer() : null;
      if (!datos) return null;
      const bytes = new Uint8Array(datos);
      if (bytes.length > 1_500_000) return null;
      let binario = '';
      for (let i = 0; i < bytes.length; i += 0x8000) binario += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
      return { mime: delBanco ? (ruta.endsWith('.png') ? 'image/png' : 'image/webp') : r!.headers.get('content-type')?.split(';')[0] || 'image/webp', base64: btoa(binario) };
    },
    async sello(texto: string) {
      return sha256(`${env.CLAVE_CIFRADO}:${texto}`);
    },
    async desconectar() {
      // Antes de soltar la sesión: quitar la marca de la cuenta necesita el token del opositor.
      await olvidarConexion(await conexion()).catch(() => undefined);
      await env.SESIONES.delete(`id:${await sha256(props.uid)}`);
      let cursor: string | undefined;
      do {
        const r = await env.OAUTH_PROVIDER.listUserGrants(props.uid, { cursor });
        for (const g of r.items) await env.OAUTH_PROVIDER.revokeGrant(g.id, props.uid);
        cursor = r.cursor;
      } while (cursor);
    },
  };
}

// --------------------------------------------------------------- Servidor MCP

const mcpHandler = {
  async fetch(request: Request, env: Env, contexto: ExecutionContext): Promise<Response> {
    const ctx = contexto as OAuthResourceContext<Props>;
    const props = ctx.props;
    if (!props?.uid || !props.refresh) return new Response('Unauthorized', { status: 401 });
    return responderMcp(request, contextoDe(env, props, ctx.auth.clientId ?? '', (p) => contexto.waitUntil(p)), {
      token: ctx.auth.token,
      clientId: ctx.auth.clientId ?? '',
      scopes: ctx.auth.scope ?? [],
      expiresAt: ctx.auth.expiresAt,
      extra: { uid: props.uid },
    });
  },
};

// ---------------------------------------------------- Autorización y login

function cors(env: Env, request: Request): Headers {
  const origen = request.headers.get('Origin') ?? '';
  const permitidos = env.ORIGENES_LOGIN.split(',').map((o) => o.trim());
  const h = new Headers();
  if (permitidos.includes(origen) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origen)) {
    h.set('Access-Control-Allow-Origin', origen);
    h.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
    h.set('Access-Control-Allow-Headers', 'Content-Type');
    h.set('Vary', 'Origin');
  }
  return h;
}

const ICONO_PNG = 'https://www.victorgutierrezmarcos.es/app/abrir/icons/Icon-512.png';
const ICONO_SVG = 'https://www.victorgutierrezmarcos.es/app/assets/icon/icon.svg';
const RUTAS_ICONO = new Set(['/favicon.ico', '/favicon.png', '/favicon.svg', '/icon.png', '/icon.svg', '/apple-touch-icon.png', '/apple-touch-icon-precomposed.png']);

/** Rutas públicas del Worker: portada, consentimiento, login y callback. */
const defaultHandler = {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    // Icono del conector: claude.ai (y los buscadores de favicons) piden el favicon del dominio del
    // servidor MCP; se sirve el icono de la app (el PNG de la versión web) en todas las rutas habituales.
    if (RUTAS_ICONO.has(url.pathname)) {
      const svg = url.pathname.endsWith('.svg');
      const r = await fetch(svg ? ICONO_SVG : ICONO_PNG, { cf: { cacheTtl: 86_400, cacheEverything: true } });
      if (!r.ok) return new Response('Sin icono', { status: 404 });
      return new Response(r.body, { headers: { 'Content-Type': svg ? 'image/svg+xml' : 'image/png', 'Cache-Control': 'public, max-age=86400' } });
    }
    // Los botones del correo de sugerencias (informe del día y decisiones del autor): enlaces firmados, sin sesión.
    const decision = await atenderDecisiones(request, env.SESIONES, env.CLAVE_CIFRADO);
    if (decision) return decision;
    // El banco de preguntas de EconomIA para la app y la web (con la sesión de Firebase).
    const banco = await atenderBancoApp(request, env);
    if (banco) return banco;
    // Los temas revisados (PDF, Word, HTML, ZIP) desde el almacén privado, con la sesión de Firebase.
    const temario = await atenderTemario(request, env);
    if (temario) return temario;
    const oauth = env.OAUTH_PROVIDER;
    // Dirección antigua (…workers.dev): la autorización empezaría aquí y acabaría en el dominio nuevo, donde no está
    // la cookie que ata la sesión al navegador («not started in this browser»). Se explica el cambio en vez de fallar al final.
    const propio = new URL(env.URL_WORKER).hostname;
    const local = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
    if (!local && url.hostname !== propio && (url.pathname === '/authorize' || url.pathname === '/callback')) return html(paginaMudanza(urlMcp(env)));
    try {
      if (url.pathname === '/' || url.pathname === '') return html(paginaPortada(urlMcp(env)));

      if (url.pathname === '/authorize' && request.method === 'GET') {
        const peticion = await oauth.parseAuthRequest(request);
        const datos = await oauth.describeConsent(peticion);
        const consentimiento = await oauth.beginConsent(peticion);
        return html(paginaConsentimiento(datos, consentimiento.handle), 200, consentimiento.headers);
      }

      if (url.pathname === '/authorize' && request.method === 'POST') {
        const form = await request.formData();
        const handle = String(form.get('handle') ?? '');
        if (form.get('decision') !== 'aceptar') {
          const denegado = await oauth.denyConsent(request, handle, { description: 'El opositor no ha autorizado el acceso' });
          return new Response(null, { status: 302, headers: denegado.headers });
        }
        const aprobado = await oauth.approveConsent(request, handle, { scope: [ALCANCE, ...form.getAll('scope').map(String).filter((s) => s === 'offline_access')] });
        const { state, headers } = await oauth.beginUpstream(aprobado.request, { headers: aprobado.headers });
        const login = new URL(env.URL_LOGIN);
        login.searchParams.set('state', state);
        if (url.hostname === 'localhost' || url.hostname === '127.0.0.1') login.searchParams.set('worker', url.origin);
        headers.set('Location', login.toString());
        return new Response(null, { status: 302, headers });
      }

      if (url.pathname === '/callback/sesion') {
        const cabeceras = cors(env, request);
        if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cabeceras });
        if (request.method !== 'POST') return new Response('Method Not Allowed', { status: 405 });
        if (!cabeceras.has('Access-Control-Allow-Origin')) return new Response('Origen no permitido', { status: 403 });
        const cuerpo = (await request.json().catch(() => null)) as { state?: string; idToken?: string; refreshToken?: string } | null;
        if (!cuerpo?.state || !cuerpo.idToken || !cuerpo.refreshToken) return Response.json({ error: 'faltan state, idToken o refreshToken' }, { status: 400, headers: cabeceras });
        const usuario = await datosDelIdToken(env.FIREBASE_API_KEY, cuerpo.idToken);
        if (!usuario) return Response.json({ error: 'Firebase no reconoce el ID token' }, { status: 401, headers: cabeceras });
        const pendiente: Props = { uid: usuario.uid, email: usuario.email, refresh: await cifrar(cuerpo.refreshToken, env.CLAVE_CIFRADO) };
        await env.SESIONES.put(`pendiente:${await sha256(cuerpo.state)}`, JSON.stringify(pendiente), { expirationTtl: TTL_PENDIENTE });
        return Response.json({ ok: true, email: usuario.email }, { headers: cabeceras });
      }

      if (url.pathname === '/callback' && request.method === 'GET') {
        const { request: original, headers } = await oauth.finishUpstream(request);
        const state = url.searchParams.get('state') ?? '';
        const clave = `pendiente:${await sha256(state)}`;
        const guardado = await env.SESIONES.get(clave, 'text');
        if (!guardado) return html(paginaError('Falta el inicio de sesión', 'No ha llegado la sesión de Google de la página de login, o ha caducado (dura diez minutos).'), 400, headers);
        await env.SESIONES.delete(clave);
        const props = JSON.parse(guardado) as Props;
        const { redirectTo } = await oauth.completeAuthorization({
          request: original,
          userId: props.uid,
          metadata: { conectado: new Date().toISOString() },
          scope: original.scope,
          props,
        });
        headers.set('Location', redirectTo);
        return new Response(null, { status: 302, headers });
      }

      return new Response('No encontrado', { status: 404 });
    } catch (e) {
      if (e instanceof AuthorizationError && e.redirectTo) return Response.redirect(e.redirectTo, 302);
      if (e instanceof AuthorizationError) return html(paginaError('No se ha podido autorizar', traducirErrorOAuth(e.description)), 400);
      if (e instanceof CimdFetchError) return html(paginaError('No se ha podido comprobar la aplicación', 'No se ha podido leer el documento de identidad de la aplicación que pide acceso.'), 400);
      throw e;
    }
  },
};

/**
 * En cada renovación del token de la IA comprobamos que Firebase sigue aceptando el
 * refresh token del opositor: si lo ha revocado (contraseña cambiada, cuenta borrada,
 * «Desconectar» desde la app), la concesión OAuth se revoca también (invalid_grant) y
 * la IA pide volver a conectar.
 */
const renovarEnFirebase: NonNullable<OAuthProviderOptions<Env>['tokenExchangeCallback']> = async ({ grantType, props, env }) => {
  if (grantType !== 'refresh_token') return;
  const p = props as Props;
  const refresh = await descifrar(p.refresh, env.CLAVE_CIFRADO);
  const r = await renovarIdToken(env.FIREBASE_API_KEY, refresh);
  if (!r.ok) {
    if (r.motivo === 'invalido') throw new OAuthError('invalid_grant', { description: 'La app ha revocado el acceso de la IA; vuelve a conectar el conector.' });
    throw new OAuthError('temporarily_unavailable', { description: 'Firebase no responde ahora mismo', statusCode: 503 });
  }
  await env.SESIONES.put(`id:${await sha256(p.uid)}`, await cifrar(r.idToken, env.CLAVE_CIFRADO), { expirationTtl: TTL_ID_TOKEN });
  if (r.refreshToken !== refresh) return { newProps: { ...p, refresh: await cifrar(r.refreshToken, env.CLAVE_CIFRADO) } };
};

let proveedor: { url: string; instancia: OAuthProvider<Env> } | null = null;

/** El proveedor OAuth se construye con la URL del Worker (URL_WORKER), que solo se conoce con `env`. */
function proveedorDe(env: Env): OAuthProvider<Env> {
  if (proveedor?.url === env.URL_WORKER) return proveedor.instancia;
  const instancia = new OAuthProvider<Env>({
    apiHandlers: { '/mcp': mcpHandler },
    defaultHandler,
    authorizeEndpoint: '/authorize',
    tokenEndpoint: '/oauth/token',
    clientRegistrationEndpoint: '/oauth/register',
    // ChatGPT admite el registro por documento de metadatos de cliente (CIMD).
    clientIdMetadataDocumentEnabled: true,
    scopesSupported: [ALCANCE, 'offline_access'],
    requiredScopes: [ALCANCE],
    // Tokens de acceso de 12 horas: menos renovaciones (cada una escribe en KV, y el plan
    // gratuito da 1.000 escrituras al día); los de refresco, 30 días (por defecto).
    accessTokenTTL: 12 * 3600,
    resourceMetadata: { resource: urlMcp(env), resource_name: 'Oposición TCEE · DCE' },
    tokenExchangeCallback: renovarEnFirebase,
  });
  proveedor = { url: env.URL_WORKER, instancia };
  return instancia;
}

export default {
  fetch: (request: Request, env: Env, ctx: ExecutionContext) => proveedorDe(env).fetch(request, env, ctx),
};
