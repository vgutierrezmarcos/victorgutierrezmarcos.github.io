// Lectura del almacén R2 de Cloudflare (tcee-temario) por su API S3, con firma AWS v4.
// Desde Google la conexión con Cloudflare no pasa por los operadores españoles: los bloqueos
// de LaLiga no la tocan. Token de solo lectura (Víctor, 6/12/2026).

import { createHash, createHmac } from 'node:crypto';

const sha256 = (d) => createHash('sha256').update(d).digest('hex');
const hmac = (k, d) => createHmac('sha256', k).update(d).digest();

/** Codifica cada tramo de la clave como pide S3 (RFC 3986), sin tocar las barras. */
export function codificarClave(clave) {
  return clave.split('/').map((t) => encodeURIComponent(t).replace(/[!'()*]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())).join('/');
}

/**
 * Cabeceras firmadas para un GET de `clave` en el bucket.
 * `ahora` se inyecta en las pruebas.
 */
export function firmarGet({ cuenta, bucket, clave, id, secreto, rango, ahora = new Date() }) {
  const host = `${cuenta}.r2.cloudflarestorage.com`;
  const ruta = `/${bucket}/${codificarClave(clave)}`;
  const fecha = ahora.toISOString().replace(/[:-]|\.\d{3}/g, ''); // 20261206T170000Z
  const dia = fecha.slice(0, 8);
  const cabeceras = { host, 'x-amz-content-sha256': 'UNSIGNED-PAYLOAD', 'x-amz-date': fecha };
  if (rango) cabeceras.range = rango;
  const nombres = Object.keys(cabeceras).sort();
  const canonica = ['GET', ruta, '', nombres.map((n) => `${n}:${String(cabeceras[n]).trim()}\n`).join(''), nombres.join(';'), 'UNSIGNED-PAYLOAD'].join('\n');
  const ambito = `${dia}/auto/s3/aws4_request`;
  const aFirmar = ['AWS4-HMAC-SHA256', fecha, ambito, sha256(canonica)].join('\n');
  const clavefirma = hmac(hmac(hmac(hmac('AWS4' + secreto, dia), 'auto'), 's3'), 'aws4_request');
  const firma = createHmac('sha256', clavefirma).update(aFirmar).digest('hex');
  return {
    url: `https://${host}${ruta}`,
    cabeceras: { ...cabeceras, authorization: `AWS4-HMAC-SHA256 Credential=${id}/${ambito}, SignedHeaders=${nombres.join(';')}, Signature=${firma}` },
  };
}

/** GET de un objeto: la respuesta de fetch tal cual (200, 206, 404…). */
export async function leerObjeto(conf, clave, rango, fetchFn = fetch) {
  const { url, cabeceras } = firmarGet({ ...conf, clave, rango });
  delete cabeceras.host;
  return fetchFn(url, { headers: cabeceras });
}
