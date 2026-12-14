// Animaciones con Motion (vendor/motion.min.js, empaquetado con scripts/vendor-motion.sh). Plan: MEJORAS-INTERFAZ.md.
// - Portada: las tres tarjetas entran escalonadas y las novedades, al aparecer en pantalla.
// - window.Animar: ayudas para otros scripts (entrada, latido, temblor, contar).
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

    window.Animar = { ok: ok, entrada: entrada, latido: latido, temblor: temblor, contar: contar };

    function iniciar() {
        var tarjetas = document.querySelectorAll('.home-cards > .home-card');
        if (tarjetas.length && raiz.classList.contains('anima')) {
            M.animate(tarjetas, { opacity: [0, 1], transform: ['translateY(14px)', 'none'] }, muelle({ delay: M.stagger(0.08, { startDelay: 0.1 }) }))
                .then(function () { raiz.classList.remove('anima'); limpiar(Array.prototype.slice.call(tarjetas)); });
        }
        entrada(document.querySelectorAll('.novedades-lista > *, .economia-portada, .portada-tcee'));
    }
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', iniciar);
    else iniciar();
    setTimeout(function () { raiz.classList.remove('anima'); }, 4000);   // que nada se quede escondido
})();
