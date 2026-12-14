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

## Segunda ronda: ideas de diseño (dic. 2026)

Salen de un tercer hilo de X con webs de inspiración, revisadas a fondo: scrolltide.co, cta.gallery, inspora.design,
recordmee.com y ui.shadcn.com. Ninguna da código reutilizable gratis sin compilación: scrolltide (39 $/mes, 144 $/año)
y recordmee (créditos) venden *prompts* para React con licencia que prohíbe redistribuirlos; inspora y cta.gallery son
galerías de trabajos ajenos (solo inspiración); shadcn/ui es MIT (comprobado en GitHub) pero React. Solo se apuntan
**ideas**, que se programan desde cero con CSS + Motion. No hace falta pagar nada.

### Web
- [x] Simulador, pantalla de resultado como «ticket» que sale de una impresora, con borde troquelado, y un anillo SVG
      con la nota por bloques que se rellena con `Animar.contar`. Ideas: «Receipt Printer», «Tear Ticket», «Volta».
- [x] Simulador, barra de progreso como camino de pasos que se va dibujando. Idea: «Step Path».
- [x] Repaso rápido con tarjetas en mazo (se desliza la de arriba y asoma la siguiente). Idea: «Deal Deck».
- [x] Tokens de color con los nombres de shadcn (`--background`, `--foreground`, `--primary`, `--muted`, `--border`,
      `--ring`, `--destructive`, `--chart-1…5`, `--radius`) y modo oscuro sobrescribiéndolos en un solo selector.
      Ordena el CSS y deja el mismo vocabulario para la app.
- [x] CTA de la portada con la estructura de cta.gallery: titular, beneficio concreto («Haz un test de 10 preguntas»),
      un botón y microcopia («Sin registro»). Sin cuentas atrás ni urgencias falsas.

Hecho (dic. 2026), en toda la web: `search-ui.js` carga Motion y `animaciones.js` en todas las páginas; tarjetas
de temas, grupos, recursos, avisos y estadísticas entran al verse; hilo dorado entre los cinco ejercicios. Simulador:
mazo de hojas que entra desde el lado al que se avanza (también en la pregunta suelta), hilo de avance bajo la
cabecera, resultado como ticket troquelado que sale impreso, anillo con la nota sobre 10 y barras por bloque que
crecen. Portada: botón al simulador con microcopia. Alias de tokens con nombres de shadcn en `:root`.
Pendiente: revisarlo en el móvil.

### App Flutter (para cuando se pida)
- [ ] Llevar esos mismos tokens a `ColorScheme`/`ThemeExtension`.
- [ ] Anillo de nota por bloques (`CustomPainter` + animación), mazo de tarjetas deslizable y cargador que cambia de
      forma entre estados (idea: «Mull»).
- [ ] Fondo sutil con `FragmentProgram` (sombreador propio, pausado fuera de pantalla y con `disableAnimations`).
