// Animaciones con Motion (vendor/motion.min.js, empaquetado con scripts/vendor-motion.sh). Plan: MEJORAS-INTERFAZ.md.
// Lo cargan la portada y el simulador directamente y search-ui.js en el resto de páginas.
// - Portada: las tres tarjetas entran escalonadas y las novedades, al aparecer en pantalla.
// - Todas las páginas: tarjetas, grupos de temas, recursos y avisos entran al aparecer en pantalla;
//   las listas numeradas de ejercicios (.opo-ejercicios-lista) se unen con un hilo dorado que se traza.
// - window.Animar: ayudas para otros scripts (entrada, latido, temblor, contar, carta, ticket).
// Con «reducir movimiento» o sin Motion no se anima nada y todo se ve tal cual.
(function () {
    'use strict';
    var M = window.Motion;
    var quieto = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var ok = !!(M && M.animate && !quieto);
    var raiz = document.documentElement;
    if (!ok) raiz.classList.remove('anima');

    function muelle(extra) {
        var o = { type: M.spring, visualDuration: 0.5, bounce: 0.2 };
        for (var k in extra) o[k] = extra[k];
        return o;
    }
    function enPantalla(el) {
        var r = el.getBoundingClientRect();
        return r.bottom > 0 && r.top < window.innerHeight;
    }
    function limpiar(els) {
        els.forEach(function (el) { el.style.opacity = ''; el.style.transform = ''; });
    }

    // Entrada escalonada. Por defecto solo anima lo que aún no se ve; con {visibles: true}, también lo que se ve.
    function entrada(lista, op) {
        if (!ok) return;
        var els = Array.prototype.filter.call(lista || [], function (el) { return el.nodeType === 1; });
        var ya = els.filter(function (el) { return op && op.visibles && enPantalla(el); });
        if (ya.length) {
            M.animate(ya, { opacity: [0, 1], transform: ['translateY(12px)', 'none'] }, muelle({ delay: M.stagger(0.07) }))
                .then(function () { limpiar(ya); });
        }
        var cola = [], t = null;
        els.filter(function (el) { return !enPantalla(el); }).forEach(function (el) {
            el.style.opacity = '0';
            M.inView(el, function () {
                cola.push(el);
                clearTimeout(t);
                t = setTimeout(function () {
                    var grupo = cola; cola = [];
                    M.animate(grupo, { opacity: [0, 1], transform: ['translateY(16px)', 'none'] }, muelle({ delay: M.stagger(0.06) }))
                        .then(function () { limpiar(grupo); });
                }, 16);
            }, { amount: 0.15 });
        });
    }

    // Acierto: un pequeño rebote.
    function latido(el) {
        if (!ok || !el) return;
        M.animate(el, { transform: ['scale(1)', 'scale(1.04)', 'scale(1)'] }, { duration: 0.4, ease: 'easeOut' });
    }

    // Fallo: un temblor corto, de lado a lado.
    function temblor(el) {
        if (!ok || !el) return;
        M.animate(el, { transform: ['translateX(0)', 'translateX(-6px)', 'translateX(5px)', 'translateX(-3px)', 'translateX(2px)', 'translateX(0)'] },
            { duration: 0.42, ease: 'easeOut' });
    }

    // Un número que sube de 0 a su valor; formato(v) lo escribe. Sin animación, escribe el valor final.
    function contar(fin, formato, duracion) {
        if (!ok) { formato(fin); return; }
        var t0 = null, d = (duracion || 0.9) * 1000;
        function paso(t) {
            if (t0 === null) t0 = t;
            var k = Math.min(1, (t - t0) / d), e = 1 - Math.pow(1 - k, 3);
            formato(k < 1 ? fin * e : fin);
            if (k < 1) requestAnimationFrame(paso);
        }
        requestAnimationFrame(paso);
    }

    // Una hoja nueva del mazo de preguntas: entra desde el lado hacia el que se avanza (1 o -1).
    function carta(el, sentido) {
        if (!ok || !el) return;
        var x = (sentido || 1) * 28;
        M.animate(el, { opacity: [0, 1], transform: ['translateX(' + x + 'px) rotate(' + (sentido * 0.5) + 'deg)', 'none'] },
            muelle({ visualDuration: 0.4, bounce: 0.15 })).then(function () { limpiar([el]); });
    }

    // El resultado sale como un ticket de una impresora: se destapa de arriba abajo.
    function ticket(el) {
        if (!ok || !el) return;
        M.animate(el, { clipPath: ['inset(0 0 100% 0)', 'inset(0 0 0% 0)'], transform: ['translateY(-10px)', 'none'] },
            { duration: 0.9, ease: [0.3, 0, 0.2, 1] }).then(function () { el.style.clipPath = ''; el.style.transform = ''; });
    }

    // Hilo dorado entre los números de una lista: cada tramo se traza cuando se ve.
    function hilo(lista) {
        if (!ok || !lista) return;
        lista.classList.add('hilo-anima');
        Array.prototype.forEach.call(lista.children, function (li, i) {
            M.inView(li, function () { setTimeout(function () { li.classList.add('trazado'); }, 150 + i * 60); }, { amount: 0.6 });
        });
    }

    window.Animar = { ok: ok, entrada: entrada, latido: latido, temblor: temblor, contar: contar, carta: carta, ticket: ticket };

    function iniciar() {
        var tarjetas = document.querySelectorAll('.home-cards > .home-card');
        if (tarjetas.length && raiz.classList.contains('anima')) {
            M.animate(tarjetas, { opacity: [0, 1], transform: ['translateY(14px)', 'none'] }, muelle({ delay: M.stagger(0.08, { startDelay: 0.1 }) }))
                .then(function () { raiz.classList.remove('anima'); limpiar(Array.prototype.slice.call(tarjetas)); });
        }
        entrada(document.querySelectorAll('.novedades-lista > *, .economia-portada, .portada-tcee, .tema-card, .tema-group, .resource-item, .highlight-box, .app-banner, .estadistica-item, .history-table-wrapper, .newsletter-form, .about-info'));
        Array.prototype.forEach.call(document.querySelectorAll('.opo-ejercicios-lista'), hilo);
    }
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', iniciar);
    else iniciar();
    setTimeout(function () { raiz.classList.remove('anima'); }, 4000);   // que nada se quede escondido
})();
