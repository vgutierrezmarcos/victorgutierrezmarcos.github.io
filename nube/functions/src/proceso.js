// Disparador de la Action «Leer el proceso selectivo» (.github/workflows/leer-proceso.yml), en lugar
// de cron-job.org (Víctor, 6/12/2026): Cloud Scheduler la llama cada 2 minutos y esta función lanza la
// Action con workflow_dispatch (el cron de GitHub se salta muchas ejecuciones). Como la Action solo lee
// en cada disparo en horario de oficina y cada media hora el resto del tiempo, fuera de ese horario solo
// se dispara en los minutos 0-1 y 30-31: los demás disparos acabarían sin leer nada.

export const REPO = 'vgutierrezmarcos/victorgutierrezmarcos.github.io';

/** ¿Toca lanzarla ahora? `ahora` en UTC; el horario es el de Madrid. */
export function tocaLanzar(ahora = new Date()) {
  const partes = Object.fromEntries(new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Madrid', weekday: 'short', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
    .formatToParts(ahora).map((p) => [p.type, p.value]));
  const hora = Number(partes.hour);
  const minuto = Number(partes.minute);
  const laborable = !['Sat', 'Sun'].includes(partes.weekday);
  if (laborable && hora >= 8 && hora <= 20) return true;
  return minuto % 30 < 2;
}

export async function lanzarAction(token, fetchFn = fetch) {
  const r = await fetchFn(`https://api.github.com/repos/${REPO}/actions/workflows/leer-proceso.yml/dispatches`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', 'User-Agent': 'web-vgm-proceso' },
    body: JSON.stringify({ ref: 'main' }),
  });
  if (r.status !== 204) throw new Error(`GitHub: ${r.status} ${(await r.text()).slice(0, 300)}`);
}
