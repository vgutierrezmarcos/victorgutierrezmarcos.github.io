// Funciones de Google Cloud del proyecto web-vgm (despliegue: cd nube && npx firebase-tools deploy --only functions).
//   temario  copia en Google del servidor de temas revisados (tercera vía si Cloudflare no contesta)
//   gasto    vigilancia del gasto: correo con cada subida y corte a los 5 €
//   reporteTest, sugerencia, sugerenciaOposicion   correos al momento de reportes del test y sugerencias (avisos.js)
//   reportarError  «Reportar un error» de la web y la app: lo guarda y manda correo (errores.js)
//   lanzarProceso  cada 2 minutos lanza la Action «Leer el proceso selectivo» (en lugar de cron-job.org)
import { Readable } from 'node:stream';
import { onRequest } from 'firebase-functions/v2/https';
import { onMessagePublished } from 'firebase-functions/v2/pubsub';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { defineSecret } from 'firebase-functions/params';
import { initializeApp } from 'firebase-admin/app';
import { getFirestore, FieldValue } from 'firebase-admin/firestore';
import { atender } from './temario.js';
import { leerObjeto } from './r2.js';
import { procesar, desgloseBigQuery, cortarFacturacion, correoBrevo } from './gasto.js';
import { asuntoReporte, correoReporte, asuntoSugerencia, correoSugerencia } from './avisos.js';
import { tocaLanzar, lanzarAction } from './proceso.js';
import { atender as atenderError } from './errores.js';

initializeApp();
const db = getFirestore();

const CLAVE_CIFRADO = defineSecret('CLAVE_CIFRADO');
const R2_ID = defineSecret('R2_ID');
const R2_SECRETO = defineSecret('R2_SECRETO');
const BREVO_API_KEY = defineSecret('BREVO_API_KEY');

const REGION = 'europe-west1';
export const URL_TEMARIO = 'https://europe-west1-web-vgm.cloudfunctions.net/temario';
const CUENTA_CLOUDFLARE = '4e2255404619c2f7377d7a23cb08db03';
// Clave pública de la app web de Firebase (la de firebase-config.js): identifica el proyecto.
const FIREBASE_API_KEY = 'AIzaSyCcNHY3IkriyV1lUejtL3qDn8luklhRo3o';
const CORREO_AVISOS = 'contacto@victorgutierrezmarcos.es';

// Bytes servidos este mes (freno de gasto del temario), con un minuto de caché en memoria.
const docUso = () => db.doc(`sistema/temario-google-${new Date().toISOString().slice(0, 7)}`);
let usoCache = { t: 0, bytes: 0 };
const contador = {
  async usados() {
    if (Date.now() - usoCache.t > 60000) usoCache = { t: Date.now(), bytes: (await docUso().get()).get('bytes') ?? 0 };
    return usoCache.bytes;
  },
  async sumar(n) {
    usoCache.bytes += n;
    await docUso().set({ bytes: FieldValue.increment(n) }, { merge: true });
  },
};

export const temario = onRequest(
  { region: REGION, maxInstances: 2, concurrency: 80, memory: '256MiB', timeoutSeconds: 300, invoker: 'public', secrets: [CLAVE_CIFRADO, R2_ID, R2_SECRETO] },
  async (req, res) => {
    const conf = { cuenta: CUENTA_CLOUDFLARE, bucket: 'tcee-temario', id: R2_ID.value().trim(), secreto: R2_SECRETO.value().trim() };
    const r = await atender(
      { metodo: req.method, ruta: req.path, cabeceras: Object.fromEntries(Object.entries(req.headers).map(([k, v]) => [k.toLowerCase(), Array.isArray(v) ? v[0] : v])) },
      { urlBase: URL_TEMARIO, secreto: CLAVE_CIFRADO.value().trim(), apiKey: FIREBASE_API_KEY, leer: (clave, rango) => leerObjeto(conf, clave, rango), contador },
    );
    res.status(r.estado).set(r.cabeceras);
    if (r.cuerpo == null) return res.end();
    if (typeof r.cuerpo === 'string') return res.send(r.cuerpo);
    Readable.fromWeb(r.cuerpo).on('error', () => res.destroy()).pipe(res);
  },
);

export const gasto = onMessagePublished(
  { topic: 'prespuesto', region: REGION, maxInstances: 1, retry: false, secrets: [BREVO_API_KEY], serviceAccount: 'corte-gasto@web-vgm.iam.gserviceaccount.com' },
  async (evento) => {
    const msg = evento.data.message;
    const hecho = await procesar(
      { datos: msg.json ?? {}, atributos: msg.attributes ?? {} },
      {
        estado: { leer: async () => (await db.doc('sistema/gasto').get()).data(), guardar: (e) => db.doc('sistema/gasto').set(e) },
        desglose: () => desgloseBigQuery(),
        cortar: () => cortarFacturacion(),
        correo: (asunto, html) => correoBrevo(BREVO_API_KEY.value().trim(), CORREO_AVISOS, asunto, html),
      },
    );
    console.log('gasto', JSON.stringify(hecho));
  },
);

// ---- Correos al momento (avisos.js) ----

const confR2 = () => ({ cuenta: CUENTA_CLOUDFLARE, bucket: 'tcee-temario', id: R2_ID.value().trim(), secreto: R2_SECRETO.value().trim() });
let banco = { t: 0, porId: null };
async function preguntaDelBanco(id) {
  if (!banco.porId || Date.now() - banco.t > 3600000) {
    const r = await fetch('https://www.victorgutierrezmarcos.es/oposicion/temario/primer-ejercicio/test/preguntas.json');
    banco = { t: Date.now(), porId: new Map((await r.json()).preguntas.map((p) => [p.id, p])) };
  }
  return banco.porId.get(id);
}
async function explicacionDe(examen, id) {
  const r = await leerObjeto(confR2(), `oposicion/temario/primer-ejercicio/test/explicaciones/${examen}.json`);
  if (!r.ok) return null;
  return (await r.json()).explicaciones?.[String(id)] ?? null;
}
const aContacto = (asunto, html, responderA) => correoBrevo(BREVO_API_KEY.value().trim(), CORREO_AVISOS, asunto, html, fetch, responderA, 'Avisos de la web');
const OPC_AVISO = { region: REGION, maxInstances: 2, retry: false, secrets: [BREVO_API_KEY, R2_ID, R2_SECRETO] };

export const reporteTest = onDocumentCreated({ ...OPC_AVISO, document: 'reportesTest/{id}' }, async (evento) => {
  const r = evento.data?.data();
  if (!r || r.enviado) return;
  const [p, e] = await Promise.all([preguntaDelBanco(r.pregunta).catch(() => null), explicacionDe(r.examen, r.pregunta).catch(() => null)]);
  const creado = r.creado?.toDate ? r.creado.toDate().toISOString() : r.creado;
  await aContacto(asuntoReporte(r), correoReporte({ ...r, creado }, p, e), r.correo);
  await evento.data.ref.update({ enviado: true });
});

async function avisarSugerencia(evento, oposicion) {
  const s = evento.data?.data();
  if (!s) return;
  await aContacto(asuntoSugerencia(s), correoSugerencia(s, oposicion));
}
export const sugerencia = onDocumentCreated({ ...OPC_AVISO, document: 'users/{uid}/sugerencias/{id}' }, (evento) => avisarSugerencia(evento, 'tcee'));
export const sugerenciaOposicion = onDocumentCreated({ ...OPC_AVISO, document: 'users/{uid}/oposiciones/{op}/sugerencias/{id}' }, (evento) => avisarSugerencia(evento, evento.params.op));

// ---- Disparador de la Action del proceso selectivo (proceso.js) ----

const GITHUB_ACTIONS = defineSecret('GITHUB_ACTIONS');
export const lanzarProceso = onSchedule(
  { schedule: 'every 2 minutes', timeZone: 'Europe/Madrid', region: REGION, maxInstances: 1, retryCount: 0, memory: '256MiB', secrets: [GITHUB_ACTIONS] },
  async () => {
    if (!tocaLanzar()) return;
    await lanzarAction(GITHUB_ACTIONS.value().trim());
  },
);

// ---- «Reportar un error» (errores.js) ----

export const reportarError = onRequest(
  { region: REGION, maxInstances: 2, concurrency: 40, memory: '256MiB', invoker: 'public', secrets: [BREVO_API_KEY] },
  async (req, res) => {
    const r = await atenderError(
      { metodo: req.method, cabeceras: Object.fromEntries(Object.entries(req.headers).map(([k, v]) => [k.toLowerCase(), Array.isArray(v) ? v[0] : v])), cuerpo: req.body },
      {
        guardar: async (x) => (await db.collection('errores').add({ ...x, estado: 'nuevo', fecha: FieldValue.serverTimestamp() })).id,
        correo: (asunto, html, responderA) => correoBrevo(BREVO_API_KEY.value().trim(), CORREO_AVISOS, asunto, html, fetch, responderA, 'Reportes de errores'),
        contarIp: async (hash) => {
          const ref = db.doc(`limitesErrores/${hash}`);
          await ref.set({ n: FieldValue.increment(1), caduca: new Date(Date.now() + 2 * 86400000) }, { merge: true });
          return (await ref.get()).get('n') ?? 1;
        },
      },
    );
    res.status(r.estado).set(r.cabeceras);
    return r.cuerpo == null ? res.end() : res.send(r.cuerpo);
  },
);
