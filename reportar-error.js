/**
 * «Reportar un error» (Víctor, 6/12/2026: «si cualquier cosa no funciona, que puedan reportar un
 * error para que se intente solucionar»). Lo carga search-ui.js en todas las páginas.
 *
 * - Enlace «Reportar un error» en el pie de cada página.
 * - window.reportarError({ donde, detalle }) abre el formulario (lo usa exclusivos.js cuando un
 *   tema no carga).
 * - Guarda los últimos errores de la página y las peticiones que fallan (sin firmas ni datos del
 *   usuario) para mandarlos con el reporte, a la vista de quien lo manda.
 * El reporte va a la función reportarError de Google Cloud (nube/functions/src/errores.js), que
 * funciona aunque Cloudflare esté bloqueado y sin iniciar sesión, y le llega a Víctor por correo.
 */
(function () {
    'use strict';
    if (window.reportarError) return;
    var DESTINO = 'https://europe-west1-web-vgm.cloudfunctions.net/reportarError';
    var errores = [];
    var peticiones = [];
    function apuntar(lista, texto) {
        lista.push(new Date().toISOString().slice(11, 19) + ' ' + String(texto).slice(0, 500));
        if (lista.length > 20) lista.shift();
    }
    // Direcciones firmadas del almacén (…/t/<caducidad>.<firma>/…): fuera la firma.
    function limpiarUrl(u) {
        return String(u || '').replace(/\/t\/\d+\.[0-9a-f]{32}\//, '/t/…/').replace(/[?#].*$/, '').slice(0, 250);
    }

    window.addEventListener('error', function (e) {
        if (e.message) apuntar(errores, e.message + (e.filename ? ' (' + limpiarUrl(e.filename) + ':' + e.lineno + ')' : ''));
        else if (e.target && (e.target.src || e.target.href)) apuntar(peticiones, 'no carga ' + limpiarUrl(e.target.src || e.target.href));
    }, true);
    window.addEventListener('unhandledrejection', function (e) {
        var r = e.reason;
        apuntar(errores, 'Promesa: ' + (r && (r.message || r.code) ? (r.code ? r.code + ' ' : '') + (r.message || '') : String(r)));
    });
    if (window.fetch) {
        var fetchOriginal = window.fetch;
        window.fetch = function (recurso, opciones) {
            var url = typeof recurso === 'string' ? recurso : (recurso && recurso.url) || '';
            return fetchOriginal.apply(this, arguments).then(function (r) {
                if (!r.ok && r.status !== 304) apuntar(peticiones, r.status + ' ' + limpiarUrl(url));
                return r;
            }, function (err) {
                apuntar(peticiones, (err && err.name === 'AbortError' ? 'sin respuesta ' : 'sin conexión ') + limpiarUrl(url));
                throw err;
            });
        };
    }

    function tecnico() {
        var sesion = false;
        try { sesion = !!(window.firebase && firebase.apps && firebase.apps.length && firebase.auth().currentUser); } catch (e) { /* sin Firebase */ }
        var servidor = '';
        try { servidor = sessionStorage.getItem('tcee_servidor') || ''; } catch (e) { /* sin almacenamiento */ }
        return {
            navegador: navigator.userAgent,
            plataforma: (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || '',
            pantalla: window.innerWidth + '×' + window.innerHeight,
            sesion: sesion,
            servidor: servidor,
            errores: errores.slice(),
            peticiones: peticiones.slice()
        };
    }

    var estilos = false;
    function ponerEstilos() {
        if (estilos) return;
        estilos = true;
        var s = document.createElement('style');
        s.textContent =
            '.reporte-dialogo{border:1px solid var(--color-border,#ccc);border-radius:10px;padding:0;max-width:560px;width:calc(100% - 32px);background:var(--color-bg-light,#fff);color:var(--color-text,#222)}' +
            '.reporte-dialogo::backdrop{background:rgba(22,19,26,.45)}' +
            '.reporte-dialogo form{padding:1.2rem 1.3rem 1.1rem}' +
            '.reporte-dialogo h2{margin:0 0 .3rem;color:var(--color-primary,#5F2987);font-size:1.3rem}' +
            '.reporte-dialogo p{margin:.3rem 0 .8rem}' +
            '.reporte-dialogo label{display:block;font-weight:600;margin:.7rem 0 .25rem}' +
            '.reporte-dialogo textarea,.reporte-dialogo input[type=email]{width:100%;box-sizing:border-box;font:inherit;padding:.5rem .6rem;border:1px solid var(--color-border-strong,#999);border-radius:6px;background:var(--color-bg,#fff);color:inherit}' +
            '.reporte-dialogo textarea{min-height:7rem;resize:vertical}' +
            '.reporte-dialogo .reporte-trampa{position:absolute;left:-9999px;width:1px;height:1px;overflow:hidden}' +
            '.reporte-dialogo details{margin:.8rem 0;font-size:.85rem;color:var(--color-text-light,#666)}' +
            '.reporte-dialogo pre{white-space:pre-wrap;word-break:break-word;max-height:12rem;overflow:auto;background:var(--color-bg-cream,#f6f3ea);padding:.5rem;border-radius:6px;font-size:.75rem}' +
            '.reporte-dialogo .reporte-botones{display:flex;gap:.6rem;justify-content:flex-end;flex-wrap:wrap;margin-top:1rem}' +
            '.reporte-dialogo .reporte-estado{margin:.6rem 0 0;font-size:.9rem}' +
            '.reporte-enlace{background:none;border:0;padding:0;font:inherit;color:inherit;text-decoration:underline;cursor:pointer}';
        document.head.appendChild(s);
    }

    function abrir(opciones) {
        opciones = opciones || {};
        ponerEstilos();
        var d = document.createElement('dialog');
        d.className = 'reporte-dialogo';
        d.setAttribute('aria-labelledby', 'reporte-titulo');
        d.innerHTML =
            '<form method="dialog" novalidate>' +
            '<h2 id="reporte-titulo">Reportar un error</h2>' +
            '<p>Cuéntame qué ha fallado y lo intentaré arreglar. Si quieres que te conteste, deja tu correo.</p>' +
            '<label for="reporte-texto">¿Qué ha pasado?</label>' +
            '<textarea id="reporte-texto" required maxlength="4000" placeholder="Por ejemplo: el tema 3.A.27 se queda cargando y no se abre"></textarea>' +
            '<label for="reporte-correo">Tu correo (opcional)</label>' +
            '<input id="reporte-correo" type="email" autocomplete="email" maxlength="200">' +
            '<div class="reporte-trampa" aria-hidden="true"><label>Web <input name="web" tabindex="-1" autocomplete="off"></label></div>' +
            '<details><summary>Datos técnicos que se envían</summary><pre></pre></details>' +
            '<div class="reporte-botones"><button type="button" class="boton boton--secundario" data-cerrar>Cancelar</button><button type="submit" class="boton">Enviar</button></div>' +
            '<p class="reporte-estado" role="status"></p>' +
            '</form>';
        document.body.appendChild(d);
        var texto = d.querySelector('#reporte-texto');
        var correo = d.querySelector('#reporte-correo');
        var estado = d.querySelector('.reporte-estado');
        var enviar = d.querySelector('button[type=submit]');
        if (opciones.detalle) texto.value = opciones.detalle + '\n\n';
        var donde = opciones.donde || location.href.replace(/[?#].*$/, '');
        var datos = tecnico();
        d.querySelector('pre').textContent = 'Página: ' + donde + '\n' + JSON.stringify(datos, null, 1);
        function cerrar() { d.close(); d.remove(); }
        d.querySelector('[data-cerrar]').addEventListener('click', cerrar);
        d.addEventListener('cancel', function () { setTimeout(function () { d.remove(); }, 0); });
        d.querySelector('form').addEventListener('submit', function (e) {
            e.preventDefault();
            if (texto.value.trim().length < 3) { estado.textContent = 'Escribe qué ha fallado.'; texto.focus(); return; }
            enviar.disabled = true;
            estado.textContent = 'Enviando…';
            fetch(DESTINO, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ descripcion: texto.value.trim(), correo: correo.value.trim(), donde: donde, origen: 'web', tecnico: datos, web: d.querySelector('[name=web]').value })
            }).then(function (r) {
                return r.json().catch(function () { return {}; }).then(function (j) {
                    if (!r.ok) throw new Error(j.error || 'Error ' + r.status);
                    estado.textContent = 'Recibido. Gracias: lo revisaré lo antes posible' + (correo.value.trim() ? ' y te escribiré.' : '.');
                    enviar.hidden = true;
                    d.querySelector('[data-cerrar]').textContent = 'Cerrar';
                });
            }).catch(function (err) {
                enviar.disabled = false;
                estado.innerHTML = 'No se ha podido enviar (' + String(err.message || err).replace(/</g, '&lt;') + '). Escríbeme a <a href="mailto:contacto@victorgutierrezmarcos.es?subject=Error%20en%20la%20web">contacto@victorgutierrezmarcos.es</a>.';
            });
        });
        if (d.showModal) d.showModal(); else d.setAttribute('open', '');
        texto.focus();
    }
    window.reportarError = abrir;

    function enlacePie() {
        var nav = document.querySelector('.site-footer .footer-inf nav');
        if (!nav || nav.querySelector('.reporte-enlace')) return;
        ponerEstilos();   // sin esto, el botón se ve como un botón del sistema hasta abrir el formulario
        var b = document.createElement('button');
        b.type = 'button';
        b.className = 'reporte-enlace';
        b.textContent = 'Reportar un error';
        b.addEventListener('click', function () { abrir(); });
        nav.appendChild(b);
    }
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', enlacePie);
    else enlacePie();
})();
