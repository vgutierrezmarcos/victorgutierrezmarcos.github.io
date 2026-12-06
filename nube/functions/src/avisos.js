// Correos al momento (Víctor, 6/12/2026), en vez de esperar a las Actions:
//   - un reporte del test nuevo (reportesTest/{id}): el mismo correo que scripts/enviar-reportes-test.py
//     (pregunta, opciones con la clave y la elegida, explicación, comentario) y se marca enviado;
//     la Action queda como red de seguridad una vez al día;
//   - una sugerencia nueva (users/{uid}/…/sugerencias/{id}): aviso con qué y dónde, SIN el uid ni
//     nada del usuario (la bandeja es anónima). La tramitación sigue siendo la del agente diario.

export const MOTIVOS = {
  respuesta: 'La respuesta correcta está mal',
  explicacion: 'La explicación tiene un error',
  enunciado: 'Errata en el enunciado o las opciones',
  otro: 'Otro',
};
export const TIPOS = { error: 'error', desactualizado: 'desactualizado', no_explica: 'no lo explica', poco_claro: 'poco claro', falta: 'falta algo', errata: 'errata', otro: 'otro' };

const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]).replace(/\n/g, '<br>');

export function asuntoReporte(r) {
  return `Reporte test · ${r.examen} n.º ${r.numero} · ${MOTIVOS[r.motivo] ?? r.motivo}`;
}

/** El correo de un reporte, igual que correo_html de scripts/enviar-reportes-test.py. */
export function correoReporte(r, p, e) {
  const fila = 'padding:6px 10px;margin:4px 0;border-radius:4px;border:1px solid #ddd';
  const opciones = Object.entries(p?.opciones ?? {}).map(([k, t]) => {
    let estilo = fila;
    let marca = '';
    if ((p.respuesta ?? []).includes(k)) {
      estilo += ';background:#e6f2e6;border-color:#3c8a3c';
      marca = ' <b>(clave oficial)</b>';
    }
    if (k === r.elegida) {
      estilo += ';outline:2px solid #b33';
      marca += ' <b>(elegida)</b>';
    }
    return `<div style="${estilo}"><b>${k})</b> ${esc(t)}${marca}</div>`;
  });
  let exp = '';
  if (e) {
    const ops = Object.entries(e.opciones ?? {}).map(([k, o]) => `<li><b>${k})</b> ${esc(o && typeof o === 'object' ? o.texto : o)}</li>`).join('');
    exp = `<h3 style="color:#5F2987">Explicación publicada</h3><p><b>${esc(e.clave)}</b></p>` +
      `<p>${esc(e.desarrollo).replace(/<br><br>/g, '</p><p>')}</p><ul>${ops}</ul>` +
      `<p style="color:#666;font-size:12px">Fuentes: ${esc((e.fuentes ?? []).join(' · '))}</p>`;
  }
  const nota = p?.nota ? `<p style="background:#f6eed8;padding:6px 10px"><b>Nota actual:</b> ${esc(p.nota)}</p>` : '';
  return `<div style="font-family:Georgia,serif;max-width:720px;color:#222">
<h2 style="color:#5F2987;margin-bottom:4px">Reporte del test: pregunta ${esc(r.numero)} · ${esc(r.examen)}</h2>
<p style="color:#666;margin-top:0">id ${esc(r.pregunta)} · temas ${esc((p?.temas ?? []).join(', '))} · ${esc(r.oposicion)} · app ${esc(r.version)} · ${esc(r.creado)}</p>
<div style="border-left:4px solid #C9A227;padding:8px 12px;background:#faf7ee">
<p style="margin:0"><b>${esc(MOTIVOS[r.motivo] ?? r.motivo)}</b></p>
<p>${esc(r.comentario) || '<i>(sin comentario)</i>'}</p>
<p style="color:#666;font-size:12px;margin:0">De ${esc(r.nombre)} &lt;${esc(r.correo)}&gt;</p></div>
<h3 style="color:#5F2987">Pregunta</h3><p>${esc(p?.enunciado ?? '(no está en preguntas.json)')}</p>
${opciones.join('')}${nota}${exp}
<p style="color:#999;font-size:11px">Las fórmulas van en LaTeX. Lo manda al momento la función «reporteTest» (nube/functions/src/avisos.js).</p></div>`;
}

export function asuntoSugerencia(s) {
  const donde = [s.tema, s.recurso === 'ficha' ? 'ficha' : s.recurso].filter(Boolean).join(' · ');
  return `Sugerencia nueva · ${donde || 'sin tema'} · ${TIPOS[s.tipo] ?? s.tipo ?? 'otro'}`;
}

/** Aviso de una sugerencia: qué dice y dónde, sin nada de quien la manda. */
export function correoSugerencia(s, oposicion) {
  const filas = [
    ['Oposición', oposicion],
    ['Tema', s.tema],
    ['Material', s.recurso],
    ['Apartado', s.apartado],
    ['Tipo', TIPOS[s.tipo] ?? s.tipo],
    ['Desde', s.origen],
  ].filter(([, v]) => v).map(([k, v]) => `<tr><td style="padding:2px 12px 2px 0;color:#666">${k}</td><td>${esc(v)}</td></tr>`).join('');
  const bloque = (titulo, v) => (v ? `<h3 style="color:#5F2987;margin-bottom:4px">${titulo}</h3><p style="margin-top:0">${esc(v)}</p>` : '');
  return `<div style="font-family:Georgia,serif;max-width:720px;color:#222">
<h2 style="color:#5F2987;margin-bottom:4px">Ha llegado una sugerencia de mejora</h2>
<table style="font-size:14px;border-collapse:collapse">${filas}</table>
${s.cita ? `<blockquote style="border-left:4px solid #C9A227;margin:12px 0;padding:4px 12px;background:#faf7ee">${esc(s.cita)}</blockquote>` : ''}
${bloque('Qué no está bien', s.duda)}${bloque('Qué propone', s.propuesta)}
<p style="color:#666;font-size:13px">La tramita el agente de cada mañana (o <code>/sugerencias</code>). La bandeja es anónima: este aviso no lleva quién la manda.</p>
<p style="color:#999;font-size:11px">Lo manda al momento la función «sugerencia» (nube/functions/src/avisos.js).</p></div>`;
}
