import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/avisos_breves.dart';
import '../../core/providers.dart';
import '../../core/red_providers.dart';
import '../../data/models/oposicion.dart';
import '../../data/models/plan.dart';
import '../../data/models/red.dart';
import '../../data/repos/red_repo.dart';
import '../../theme/app_theme.dart';
import '../../widgets/comunes.dart';
import 'busquedas_page.dart';
import 'directorio_page.dart';
import 'disponibilidad_widget.dart';
import 'red_widgets.dart';
import '../mas/ayuda_videos.dart';

/// Buscar preparador (el opositor). Dos caminos que se juntan: los
/// preparadores verificados que admiten alumnos, ordenados por lo que
/// encajan con lo que busca, y lo que busca él, publicado sin nombre para que
/// los preparadores a los que les interese le dejen su contacto. Siempre es
/// el opositor quien escribe (por WhatsApp o LinkedIn); el enlace en la app,
/// con el código, lo hacen después, si se entienden.
class BuscarPreparadorPage extends ConsumerWidget {
  const BuscarPreparadorPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuario = ref.watch(usuarioActualProvider);
    final busqueda = ref.watch(miBusquedaProvider);
    final b = busqueda.valueOrNull;
    final conPlazas = ref.watch(preparadoresConPlazasProvider);
    final interesados = b == null ? const AsyncValue<List<Interesado>>.data([]) : ref.watch(interesadosProvider(b.id));
    void ir(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

    Future<void> cerrar({bool encontrado = false}) async {
      if (b == null) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(encontrado ? '¡Enhorabuena!' : '¿Retirar la búsqueda?'),
          content: Text(encontrado
              ? 'Quitamos tu búsqueda para que no les salga a los demás preparadores. Si algún día buscas otro, publicas una nueva en un momento.'
              : 'Dejará de verse en el tablón de los preparadores. Puedes publicar otra cuando quieras.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(encontrado ? 'Quitar la búsqueda' : 'Retirar')),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await ref.read(redRepoProvider).guardarBusqueda(b.copyWith(estado: 'cerrada'));
      } catch (_) {}
      ref.invalidate(miBusquedaProvider);
      ref.invalidate(preparadoresConPlazasProvider);
    }

    return Scaffold(
      appBar: const BarraWeb(title: Text('Buscar preparador'), actions: [BotonVideoAyuda('buscar-preparador')]),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(miBusquedaProvider);
          ref.invalidate(preparadoresConPlazasProvider);
          ref.invalidate(verificadosProvider);
          if (b != null) ref.invalidate(interesadosProvider(b.id));
        },
        child: ListaAdaptable(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
          children: [
            Text('Aquí no hay intermediarios: ves quién admite alumnos, miras su LinkedIn y le escribes tú. Y si cuentas lo que buscas, los preparadores a los que les interese te dejan su contacto. Nadie te escribe a ti sin que lo pidas.', style: context.textos.bodySmall),
            if (usuario == null) ...[
              const SizedBox(height: 10),
              Tarjeta(child: Text('Inicia sesión con Google (Más → Cuenta) para ver quién admite alumnos y publicar lo que buscas.', style: context.textos.bodySmall)),
            ],
            // ------------------------------------------------ Lo que busco
            const TituloSeccion('Lo que buscas'),
            if (b == null)
              Tarjeta(
                color: context.colores.primarioPalido,
                onTap: usuario == null ? null : () => ir(const BusquedaFormPage()),
                child: Row(children: [
                  Icon(Icons.person_search_outlined, color: context.esquema.primary, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Cuenta lo que buscas', style: context.textos.titleMedium),
                      Text('Ejercicio, online o presencial, cuándo puedes y cuándo quieres empezar (aunque sea dentro de unos meses). Sin tu nombre ni tu teléfono.', style: context.textos.bodySmall),
                    ]),
                  ),
                  const Icon(Icons.chevron_right),
                ]),
              )
            else ...[
              Tarjeta(
                color: context.colores.primarioPalido,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(b.descripcion, style: context.textos.titleSmall)),
                    b.caducada() ? Etiqueta('Caducada', color: context.colores.textoClaro) : const Etiqueta('Publicada', color: Paleta.acierto),
                  ]),
                  // Hasta cuándo la ven los preparadores (2 semanas desde que se publica o se renueva).
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      b.caducada() ? 'Caducó el ${diaDeMes(b.caduca)}: los preparadores ya no la ven.' : 'La ven los preparadores hasta el ${diaDeMes(b.caduca)}.',
                      style: context.textos.labelSmall?.copyWith(color: b.caducada() ? context.esquema.error : null),
                    ),
                  ),
                  if (b.disponibilidad.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: TextoDisponibilidad(b.disponibilidad)),
                  if (b.nota.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(b.nota, style: context.textos.bodySmall)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        try {
                          await ref.read(redRepoProvider).guardarBusqueda(b.copyWith());
                        } catch (_) {}
                        ref.invalidate(miBusquedaProvider);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).mostrar(SnackBar(content: Text('Renovada: la ven los preparadores hasta el ${diaDeMes(DateTime.now().add(Busqueda.vigencia))}.')));
                        }
                      },
                      icon: const Icon(Icons.update, size: 18),
                      label: Text(b.caducada() ? 'Volver a publicarla' : 'Renovar 2 semanas'),
                    ),
                    OutlinedButton.icon(onPressed: () => ir(BusquedaFormPage(busqueda: b)), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Cambiar')),
                    TextButton.icon(onPressed: () => cerrar(encontrado: true), icon: const Icon(Icons.check_circle_outline, size: 18), label: const Text('Ya tengo preparador')),
                    TextButton(onPressed: cerrar, child: const Text('Retirar')),
                  ]),
                ]),
              ),
              const SizedBox(height: 10),
              ...switch (interesados) {
                AsyncData(:final value) => value.isEmpty
                    ? [Text('Cuando a un preparador le interese, aparecerá aquí con su contacto y te llegará un aviso.', style: context.textos.labelSmall)]
                    : [
                        Subtitulo('Les interesa prepararte (${value.length})'),
                        for (final i in value) _TarjetaInteresado(interesado: i, busqueda: b),
                      ],
                _ => [const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))],
              },
            ],
            // ------------------------------------------- Con plazas libres
            const TituloSeccion('Preparadores que admiten alumnos'),
            ...switch (conPlazas) {
              AsyncData(:final value) => value.isEmpty
                  ? [Text('Ningún preparador verificado ha dicho que admita alumnos nuevos por ahora. Puedes mirar el directorio completo y escribirles igualmente.', style: context.textos.bodySmall)]
                  : [
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(b == null ? 'Cuenta lo que buscas y se ordenarán por lo que encajan contigo.' : '«Encaja» mira solo el ejercicio, online o presencial y los horarios; no es una valoración de nadie.', style: context.textos.labelSmall)),
                      for (final (v, p, c) in value) _TarjetaConPlazas(v: v, plazas: p, compat: c),
                    ],
              AsyncError() => [Text('No se ha podido cargar. Desliza hacia abajo para reintentarlo.', style: context.textos.bodySmall)],
              _ => [const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()))],
            },
            const SizedBox(height: 8),
            FilaEnlace(icono: Icons.badge_outlined, titulo: 'Todos los preparadores verificados', subtitulo: 'Quiénes son, qué ejercicios preparan y su LinkedIn', onTap: () => ir(const DirectorioPage())),
            const SizedBox(height: 6),
            Text('Cuando os hayáis puesto de acuerdo, el preparador te da su código de seis caracteres y lo escribes en Mi preparador: desde entonces ve tus temas y tus cantes y te programa las clases.', style: context.textos.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _TarjetaConPlazas extends StatelessWidget {
  const _TarjetaConPlazas({required this.v, required this.plazas, required this.compat});
  final PreparadorVerificado v;
  final Plazas plazas;
  final int compat;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tarjeta(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.nombre, style: context.textos.titleMedium),
                if (v.ejercicios.isNotEmpty) Text('Prepara el ${v.descripcionEjercicios} ejercicio', style: context.textos.labelSmall),
                if (v.descripcionModalidad.isNotEmpty) Text(v.descripcionModalidad, style: context.textos.labelSmall),
                Text(plazas.desde == null ? 'Admite alumnos ya' : 'Admite alumnos desde ${_mes(plazas.desde!)}', style: context.textos.labelMedium?.copyWith(color: Paleta.acierto)),
                if (plazas.disponibilidad.isNotEmpty) TextoDisponibilidad(plazas.disponibilidad),
                if (plazas.mensaje.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(plazas.mensaje, style: context.textos.bodySmall)),
              ]),
            ),
            if (compat >= 0) Padding(padding: const EdgeInsets.only(left: 8), child: Compatibilidad(compat)),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (plazas.telefono.isNotEmpty) BotonWhatsApp(telefono: plazas.telefono, texto: 'Escribirle', mensaje: 'Hola, ${v.nombre}. He visto en la app Oposición ${Oposiciones.actual.siglas} que admites alumnos y me interesaría hablar contigo.'),
            if (v.linkedin.isNotEmpty) BotonLinkedin(url: v.linkedin),
            if (plazas.telefono.isEmpty && v.linkedin.isEmpty) Text('Sin contacto publicado: pídeselo a otro preparador o búscale en la red.', style: context.textos.labelSmall),
          ]),
        ]),
      ),
    );
  }
}

class _TarjetaInteresado extends ConsumerWidget {
  const _TarjetaInteresado({required this.interesado, required this.busqueda});
  final Interesado interesado;
  final Busqueda busqueda;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = interesado;
    final v = (ref.watch(verificadosProvider).valueOrNull ?? const <PreparadorVerificado>[]).where((x) => x.uid == i.uid).firstOrNull;
    final linkedin = i.linkedin.isNotEmpty ? i.linkedin : (v?.linkedin ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tarjeta(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PuntoPersona(i.uid, tamano: 12),
            const SizedBox(width: 10),
            Expanded(child: Text(i.nombre.isEmpty ? 'Un preparador' : i.nombre, style: context.textos.titleMedium)),
            if (v != null) Compatibilidad(compatibilidad(busqueda, v)),
          ]),
          if (v != null && v.ejercicios.isNotEmpty) Text('Prepara el ${v.descripcionEjercicios} ejercicio${v.descripcionModalidad.isEmpty ? '' : ' · ${v.descripcionModalidad}'}', style: context.textos.labelSmall),
          if (i.mensaje.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('«${i.mensaje}»', style: context.textos.bodySmall)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (i.telefono.isNotEmpty) BotonWhatsApp(telefono: i.telefono, texto: 'Escribirle', mensaje: 'Hola, ${i.nombre}. Soy el opositor de la búsqueda de la app Oposición ${Oposiciones.actual.siglas} que te ha interesado.'),
            if (linkedin.isNotEmpty) BotonLinkedin(url: linkedin),
            TextButton(
              onPressed: () async {
                try {
                  await ref.read(redRepoProvider).retirarInteres(busqueda.id);
                } catch (_) {}
                ref.invalidate(interesadosProvider(busqueda.id));
              },
              child: const Text('Quitar'),
            ),
          ]),
        ]),
      ),
    );
  }
}

String _mes(DateTime d) => const ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'][d.month - 1] + (d.year != DateTime.now().year ? ' de ${d.year}' : '');

/// Lo que busca el opositor: se publica sin nombre ni teléfono.
class BusquedaFormPage extends ConsumerStatefulWidget {
  const BusquedaFormPage({super.key, this.busqueda});
  final Busqueda? busqueda;
  @override
  ConsumerState<BusquedaFormPage> createState() => _BusquedaFormPageState();
}

class _BusquedaFormPageState extends ConsumerState<BusquedaFormPage> {
  late final Set<int> _ejercicios = {...widget.busqueda?.ejercicios ?? [Oposiciones.actual.primerConTemas]};
  // Online y presencial se marcan por separado (las dos = me da igual, salvo que prefiera presencial).
  late bool _online = widget.busqueda == null || widget.busqueda!.modalidad != Modalidad.presencial || widget.busqueda!.aceptaOnline;
  late bool _presencial = widget.busqueda != null && widget.busqueda!.modalidad != Modalidad.online;
  late bool _prefiereVerse = widget.busqueda?.aceptaOnline ?? false;
  late final _ciudad = TextEditingController(text: widget.busqueda?.ciudad ?? '');
  late String _vuelta = widget.busqueda?.perfil.vuelta ?? '';
  late final Set<int> _aprobados = {...widget.busqueda?.perfil.aprobados ?? const []};
  late int? _convocatorias = widget.busqueda?.perfil.convocatorias;
  late String _formacion = widget.busqueda?.perfil.formacion ?? '';
  late String _dedicacion = widget.busqueda?.perfil.dedicacion ?? '';
  late bool? _preparadorAntes = widget.busqueda?.perfil.preparadorAntes;

  Modalidad get _modalidad => _online && _presencial ? (_prefiereVerse ? Modalidad.presencial : Modalidad.sinIndicar) : _presencial ? Modalidad.presencial : Modalidad.online;

  static const _ejemplosNota = [
    'Me cuesta la teoría microeconómica y quiero un preparador que se encuentre cómodo con esos temas.',
    'Llevo bien la parte A, pero la parte B se me hace cuesta arriba: busco a alguien fuerte en economía internacional.',
    'Vengo de Derecho y la parte más matemática se me atraganta: me vendría bien alguien que la explique con calma.',
  ];
  late Set<String> _disponibilidad = {...widget.busqueda?.disponibilidad ?? const []};
  late int _clases = widget.busqueda?.clasesPorSemana ?? 1;
  late DateTime? _desde = widget.busqueda?.desde;
  late final _nota = TextEditingController(text: widget.busqueda?.nota ?? '');
  bool _guardando = false;

  @override
  void dispose() {
    _ciudad.dispose();
    _nota.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    if (_ejercicios.isEmpty) {
      messenger.mostrar(const SnackBar(content: Text('Elige al menos un ejercicio.')));
      return;
    }
    if (!_online && !_presencial) {
      messenger.mostrar(const SnackBar(content: Text('Marca online, presencial o las dos.')));
      return;
    }
    final red = ref.read(redRepoProvider);
    final temas = ref.read(ajustesProvider).temasEstudiados.length;
    final b = (widget.busqueda ?? Busqueda(id: 'bq_${nuevoId()}', alumno: red.uid ?? '', creada: DateTime.now())).copyWith(
      ejercicios: _ejercicios.toList()..sort(),
      modalidad: _modalidad,
      aceptaOnline: _online && _presencial && _prefiereVerse,
      ciudad: _presencial ? ciudadBonita(_ciudad.text) : '',
      disponibilidad: _disponibilidad.toList()..sort(),
      clasesPorSemana: _clases,
      temas: temas,
      desde: _desde,
      cuantoAntes: _desde == null,
      nota: _nota.text.trim(),
      estado: 'abierta',
      perfil: PerfilBusqueda(vuelta: _vuelta, aprobados: _aprobados.toList()..sort(), convocatorias: _convocatorias, formacion: _formacion, dedicacion: _dedicacion, preparadorAntes: _preparadorAntes),
    );
    setState(() => _guardando = true);
    try {
      await red.guardarBusqueda(b);
      ref.invalidate(miBusquedaProvider);
      ref.invalidate(preparadoresConPlazasProvider);
      messenger.mostrar(const SnackBar(content: Text('Publicada. Los preparadores a los que les interese te dejarán su contacto aquí.')));
      nav.pop();
    } on ErrorRed catch (e) {
      messenger.mostrar(SnackBar(content: Text(e.mensaje)));
    } catch (e) {
      messenger.mostrar(SnackBar(content: Text('No se pudo publicar: $e')));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Widget _grupo(String titulo, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo, style: context.textos.labelMedium),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: chips),
        ]),
      );

  /// La tarjeta tal como la ven los preparadores en su tablón.
  Widget _vistaPrevia(BuildContext context) {
    final perfil = PerfilBusqueda(vuelta: _vuelta, aprobados: _aprobados.toList()..sort(), convocatorias: _convocatorias, formacion: _formacion, dedicacion: _dedicacion, preparadorAntes: _preparadorAntes);
    final b = Busqueda(
      id: '', alumno: '', ejercicios: _ejercicios.toList()..sort(), modalidad: _modalidad, aceptaOnline: _online && _presencial && _prefiereVerse,
      ciudad: _presencial ? ciudadBonita(_ciudad.text) : '', clasesPorSemana: _clases, desde: _desde, nota: _nota.text.trim(), perfil: perfil,
      temas: ref.read(ajustesProvider).temasEstudiados.length,
    );
    return Tarjeta(child: ResumenBusqueda(busqueda: b));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BarraWeb(
        title: const Text('Lo que buscas'),
        actions: [TextButton(onPressed: _guardando ? null : _guardar, child: const Text('Publicar'))],
      ),
      body: ListaAdaptable(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          Text('Lo verán los preparadores verificados de ${Oposiciones.actual.siglas}, sin tu nombre ni tu teléfono. Los que tengan hueco y les encaje te dejarán su contacto, y decides tú a quién escribes.', style: context.textos.bodySmall),
          const TituloSeccion('Preséntate (opcional)'),
          Text('La leen todos los preparadores verificados antes de decidir si te escriben, sin tu nombre ni tu teléfono. Rellena solo lo que quieras.', style: context.textos.labelSmall),
          const SizedBox(height: 10),
          _grupo('Vuelta', [
            for (final e in PerfilBusqueda.vueltas.entries) ChoiceChip(label: Text(e.value), selected: _vuelta == e.key, onSelected: (v) => setState(() => _vuelta = v ? e.key : '')),
          ]),
          _grupo('Ejercicios aprobados en otras convocatorias', [
            for (final e in Oposiciones.actual.ejercicios.map((x) => x.numero)) FilterChip(label: Text('$e.º'), selected: _aprobados.contains(e), onSelected: (v) => setState(() => v ? _aprobados.add(e) : _aprobados.remove(e))),
          ]),
          _grupo('Convocatorias a las que te has presentado', [
            for (final (n, t) in const [(0, 'Ninguna'), (1, '1'), (2, '2'), (3, '3 o más')]) ChoiceChip(label: Text(t), selected: _convocatorias == n, onSelected: (v) => setState(() => _convocatorias = v ? n : null)),
          ]),
          _grupo('Formación', [
            for (final e in PerfilBusqueda.formaciones.entries) ChoiceChip(label: Text(e.value), selected: _formacion == e.key, onSelected: (v) => setState(() => _formacion = v ? e.key : '')),
          ]),
          _grupo('Dedicación', [
            for (final e in PerfilBusqueda.dedicaciones.entries) ChoiceChip(label: Text(e.value), selected: _dedicacion == e.key, onSelected: (v) => setState(() => _dedicacion = v ? e.key : '')),
          ]),
          _grupo('¿Has tenido preparador antes?', [
            for (final (b, t) in const [(true, 'Sí'), (false, 'No')]) ChoiceChip(label: Text(t), selected: _preparadorAntes == b, onSelected: (v) => setState(() => _preparadorAntes = v ? b : null)),
          ]),
          const SizedBox(height: 6),
          Text('Cuéntales algo más', style: context.textos.labelMedium),
          const SizedBox(height: 6),
          TextField(controller: _nota, minLines: 2, maxLines: 5, maxLength: 1000, textCapitalization: TextCapitalization.sentences, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Qué temas te cuestan, qué buscas en un preparador, cuándo te viene mejor…')),
          Text('Ideas (tócalas para añadirlas y cámbialas a tu gusto):', style: context.textos.labelSmall),
          const SizedBox(height: 4),
          for (final e in _ejemplosNota)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: ActionChip(
                label: Text(e, style: context.textos.labelSmall, maxLines: 3),
                onPressed: () => setState(() {
                  final t = _nota.text.trim();
                  _nota.text = t.isEmpty ? e : '$t $e';
                  _nota.selection = TextSelection.collapsed(offset: _nota.text.length);
                }),
              ),
            ),
          const TituloSeccion('Qué ejercicio'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in ejerciciosPreparables)
              FilterChip(label: Text(etiquetaEjercicioCante(e)), selected: _ejercicios.contains(e), onSelected: (v) => setState(() => v ? _ejercicios.add(e) : _ejercicios.remove(e))),
          ]),
          const TituloSeccion('¿Cómo puedes dar clase?'),
          Text('Marca todo lo que te valga: cuanto más abierto, más preparadores encajan contigo.', style: context.textos.labelSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilterChip(label: const Text('Online'), selected: _online, onSelected: (v) => setState(() => _online = v)),
            FilterChip(label: const Text('Presencial'), selected: _presencial, onSelected: (v) => setState(() => _presencial = v)),
          ]),
          if (_presencial) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _ciudad,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Ciudad para las clases presenciales',
                hintText: 'Madrid',
                counterText: '',
                suffixIcon: esMadrid(_ciudad.text) ? null : TextButton(onPressed: () => setState(() => _ciudad.text = 'Madrid'), child: const Text('Madrid')),
              ),
            ),
            if (_online)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _prefiereVerse,
                onChanged: (v) => setState(() => _prefiereVerse = v),
                title: Text('Prefiero presencial, pero acepto online', style: context.textos.bodyMedium),
                subtitle: Text('Los preparadores presenciales de tu ciudad te verán primero; los online, también.', style: context.textos.labelSmall),
              ),
            if (!_online) ...[
              const SizedBox(height: 8),
              Aviso(
                tipo: esMadrid(_ciudad.text) ? TipoAviso.info : TipoAviso.aviso,
                titulo: esMadrid(_ciudad.text) ? 'Añade online y tendrás más donde elegir' : 'Fuera de Madrid es muy difícil encontrar preparador presencial',
                texto: esMadrid(_ciudad.text)
                    ? 'En Madrid hay preparación presencial, pero si marcas también online, encajarás con bastantes más preparadores. Puedes decir que prefieres presencial.'
                    : 'Casi toda la preparación presencial está en Madrid. Si marcas también online (puedes decir que prefieres presencial), tendrás muchas más opciones de encontrar preparador.',
                accion: TextButton(onPressed: () => setState(() => _online = true), child: const Text('Añadir online')),
              ),
            ],
          ],
          const TituloSeccion('Cuándo puedes'),
          Text('Marca los tramos de la semana en los que podrías dar clase. Sirve para ordenar a los preparadores por lo que encajan contigo.', style: context.textos.labelSmall),
          const SizedBox(height: 8),
          SelectorDisponibilidad(claves: _disponibilidad, onCambio: (v) => setState(() => _disponibilidad = v)),
          const TituloSeccion('Ritmo'),
          Row(children: [
            Text('Clases por semana:', style: context.textos.labelMedium),
            const SizedBox(width: 10),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2')), ButtonSegment(value: 3, label: Text('3 o más'))],
              selected: {_clases.clamp(1, 3)},
              onSelectionChanged: (s) => setState(() => _clases = s.first),
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
            ),
          ]),
          const TituloSeccion('Desde cuándo'),
          Tarjeta(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.event_outlined),
              title: Text(_desde == null ? 'Cuanto antes' : 'Desde ${_mes(_desde!)}', style: context.textos.titleSmall),
              subtitle: Text('Si piensas empezar dentro de unos meses, dilo: así encajas con quien tenga hueco entonces.', style: context.textos.labelSmall),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final r = await elegirMesInicio(context, actual: _desde);
                if (r != null) setState(() => _desde = r.$1);
              },
            ),
          ),
          const TituloSeccion('Así te verán los preparadores'),
          _vistaPrevia(context),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _guardando ? null : _guardar, icon: const Icon(Icons.campaign_outlined), label: Text(widget.busqueda == null ? 'Publicar' : 'Guardar')),
        ],
      ),
    );
  }
}
