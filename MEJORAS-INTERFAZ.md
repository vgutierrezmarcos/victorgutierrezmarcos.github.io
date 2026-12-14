# Mejoras de interfaz: animación (plan)

Salió de revisar las librerías de animación que se recomendaban en dos hilos de X (dic. 2026): de 14 repos solo encajan
**Motion** (motiondivision/motion, MIT) y **anime.js** (juliangarnier/anime, MIT). Se descartan affectUI (React),
Manim, Motion Canvas, Remotion, gifenc (vídeo), Konva, two.js, Lume (canvas/3D), Shifty, ola y TweenJS (obsoletos o
innecesarios). Se usa **Motion** porque, con solo lo necesario (`animate` de `motion/mini`, `spring`, `stagger`, `inView`),
pesa unos 6 KB comprimido frente a unos 21 KB de anime.js.

Reglas: sin `package.json` en la web; la librería va empaquetada en un fichero propio (`vendor/motion.min.js`, se rehace
con `scripts/vendor-motion.sh`). Todo respeta `prefers-reduced-motion` y la web funciona igual si el fichero no carga.

## Web (victorgutierrezmarcos.es)

- [x] `vendor/motion.min.js` + `animaciones.js` (ayudas comunes: entrada escalonada al aparecer en pantalla).
- [x] Portada: entrada escalonada de las tres tarjetas y de las novedades.
- [x] Simulador, pregunta suelta: rebote al acertar y pequeño temblor al fallar.
- [x] Simulador, resultados: la nota sube como un contador.
- [ ] Revisar en el navegador (escritorio, móvil y modo oscuro) antes de publicar.

## App Flutter (`app/`), para cuando se pida

La app apenas tiene animación (6 `AnimationController`, 1 `AnimatedSwitcher`). Las librerías JS no sirven en Flutter;
sus equivalentes:

| Paquete | Uso |
|---|---|
| `animations` (oficial) | Transiciones Material con go_router: eje compartido entre pasos del test, fundido entre pestañas, tarjeta de tema que se abre en su ficha (container transform). |
| `flutter_animate` | Listas escalonadas (temas, novedades, historial), temblor al fallar y rebote al acertar en el test, contadores en resultados. |
| `lottie` | Celebración breve al terminar un test o mantener la racha; ilustraciones de pantallas vacías. |
| `SpringSimulation` (Flutter, sin dependencias) | Hojas inferiores y tarjetas que se arrastran con rebote. |

Orden: 1) transiciones entre pantallas, 2) feedback del test, 3) resultados con contador y celebración, 4) listas.
Respetar `MediaQuery.disableAnimations`; vibración solo en acierto/fallo (ya existe `vibration`). Tras tocar `app/lib/`,
recompilar la versión web con `python3 scripts/publicar-app-web.py`.
