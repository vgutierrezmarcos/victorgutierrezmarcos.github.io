// Vigilancia del gasto de Google Cloud en web-vgm (Víctor, 6/12/2026): «que me avise si hay
// cualquier gasto, con qué gasto y cuántos euros quedan; cuando llegue a 5 euros, que corte todo».
//
// El presupuesto de 5 €/mes publica el gasto acumulado del mes en el tema de Pub/Sub «prespuesto»
// varias veces al día (con unas horas de retraso respecto al uso). Con cada mensaje:
//   - si el gasto ha subido desde el último aviso (aunque sea un céntimo), correo con el total,
//     el desglose por servicio y concepto (exportación de facturación a BigQuery) y lo que queda;
//   - si llega a LIMITE, se desvincula la cuenta de facturación del proyecto (vuelve al plan
//     gratuito: Firestore, Auth y los datos siguen; se para lo de pago) y correo de «cortado».
// Con el atributo «simulacro=1» no corta ni guarda nada y el asunto lleva «[Prueba]».

export const LIMITE = 5;
export const PROYECTO = 'web-vgm';

const euros = (n) => `${n.toFixed(2).replace('.', ',')} €`;
const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

/** Decide qué hacer con un mensaje del presupuesto. Devuelve lo hecho (para el registro y las pruebas). */
export async function procesar({ datos, atributos = {} }, dep) {
  const simulacro = atributos.simulacro === '1';
  const gasto = Number(datos.costAmount ?? 0);
  const mes = String(datos.costIntervalStart ?? '').slice(0, 7) || new Date().toISOString().slice(0, 7);
  const antes = (await dep.estado.leer()) ?? {};
  const estado = antes.mes === mes ? { ...antes } : { mes, ultimo: 0, cortado: false };
  const hecho = { gasto, mes, simulacro, aviso: false, corte: false };
  const prefijo = simulacro ? '[Prueba] ' : '';

  if (gasto >= LIMITE && !estado.cortado) {
    if (!simulacro) {
      try {
        await dep.cortar();
      } catch (e) {
        // Sin cortar: aviso urgente y se reintenta con el siguiente mensaje del presupuesto.
        await dep.correo(`URGENTE: Google Cloud en ${euros(gasto)} y NO se ha podido cortar`, `<p>El gasto de web-vgm ha llegado a ${euros(gasto)} y la función no ha podido quitar la facturación (${esc(e.message)}). Quítala a mano: consola de Google Cloud → Facturación → «Gestionar cuentas de facturación» → web-vgm → «Inhabilitar la facturación».</p>`);
        throw e;
      }
    }
    estado.cortado = true;
    estado.ultimo = gasto;
    hecho.corte = true;
    const desglose = await dep.desglose().catch(() => null);
    await dep.correo(
      `${prefijo}Google Cloud: gasto cortado al llegar a ${euros(gasto)}`,
      cuerpo({ gasto, mes, desglose, corte: true, simulacro }),
    );
  } else if (gasto > (estado.ultimo ?? 0) + 0.004) {
    estado.ultimo = gasto;
    hecho.aviso = true;
    const desglose = await dep.desglose().catch(() => null);
    await dep.correo(`${prefijo}Google Cloud: ${euros(gasto)} este mes, quedan ${euros(Math.max(0, LIMITE - gasto))}`, cuerpo({ gasto, mes, desglose, corte: false, simulacro }));
  }
  if (!simulacro && (hecho.aviso || hecho.corte || antes.mes !== mes)) await dep.estado.guardar(estado);
  return hecho;
}

export function cuerpo({ gasto, mes, desglose, corte, simulacro }) {
  const quedan = Math.max(0, LIMITE - gasto);
  const filas = desglose?.length
    ? desglose.map((d) => `<tr><td style="padding:3px 10px 3px 0">${esc(d.servicio)}</td><td style="padding:3px 10px 3px 0">${esc(d.concepto)}</td><td style="text-align:right">${euros(d.coste)}</td></tr>`).join('')
    : '<tr><td colspan="3" style="color:#666">El desglose aún no está: la exportación a BigQuery tarda hasta un día en empezar y unas horas en ponerse al día.</td></tr>';
  const cabeza = corte
    ? `<p style="background:#fbe9e7;padding:8px 12px"><b>${simulacro ? 'Simulacro: aquí se cortaría' : 'Gasto cortado'}.</b> El proyecto web-vgm ${simulacro ? 'quedaría' : 'ha quedado'} sin cuenta de facturación (plan gratuito): la app, Firestore y el inicio de sesión siguen con los límites gratis; la vía de Google de los temas se para. Para reactivarlo, vuelve a poner Blaze en la consola de Firebase.</p>`
    : `<p>Quedan <b>${euros(quedan)}</b> hasta el corte de ${euros(LIMITE)}.</p>`;
  return `<div style="font-family:Georgia,serif;max-width:640px;color:#222">
<h2 style="color:#5F2987;margin-bottom:4px">Gasto de Google Cloud · ${esc(mes)}</h2>
<p style="margin-top:0">Gasto acumulado del mes en web-vgm: <b>${euros(gasto)}</b>.</p>${cabeza}
<h3 style="color:#5F2987">En qué</h3><table style="border-collapse:collapse;font-size:14px">${filas}</table>
<p style="color:#999;font-size:11px">Google contabiliza el gasto con unas horas de retraso. Lo manda la función «gasto» (nube/functions/src/gasto.js) con cada aviso del presupuesto en que el gasto haya subido.</p></div>`;
}

// ---- Dependencias reales (Google Cloud) ----

export async function tokenDeServicio(fetchFn = fetch) {
  const r = await fetchFn('http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token', { headers: { 'Metadata-Flavor': 'Google' } });
  return (await r.json()).access_token;
}

/** Desglose del mes en curso por servicio y concepto, de la exportación estándar a BigQuery. */
export async function desgloseBigQuery(fetchFn = fetch) {
  const t = await tokenDeServicio(fetchFn);
  const auth = { Authorization: `Bearer ${t}`, 'Content-Type': 'application/json' };
  const tablas = await (await fetchFn(`https://bigquery.googleapis.com/bigquery/v2/projects/${PROYECTO}/datasets/facturacion/tables`, { headers: auth })).json();
  const tabla = (tablas.tables ?? []).map((x) => x.tableReference.tableId).find((x) => x.startsWith('gcp_billing_export_v1_'));
  if (!tabla) return [];
  const consulta = `SELECT service.description AS servicio, sku.description AS concepto,
      SUM(cost) + SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)) AS coste
    FROM \`${PROYECTO}.facturacion.${tabla}\`
    WHERE invoice.month = FORMAT_DATE('%Y%m', CURRENT_DATE('Europe/Madrid')) AND project.id = '${PROYECTO}'
    GROUP BY 1, 2 HAVING ABS(coste) >= 0.005 ORDER BY coste DESC LIMIT 30`;
  const r = await (await fetchFn(`https://bigquery.googleapis.com/bigquery/v2/projects/${PROYECTO}/queries`, { method: 'POST', headers: auth, body: JSON.stringify({ query: consulta, useLegacySql: false, location: 'EU', timeoutMs: 30000 }) })).json();
  return (r.rows ?? []).map((f) => ({ servicio: f.f[0].v, concepto: f.f[1].v, coste: Number(f.f[2].v) }));
}

/** Quita la cuenta de facturación del proyecto (lo deja en el plan gratuito). */
export async function cortarFacturacion(fetchFn = fetch) {
  const t = await tokenDeServicio(fetchFn);
  const r = await fetchFn(`https://cloudbilling.googleapis.com/v1/projects/${PROYECTO}/billingInfo`, {
    method: 'PUT',
    headers: { Authorization: `Bearer ${t}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ billingAccountName: '' }),
  });
  if (!r.ok) throw new Error(`No se ha podido cortar la facturación: ${r.status} ${(await r.text()).slice(0, 300)}`);
}

export async function correoBrevo(clave, destino, asunto, html, fetchFn = fetch, responderA = null, remitente = 'Gasto de Google Cloud') {
  const datos = { sender: { name: remitente, email: 'newsletter@victorgutierrezmarcos.es' }, to: [{ email: destino }], subject: asunto, htmlContent: html };
  if (responderA) datos.replyTo = { email: responderA };
  const r = await fetchFn('https://api.brevo.com/v3/smtp/email', {
    method: 'POST',
    headers: { 'api-key': clave, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(datos),
  });
  if (!r.ok) throw new Error(`Brevo: ${r.status} ${(await r.text()).slice(0, 300)}`);
}
