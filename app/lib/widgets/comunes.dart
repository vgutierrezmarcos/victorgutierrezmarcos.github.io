import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/avisos_breves.dart';
import '../data/models/oposicion.dart';
import '../core/constants.dart';
import '../core/providers.dart';
import '../theme/app_theme.dart';
import 'boton_oposicion.dart';
import 'sincronizar.dart';
import '../features/mas/reportar_error_page.dart';

/// Una subpestaña de un bloque (Estudiar, Cantes): su texto, su icono y, si
/// aporta, una cifra («177», «1.004 preguntas»); [cifraCorta] es la que cabe
/// en pantallas estrechas (solo el número).
class PestanaBoton {
  const PestanaBoton({required this.texto, required this.icono, this.cifra, this.cifraCorta, this.descripcion});
  final String texto;
  final IconData icono;
  final String? cifra;
  final String? cifraCorta;
  /// Para el lector de pantalla y el tooltip («Temas del temario, 177»).
  final String? descripcion;
}

/// Subpestañas de un bloque como botones segmentados, debajo de la cabecera y
/// sobre el fondo: el activo relleno en morado, los demás con borde. Antes
/// eran pestañas de texto dentro de la cabecera morada y había quien no veía
/// que «Test» era otro sitio al que ir. Es la misma pieza que «Tu papel en
/// TCEE» (Más), con icono y cifra. Solo cambia [indice]; el estado lo lleva
/// quien la usa (`subpestana*Provider`).
class BotonesPestanas extends StatelessWidget {
  const BotonesPestanas({super.key, required this.indice, required this.pestanas, required this.onCambiar});
  final int indice;
  final List<PestanaBoton> pestanas;
  final ValueChanged<int> onCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(Espacio.e4, Espacio.e3, Espacio.e4, Espacio.e1),
      child: LayoutBuilder(builder: (context, c) {
        // En estrecho (tres botones en un móvil pequeño) la cifra se queda en el número.
        final estrecho = c.maxWidth / pestanas.length < 170;
        return SizedBox(
          width: double.infinity,
          child: SegmentedButton<int>(
            segments: [
              for (var i = 0; i < pestanas.length; i++)
                ButtonSegment(
                  value: i,
                  icon: Icon(pestanas[i].icono, size: 18),
                  label: _EtiquetaPestana(pestanas[i], estrecho: estrecho),
                  tooltip: pestanas[i].descripcion ?? pestanas[i].texto,
                ),
            ],
            selected: {indice.clamp(0, pestanas.length - 1)},
            onSelectionChanged: (s) => onCambiar(s.first),
            showSelectedIcon: false,
            style: ButtonStyle(
              textStyle: WidgetStatePropertyAll(context.textos.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.1)),
              padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8, vertical: 11)),
              side: WidgetStateProperty.resolveWith((s) => BorderSide(color: s.contains(WidgetState.selected) ? context.esquema.primary : context.colores.borde, width: 1.2)),
            ),
          ),
        );
      }),
    );
  }
}

class _EtiquetaPestana extends StatelessWidget {
  const _EtiquetaPestana(this.p, {required this.estrecho});
  final PestanaBoton p;
  final bool estrecho;

  @override
  Widget build(BuildContext context) {
    final cifra = estrecho ? (p.cifraCorta ?? p.cifra) : p.cifra;
    final color = DefaultTextStyle.of(context).style.color;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: p.texto),
        if (cifra != null && cifra.isNotEmpty)
          TextSpan(text: ' · $cifra', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: color?.withValues(alpha: 0.78))),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
    );
  }
}

/// Cabecera de la web (.site-header): degradado morado, título centrado en
/// blanco y serif, y la línea dorada al pie. Sustituye a AppBar en toda la app.
class BarraWeb extends StatelessWidget implements PreferredSizeWidget {
  const BarraWeb({super.key, this.title, this.subtitulo, this.actions, this.leading, this.bottom, this.conTema = true, this.conOposicion = false, this.conSincronizar});

  final Widget? title;
  /// Línea en cursiva bajo el título (.site-description).
  final String? subtitulo;
  final List<Widget>? actions;
  final Widget? leading;
  final PreferredSizeWidget? bottom;
  /// Botón para cambiar entre modo claro y oscuro (en todas las pantallas salvo donde estorbe).
  final bool conTema;
  /// Botón para cambiar de oposición arriba a la izquierda (en las cinco
  /// pestañas; en las demás pantallas ahí va la flecha de volver).
  final bool conOposicion;

  /// Botón de sincronizar con la nube (solo con sesión). Por defecto, en las
  /// mismas pantallas que el de la oposición: las pestañas principales.
  final bool? conSincronizar;

  static const _altoLinea = 2.0;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0) + _altoLinea);

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Theme(
      // Los botones de texto de la cabecera van en blanco sobre el morado.
      data: tema.copyWith(textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Colors.white, textStyle: tema.textTheme.labelLarge))),
      child: AppBar(
        leading: leading ?? (conOposicion ? const BotonOposicion() : null),
        actions: [...?actions, if (conSincronizar ?? conOposicion) const BotonSincronizar(), if (conTema) const BotonTema()],
        title: subtitulo == null
            ? title
            : Column(mainAxisSize: MainAxisSize.min, children: [
                if (title != null) title!,
                Text(subtitulo!, style: TextStyle(fontFamily: Fuentes.serif, fontStyle: FontStyle.italic, fontSize: 13, fontWeight: FontWeight.w400, color: Colors.white.withValues(alpha: 0.9))),
              ]),
        flexibleSpace: ColoredBox(color: context.colorCabecera),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight((bottom?.preferredSize.height ?? 0) + _altoLinea),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (bottom != null) bottom!,
            Container(height: _altoLinea, color: context.temaOscuro ? Paleta.dDorado : Paleta.dorado),
          ]),
        ),
      ),
    );
  }
}

/// Tarjeta con el estilo de la web (.tema-card): papel liso, borde fino y
/// esquinas de 8. [destacada] (o [color] morado pálido, por compatibilidad) la
/// pinta como la caja destacada de la web (.highlight-box): fondo lila liso.
class Tarjeta extends StatelessWidget {
  const Tarjeta({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16), this.color, this.destacada = false});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  final bool destacada;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final lila = destacada || (color != null && color == c.primarioPalido);
    final fondo = lila ? c.primarioPalido : (color != null ? Color.alphaBlend(color!, c.superficie) : c.superficie);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: fondo,
        border: Border.all(color: lila ? Color.lerp(c.primarioPalido, context.esquema.primary, 0.25)! : c.borde),
        borderRadius: BorderRadius.circular(Radios.tarjeta),
        boxShadow: context.sombraSuave,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Tipos de [Aviso]: información (lila), aviso (dorado) y error (granate).
enum TipoAviso { info, aviso, error }

/// Aviso breve en la parte alta de una pantalla (versión nueva, clase
/// cancelada, avisos del administrador…): franja de color liso con icono,
/// texto y, si hace falta, una acción. No parece una tarjeta más.
class Aviso extends StatelessWidget {
  const Aviso({super.key, required this.titulo, this.texto, this.icono, this.tipo = TipoAviso.info, this.accion, this.onTap});
  final String titulo;
  final String? texto;
  final IconData? icono;
  final TipoAviso tipo;
  final Widget? accion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final oscuro = context.temaOscuro;
    final (fondo, tinta) = switch (tipo) {
      TipoAviso.info => (c.primarioPalido, context.esquema.primary),
      TipoAviso.aviso => (oscuro ? const Color(0xFF33291A) : const Color(0xFFF6EED8), c.dorado),
      TipoAviso.error => (oscuro ? const Color(0xFF3A1E25) : const Color(0xFFF6E4E6), oscuro ? const Color(0xFFE0899A) : const Color(0xFF8E2A3B)),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Espacio.e3),
      child: Material(
        color: fondo,
        borderRadius: BorderRadius.circular(Radios.boton),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(children: [
              Icon(icono ?? Icons.info_outline, color: tinta, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(titulo, style: context.textos.titleSmall?.copyWith(fontSize: 15, height: 1.3)),
                  if (texto != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(texto!, style: context.textos.bodySmall)),
                ]),
              ),
              if (accion != null) ...[const SizedBox(width: 8), accion!] else if (onTap != null) Icon(Icons.chevron_right, color: c.textoClaro),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Estado vacío de una lista: icono, una frase que dice qué aparecerá ahí y,
/// si hace falta, la acción para añadir lo primero.
class VacioVista extends StatelessWidget {
  const VacioVista({super.key, required this.texto, this.icono = Icons.inbox_outlined, this.accion});
  final String texto;
  final IconData icono;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: Espacio.e5, horizontal: Espacio.e4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icono, size: 32, color: context.colores.textoClaro),
          const SizedBox(height: Espacio.e2),
          Text(texto, textAlign: TextAlign.center, style: context.textos.bodySmall),
          if (accion != null) ...[const SizedBox(height: Espacio.e3), accion!],
        ]),
      );
}

/// Bloque de filas agrupadas con un título en versalitas (pantallas de
/// ajustes): una sola tarjeta con separadores, en lugar de filas sueltas.
class GrupoFilas extends StatelessWidget {
  const GrupoFilas({super.key, this.titulo, required this.children});
  final String? titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Padding(
      padding: const EdgeInsets.only(bottom: Espacio.e4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (titulo != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(titulo!, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 16, fontFeatures: versalitas, letterSpacing: 0.6, color: c.textoSuave)),
          ),
        Material(
          color: c.superficie,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radios.tarjeta), side: BorderSide(color: c.borde)),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: c.bordeClaro, indent: 16, endIndent: 0),
              children[i],
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Título de sección como ".section-title" de la web: serif morado, subrayado
/// morado del ancho del texto y un rombo en el centro del subrayado.
class TituloSeccion extends StatelessWidget {
  const TituloSeccion(this.texto, {super.key, this.accion});
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    final morado = context.esquema.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: IntrinsicWidth(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Text(texto, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 19, fontWeight: FontWeight.w700, color: morado, height: 1.25)),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 12,
                    child: Stack(alignment: Alignment.center, children: [
                      Container(height: 1, color: morado),
                      Container(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        // El rombo no existe en la serif: se toma de la sans.
                        child: Text('◆', style: TextStyle(fontFamily: Fuentes.sans, fontSize: 8, height: 1, color: context.colores.dorado)),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          if (accion != null) Padding(padding: const EdgeInsets.only(left: 8), child: accion!),
        ],
      ),
    );
  }
}

/// Subtítulo dentro de una caja, como los h3 del simulador de la web: serif
/// con un subrayado dorado a todo el ancho.
class Subtitulo extends StatelessWidget {
  const Subtitulo(this.texto, {super.key, this.accion});
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colores.dorado, width: 2))),
        child: Row(children: [
          Expanded(child: Text(texto, style: context.textos.titleMedium)),
          if (accion != null) accion!,
        ]),
      );
}

/// Grupo desplegable de la web (.tema-group-header): barra con degradado
/// morado, signo § y texto blanco; debajo, el contenido sobre blanco.
class GrupoDesplegable extends StatefulWidget {
  const GrupoDesplegable({super.key, required this.titulo, this.subtitulo, required this.children, this.abierto = false, this.accion});
  final String titulo;
  final String? subtitulo;
  final List<Widget> children;
  final bool abierto;
  /// Control a la derecha de la barra (p. ej. «Todos»).
  final Widget? accion;

  @override
  State<GrupoDesplegable> createState() => _GrupoDesplegableState();
}

class _GrupoDesplegableState extends State<GrupoDesplegable> with AutomaticKeepAliveClientMixin {
  late bool _abierto = widget.abierto;

  // Un grupo abierto no se cierra solo al salir de la pantalla por el desplazamiento.
  @override
  bool get wantKeepAlive => _abierto;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tema = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: context.colorCabecera, borderRadius: BorderRadius.circular(Radios.boton)),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() {
                _abierto = !_abierto;
                updateKeepAlive();
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                child: Row(children: [
                  Text('§', style: TextStyle(fontFamily: Fuentes.serif, fontSize: 21, height: 1, color: context.temaOscuro ? Paleta.dDoradoClaro : Paleta.doradoClaro)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(widget.titulo, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 16.5, fontWeight: FontWeight.w700, color: Colors.white, height: 1.25)),
                      if (widget.subtitulo != null) Text(widget.subtitulo!, style: TextStyle(fontFamily: Fuentes.sans, fontSize: 12, color: Colors.white.withValues(alpha: 0.85))),
                    ]),
                  ),
                  if (widget.accion != null)
                    Theme(
                      data: tema.copyWith(textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Colors.white, textStyle: tema.textTheme.labelLarge))),
                      child: widget.accion!,
                    ),
                  AnimatedRotation(turns: _abierto ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: Icon(Icons.expand_more, color: Colors.white.withValues(alpha: 0.85))),
                ]),
              ),
            ),
          ),
        ),
        if (_abierto)
          // Material (y no una caja de color) para que se vean las pulsaciones de las filas.
          Material(
            color: context.colores.superficie,
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(6)),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < widget.children.length; i++)
                // Cada fila con su línea inferior, como .tema-item.
                DecoratedBox(
                  decoration: BoxDecoration(border: i == widget.children.length - 1 ? null : Border(bottom: BorderSide(color: context.colores.bordeClaro))),
                  child: widget.children[i],
                ),
            ]),
          ),
      ]),
    );
  }
}

/// Código y título de un tema como en las listas de la web (.tema-item):
/// "Tema 3.A.1" en morado y sans seminegrita, y el título en texto normal.
class TextoTema extends StatelessWidget {
  const TextoTema(this.codigo, this.titulo, {super.key, this.maxLines = 2, this.atenuado = false, this.color});
  final String codigo;
  final String titulo;
  final int maxLines;
  /// Tema sin PDF: en gris, como .tema-item-unavailable.
  final bool atenuado;
  /// Color del bloque del tema en la organización del temario: el código se
  /// pinta en una casilla de ese color, como en el PowerPoint.
  final Color? color;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          if (color != null)
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 6), child: CasillaTema(codigo, color: color!)))
          else
            TextSpan(text: codigo, style: TextStyle(fontWeight: FontWeight.w600, color: atenuado ? context.colores.textoClaro : context.esquema.primary)),
          TextSpan(text: titulo.isEmpty ? '' : (color != null ? titulo : ' · $titulo')),
        ]),
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontFamily: Fuentes.sans, fontSize: 14, height: 1.35, color: atenuado ? context.colores.textoClaro : context.esquema.onSurface),
      );
}

/// Casilla con el código de un tema sobre el color de su bloque, como las del
/// PowerPoint de organización del temario. [apagada] la deja en contorno
/// (tema aún no estudiado en las vistas de progreso).
class CasillaTema extends StatelessWidget {
  const CasillaTema(this.codigo, {super.key, required this.color, this.apagada = false, this.grande = false, this.onTap});
  final String codigo;
  final Color color;
  final bool apagada;
  final bool grande;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final texto = apagada ? context.esquema.onSurface : (color.computeLuminance() > 0.42 ? const Color(0xFF1F1F1F) : Colors.white);
    final caja = Container(
      padding: EdgeInsets.symmetric(horizontal: grande ? 10 : 6, vertical: grande ? 5 : 2),
      decoration: BoxDecoration(
        color: apagada ? color.withValues(alpha: 0.12) : color,
        border: Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(Radios.control),
      ),
      child: Text(codigo, style: TextStyle(fontFamily: Fuentes.sans, fontSize: grande ? 14 : 12, fontWeight: FontWeight.w600, height: 1.2, color: texto)),
    );
    return onTap == null ? caja : GestureDetector(onTap: onTap, child: caja);
  }
}

/// Banda morada con cifras en blanco (.contador-seleccion del simulador).
class Contador extends StatelessWidget {
  const Contador({super.key, required this.cifras});
  final List<({String valor, String etiqueta})> cifras;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(color: context.colorCabecera, borderRadius: BorderRadius.circular(Radios.tarjeta)),
        child: Row(children: [
          for (final c in cifras)
            Expanded(
              child: Column(children: [
                FittedBox(child: Text(c.valor, style: TextStyle(fontFamily: Fuentes.sans, fontSize: 26, fontWeight: FontWeight.w600, color: Colors.white, height: 1.1))),
                Text(c.etiqueta, textAlign: TextAlign.center, style: TextStyle(fontFamily: Fuentes.sans, fontSize: 12.5, color: Colors.white.withValues(alpha: 0.88))),
              ]),
            ),
        ]),
      );
}

/// Rueda de carga; si tarda más de [avisarTras], ofrece avisar del problema.
class Cargando extends StatefulWidget {
  const Cargando({super.key, this.texto, this.avisarTras = const Duration(seconds: 30)});
  final String? texto;
  final Duration avisarTras;
  @override
  State<Cargando> createState() => _CargandoState();
}

class _CargandoState extends State<Cargando> {
  Timer? _reloj;
  bool _tarda = false;

  @override
  void initState() {
    super.initState();
    _reloj = Timer(widget.avisarTras, () {
      if (mounted) setState(() => _tarda = true);
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            if (widget.texto != null) ...[const SizedBox(height: 12), Text(widget.texto!, style: context.textos.bodySmall)],
            if (_tarda) ...[
              const SizedBox(height: 16),
              Text('¿No termina de cargar? Prueba a volver atrás y entrar de nuevo, o', textAlign: TextAlign.center, style: context.textos.bodySmall),
              TextButton.icon(
                onPressed: () => abrirReporteError(context, detalle: 'Se queda cargando: «${widget.texto ?? 'cargando'}» durante más de ${widget.avisarTras.inSeconds} s.', donde: ModalRoute.of(context)?.settings.name ?? ''),
                icon: const Icon(Icons.bug_report_outlined, size: 18),
                label: const Text('Avisar del problema'),
              ),
            ],
          ]),
        ),
      );
}

class ErrorVista extends StatelessWidget {
  const ErrorVista({super.key, required this.error, this.reintentar, this.detalle = false});
  final Object error;
  final VoidCallback? reintentar;

  /// Enseña también el error tal cual (en pequeño), para poder contarlo si
  /// se repite.
  final bool detalle;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.cloud_off, size: 40, color: context.colores.textoClaro),
            const SizedBox(height: 12),
            Text('No se pudo cargar el contenido', style: context.textos.titleMedium),
            const SizedBox(height: 6),
            Text('Comprueba la conexión. Lo ya descargado sigue disponible sin red.',
                textAlign: TextAlign.center, style: context.textos.bodySmall),
            if (detalle) ...[
              const SizedBox(height: 8),
              SelectableText('$error', textAlign: TextAlign.center, style: context.textos.labelSmall?.copyWith(color: context.colores.textoClaro)),
            ],
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: [
              if (reintentar != null) OutlinedButton(onPressed: reintentar, child: const Text('Reintentar')),
              TextButton.icon(
                onPressed: () => abrirReporteError(context, detalle: 'No se pudo cargar el contenido: $error', donde: ModalRoute.of(context)?.settings.name ?? ''),
                icon: const Icon(Icons.bug_report_outlined, size: 18),
                label: const Text('Avisar del problema'),
              ),
            ]),
          ]),
        ),
      );
}

/// Etiqueta pequeña (.tema-card-badge, .pregunta-tipo).
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.texto, {super.key, this.color});
  final String texto;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.esquema.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
      child: Text(texto, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 14, height: 1.1, color: c, fontFeatures: versalitas, letterSpacing: 0.5)),
    );
  }
}

/// Cifra destacada (".estadistica-item" del simulador de la web): número en
/// sans y etiqueta en mayúsculas, centrados sobre blanco.
class Estadistica extends StatelessWidget {
  const Estadistica({super.key, required this.valor, required this.etiqueta, this.icono, this.color, this.detalle, this.onTap});
  final String valor;
  final String etiqueta;
  /// Se conserva por compatibilidad; la web no usa iconos en estas cajas.
  final IconData? icono;
  final Color? color;
  /// Línea pequeña bajo la etiqueta (p. ej. una fecha).
  final String? detalle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: context.colores.superficie,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: context.colores.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              FittedBox(child: Text(valor, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 40, fontWeight: FontWeight.w700, height: 1.05, color: color ?? context.esquema.primary, fontFeatures: const [FontFeature.liningFigures()]))),
              const SizedBox(height: 4),
              Text(etiqueta, textAlign: TextAlign.center, style: TextStyle(fontFamily: Fuentes.serif, fontSize: 15, height: 1.25, color: context.esquema.onSurface)),
              if (detalle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(detalle!, textAlign: TextAlign.center, style: TextStyle(fontFamily: Fuentes.sans, fontSize: 12, color: context.colores.textoClaro))),
            ]),
          ),
        ),
      );
}

Future<void> abrirUrl(BuildContext context, String? url, {bool enApp = false}) async {
  if (url == null || url.isEmpty) {
    ScaffoldMessenger.of(context).mostrar(const SnackBar(content: Text('Enlace no disponible todavía')));
    return;
  }
  final uri = Uri.parse(url);
  final ok = await launchUrl(uri, mode: enApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).mostrar(const SnackBar(content: Text('No se pudo abrir el enlace')));
  }
}

String formatoTiempo(int segundos) {
  final h = segundos ~/ 3600, m = (segundos % 3600) ~/ 60, s = segundos % 60;
  if (h > 0) return '${h}h ${m}min';
  if (m > 0) return '${m}min ${s}s';
  return '${s}s';
}

String formatoNota(double n) => n.toStringAsFixed(2).replaceAll('.', ',');

/// Cuenta atrás legible: "en 3 días", "en 5 h 20 min", "en 12 min", "ahora".
String cuentaAtras(DateTime fecha, [DateTime? ahora]) {
  final d = fecha.difference(ahora ?? DateTime.now());
  if (d.isNegative) return d.inMinutes > -120 ? 'ahora' : 'pasado';
  if (d.inDays >= 2) return 'en ${d.inDays} días';
  if (d.inHours >= 1) return 'en ${d.inHours} h ${d.inMinutes % 60} min';
  if (d.inMinutes >= 1) return 'en ${d.inMinutes} min';
  return 'ahora';
}

/// Días naturales que faltan hasta [fecha] (0 = hoy; negativo = ya pasó).
int diasHasta(DateTime fecha, [DateTime? ahora]) {
  final h = ahora ?? DateTime.now();
  return (DateTime(fecha.year, fecha.month, fecha.day).difference(DateTime(h.year, h.month, h.day)).inHours / 24).round();
}

/// Valoración de 1 a 5 estrellas (0 = sin valorar). Sin [onChanged] es de solo lectura.
class Estrellas extends StatelessWidget {
  const Estrellas({super.key, required this.valor, this.onChanged, this.tamano = 28});
  final int valor;
  final ValueChanged<int>? onChanged;
  final double tamano;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            onTap: onChanged == null ? null : () => onChanged!(i == valor ? 0 : i),
            child: Padding(
              padding: EdgeInsets.all(onChanged == null ? 0 : 4),
              child: Icon(i <= valor ? Icons.star : Icons.star_border, size: tamano, color: i <= valor ? context.colores.dorado : context.colores.textoClaro),
            ),
          ),
      ]);
}

/// Fila de navegación (.tema-card de la web): título serif y descripción en
/// cursiva, con la flecha a la derecha.
class FilaEnlace extends StatelessWidget {
  const FilaEnlace({super.key, required this.icono, required this.titulo, this.subtitulo, required this.onTap, this.final_});
  final IconData icono;
  final String titulo;
  final String? subtitulo;
  final VoidCallback onTap;
  final Widget? final_;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Tarjeta(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          onTap: onTap,
          child: Row(children: [
            Icon(icono, color: context.esquema.primary, size: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(titulo, style: context.textos.titleMedium),
                if (subtitulo != null) Text(subtitulo!, style: TextStyle(fontFamily: Fuentes.sans, fontSize: 13.5, height: 1.35, color: context.colores.textoSuave)),
              ]),
            ),
            final_ ?? Icon(Icons.chevron_right, color: context.colores.textoClaro),
          ]),
        ),
      );
}

/// Lista de una página. En el móvil es una lista normal. En pantallas anchas
/// (ordenador, tableta en horizontal) ocupa todo el ancho: las secciones (cada
/// [TituloSeccion] empieza una; lo anterior al primero es otra) se reparten en
/// dos columnas manteniendo el orden, y si la página tiene una sola sección se
/// centra con un ancho cómodo de lectura.
class ListaAdaptable extends StatelessWidget {
  const ListaAdaptable({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 32)});
  final List<Widget> children;
  final EdgeInsets padding;

  static const anchoDosColumnas = 900.0;
  static const anchoLectura = 960.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final ancho = c.maxWidth;
      // Siempre desplazable, aunque sea corta: así deslizar hacia abajo sincroniza.
      const fisica = AlwaysScrollableScrollPhysics();
      if (ancho < anchoDosColumnas) return ListView(padding: padding, physics: fisica, children: children);
      final grupos = <List<Widget>>[];
      for (final w in children) {
        if (w is TituloSeccion || grupos.isEmpty) {
          grupos.add([w]);
        } else {
          grupos.last.add(w);
        }
      }
      if (grupos.length < 2) {
        final lado = ((ancho - anchoLectura) / 2).clamp(padding.left, double.infinity);
        return ListView(padding: padding.copyWith(left: lado, right: lado), physics: fisica, children: children);
      }
      // Corte que deja las dos columnas lo más parejas posible (por número de piezas).
      final pesos = [for (final g in grupos) g.length + 1];
      final total = pesos.fold<int>(0, (a, b) => a + b);
      var mejor = 1, diferencia = total, acumulado = 0;
      for (var i = 1; i < grupos.length; i++) {
        acumulado += pesos[i - 1];
        final d = (total - 2 * acumulado).abs();
        if (d < diferencia) {
          diferencia = d;
          mejor = i;
        }
      }
      Widget columna(Iterable<List<Widget>> gs) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final g in gs) ...g]);
      final lado = ((ancho - 2000) / 2).clamp(padding.left + 8, double.infinity);
      return ListView(
        padding: padding.copyWith(left: lado, right: lado),
        physics: fisica,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: columna(grupos.take(mejor))),
            const SizedBox(width: 28),
            Expanded(child: columna(grupos.skip(mejor))),
          ]),
        ],
      );
    });
  }
}

/// Cambia entre modo claro y oscuro. Va en la cabecera de todas las pantallas.
class BotonTema extends ConsumerWidget {
  const BotonTema({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final oscuro = context.temaOscuro;
    return IconButton(
      tooltip: oscuro ? 'Modo claro' : 'Modo oscuro',
      icon: IconoTema(oscuro: oscuro),
      onPressed: () => ref.read(ajustesProvider.notifier).actualizar((a) => a.copyWith(temaOscuro: !oscuro)),
    );
  }
}

/// Luna (en claro: pasar a oscuro) o sol (en oscuro: pasar a claro), de trazo
/// fino como el botón de la web (search-ui.js); gira un poco al cambiar.
class IconoTema extends StatelessWidget {
  const IconoTema({super.key, required this.oscuro, this.tamano = 24});
  final bool oscuro;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final color = IconTheme.of(context).color ?? context.esquema.onSurface;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
      transitionBuilder: (hijo, a) => RotationTransition(
        turns: Tween(begin: -0.125, end: 0.0).animate(a),
        child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: hijo)),
      ),
      child: CustomPaint(
        key: ValueKey(oscuro),
        size: Size.square(tamano),
        painter: _PintorTema(sol: oscuro, color: color),
      ),
    );
  }
}

class _PintorTema extends CustomPainter {
  _PintorTema({required this.sol, required this.color});
  final bool sol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final trazo = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (sol) {
      canvas.drawCircle(const Offset(12, 12), 4, trazo);
      const rayos = [
        (Offset(12, 2.5), Offset(12, 4.5)), (Offset(12, 19.5), Offset(12, 21.5)),
        (Offset(2.5, 12), Offset(4.5, 12)), (Offset(19.5, 12), Offset(21.5, 12)),
        (Offset(5.3, 5.3), Offset(6.7, 6.7)), (Offset(17.3, 17.3), Offset(18.7, 18.7)),
        (Offset(5.3, 18.7), Offset(6.7, 17.3)), (Offset(17.3, 6.7), Offset(18.7, 5.3)),
      ];
      for (final (a, b) in rayos) {
        canvas.drawLine(a, b, trazo);
      }
    } else {
      // Luna creciente: el mismo trazado que el SVG de la web.
      final luna = Path()
        ..moveTo(20, 14.5)
        ..arcToPoint(const Offset(9.5, 4), radius: const Radius.circular(8))
        ..arcToPoint(const Offset(20, 14.5), radius: const Radius.circular(8), largeArc: true, clockwise: false)
        ..close();
      canvas.drawPath(luna, trazo);
    }
  }

  @override
  bool shouldRepaint(_PintorTema old) => old.sol != sol || old.color != color;
}

/// Foto de la cuenta de Google del usuario; si no tiene, su inicial (como hace
/// Google), y sin sesión, un icono. En el navegador, si alguna vez no se pudiera
/// leer la imagen desde el lienzo de Flutter, se pinta como <img>.
class AvatarUsuario extends ConsumerWidget {
  const AvatarUsuario({super.key, this.radio = 20});
  final double radio;

  /// Foto del usuario: la de Google (Firebase la renueva en cada inicio de
  /// sesión) y, si no hay, la de la cuenta (que Firebase guarda la primera vez
  /// y no actualiza sola), pedida con el tamaño justo para que se vea nítida.
  static String? fotoDe(User? u) {
    if (u == null) return null;
    bool valida(String? x) => x != null && x.isNotEmpty;
    final google = u.providerData.where((p) => p.providerId == 'google.com').map((p) => p.photoURL).where(valida).firstOrNull;
    final url = google ?? (valida(u.photoURL) ? u.photoURL : null) ?? u.providerData.map((p) => p.photoURL).where(valida).firstOrNull;
    if (url == null) return null;
    return url.replaceAll(RegExp(r'=s\d+-c$'), '=s256-c');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuario = ref.watch(usuarioActualProvider);
    final url = fotoDe(usuario);
    final nombre = (usuario?.displayName ?? '').trim().isNotEmpty ? usuario!.displayName!.trim() : (usuario?.email ?? '');
    final icono = CircleAvatar(
      radius: radio,
      // Lila claro con la letra morada: se ve igual sobre la cabecera morada que sobre las tarjetas.
      backgroundColor: const Color(0xFFE9DDF3),
      foregroundColor: Paleta.primario,
      child: usuario == null || nombre.isEmpty
          ? Icon(Icons.person_outline, size: radio * 1.2)
          : Text(nombre.characters.first.toUpperCase(), style: TextStyle(fontFamily: Fuentes.sans, fontWeight: FontWeight.w700, fontSize: radio * 1.05, color: Paleta.primario)),
    );
    if (url == null) return icono;
    return ClipOval(
      child: Image.network(
        url,
        width: radio * 2,
        height: radio * 2,
        fit: BoxFit.cover,
        webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
        errorBuilder: (context, error, pila) => icono,
      ),
    );
  }
}

/// Segmentos para elegir el ejercicio de un cante: los que se cantan en la
/// oposición (1.º, 3.º y 4.º en TCEE) y, con [ambos], «3.º y 4.º» (valor 0).
List<ButtonSegment<int>> segmentosEjercicio({bool ambos = false}) {
  final o = Oposiciones.actual;
  return [
    for (final e in o.conCante) ButtonSegment(value: e.numero, label: Text(e.corto), tooltip: e.queSeCanta == null ? null : '${e.queSeCanta![0].toUpperCase()}${e.queSeCanta!.substring(1)}'),
    if (ambos && o.conTemasCantados.length > 1) ButtonSegment(value: 0, label: Text(o.cortoEjercicio(0))),
  ];
}

/// «Al … aceptas las condiciones de uso y la política de privacidad», con los
/// dos enlaces (al iniciar sesión y al darse de alta como preparador).
class AvisoLegal extends StatelessWidget {
  const AvisoLegal(this.prefijo, {super.key, this.conEncargo = false});
  final String prefijo;
  /// Para el alta de preparador: recuerda el encargo de los datos de sus alumnos.
  final bool conEncargo;

  @override
  Widget build(BuildContext context) {
    final estilo = context.textos.labelSmall;
    Widget enlace(String texto, String url) => InkWell(
          onTap: () => abrirUrl(context, url, enApp: true),
          child: Text(texto, style: estilo?.copyWith(color: context.esquema.primary, decoration: TextDecoration.underline)),
        );
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 2, children: [
      Text('$prefijo aceptas las ', style: estilo),
      enlace('condiciones de uso', Urls.condiciones),
      Text(conEncargo ? ' (incluido el encargo de los datos de tus alumnos) y la ' : ' y la ', style: estilo),
      enlace('política de privacidad', Urls.politicaPrivacidad),
      Text('.', style: estilo),
    ]);
  }
}


/// «cada semana», «cada 3 semanas»…
String textoCadaSemanas(int n) => n == 1 ? 'cada semana' : 'cada $n semanas';

/// Elige cada cuántas semanas se repite una clase o un cante (de 1 a [maximo]).
class SelectorCadaSemanas extends StatelessWidget {
  const SelectorCadaSemanas({super.key, required this.valor, required this.onCambio, this.maximo = 12});
  final int valor;
  final ValueChanged<int> onCambio;
  final int maximo;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text('Cada', style: context.textos.bodyMedium),
      IconButton(tooltip: 'Menos semanas', icon: const Icon(Icons.remove_circle_outline), onPressed: valor > 1 ? () => onCambio(valor - 1) : null),
      SizedBox(width: 22, child: Text('$valor', textAlign: TextAlign.center, style: context.textos.titleMedium)),
      IconButton(tooltip: 'Más semanas', icon: const Icon(Icons.add_circle_outline), onPressed: valor < maximo ? () => onCambio(valor + 1) : null),
      Text(valor == 1 ? 'semana' : 'semanas', style: context.textos.bodyMedium),
    ]);
  }
}

/// «1.004» (separador de miles en español), para las cifras de las pestañas.
String cifraEs(int n) => NumberFormat.decimalPattern('es').format(n);
