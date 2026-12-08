import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/vistos.dart';
import '../models/coordinacion.dart';
import '../models/oposicion.dart';
import '../models/plan.dart';
import '../models/preparador.dart';
import '../models/red.dart';
import '../models/temas_clase.dart';
import 'usuario_repo.dart';

/// Aviso de la red (sustitución nueva, cogida, reserva…) para notificar una vez.
class AvisoRed {
  const AvisoRed({required this.id, required this.titulo, required this.texto, this.ruta});
  /// Identificador estable: el mismo aviso no se repite (ver [RedRepo.avisosNuevos]).
  final String id;
  final String titulo;
  final String texto;
  /// Pantalla de la app que se abre al tocar el aviso (`/cantes?cante=…`,
  /// `/clase?id=…`, `/tablon`, `/semana`, `/mas/preparador`…).
  final String? ruta;
}

/// Resultado de comprobar si el usuario es administrador.
///  - [si]: existe admins/{uid}.
///  - [no]: no existe ese documento (o se creó con otro identificador).
///  - [sinPermiso]: el servidor no deja leerlo: faltan por publicar las reglas.
///  - [sinRed]: no se pudo comprobar.
enum DiagnosticoAdmin { si, no, sinPermiso, sinRed }

/// Error con un mensaje para el usuario.
class ErrorRed implements Exception {
  const ErrorRed(this.mensaje);
  final String mensaje;
  @override
  String toString() => mensaje;
}

/// Explicación corta de un error de la red para el usuario.
String textoError(Object e) {
  if (e is ErrorRed) return e.mensaje;
  if (e is FirebaseException) {
    return switch (e.code) {
      'permission-denied' => 'sin permiso; comprueba que has iniciado sesión',
      'unavailable' || 'deadline-exceeded' => 'sin conexión',
      'unauthenticated' => 'la sesión ha caducado; vuelve a iniciarla',
      _ => e.code,
    };
  }
  if (e is TimeoutException) return 'sin conexión';
  return 'error inesperado';
}

/// Red de preparadores en Firestore (modelos en data/models/red.dart y reglas
/// en firestore.rules). Sin sesión no hace nada: todo necesita cuenta.
class RedRepo {
  RedRepo({FirebaseFirestore? firestore, FirebaseAuth? auth, this.oposicion = Oposiciones.tcee})
      : _db = firestore,
        _auth = auth;

  /// La red es de una oposición: sus verificados, administradores y peticiones.
  final Oposicion oposicion;
  final FirebaseFirestore? _db;
  final FirebaseAuth? _auth;

  String? get uid => _auth?.currentUser?.uid;
  bool get conSesion => uid != null && _db != null;
  String get _miNombre => _auth?.currentUser?.displayName ?? '';

  CollectionReference<Map<String, dynamic>> get _verificados => oposicion.red(_db!, 'preparadoresVerificados');
  CollectionReference<Map<String, dynamic>> get _solicitudes => oposicion.red(_db!, 'solicitudesPreparador');
  CollectionReference<Map<String, dynamic>> get _sustituciones => oposicion.red(_db!, 'sustituciones');
  CollectionReference<Map<String, dynamic>> get _reservas => oposicion.red(_db!, 'reservas');
  CollectionReference<Map<String, dynamic>> get _materiales => oposicion.red(_db!, 'materiales');
  CollectionReference<Map<String, dynamic>> get _busquedas => oposicion.red(_db!, 'busquedas');
  CollectionReference<Map<String, dynamic>> get _plazas => oposicion.red(_db!, 'plazas');

  // -------------------------------------------------------------- Verificación

  /// El usuario es administrador de la red de esta oposición (documento
  /// admins/{uid} —en DCE, oposiciones/dce/admins/{uid}—, creado en la consola)
  /// o administrador general (admins/{uid} de la raíz con `general: true`).
  Future<bool> esAdmin() async => await diagnosticoAdmin() == DiagnosticoAdmin.si;

  /// Si es administrador de [otra] oposición (para dejarle verla antes de que
  /// se lance).
  Future<bool> esAdminEn(Oposicion otra) async =>
      await RedRepo(firestore: _db, auth: _auth, oposicion: otra).diagnosticoAdmin() == DiagnosticoAdmin.si;

  /// Su documento de administrador en [admins] (llamado como su uid o como su
  /// correo de Google), o null.
  Future<DocumentSnapshot<Map<String, dynamic>>?> _docAdmin(CollectionReference<Map<String, dynamic>> admins) async {
    final porUid = await admins.doc(uid).get(const GetOptions(source: Source.server));
    if (porUid.exists) return porUid;
    final correo = _auth!.currentUser?.email?.trim().toLowerCase();
    if (correo == null || correo.isEmpty) return null;
    final porCorreo = await admins.doc(correo).get(const GetOptions(source: Source.server));
    return porCorreo.exists ? porCorreo : null;
  }

  /// Por qué el usuario es o no es administrador, para explicárselo.
  Future<DiagnosticoAdmin> diagnosticoAdmin() async {
    if (!conSesion) return DiagnosticoAdmin.no;
    try {
      if (await _docAdmin(oposicion.red(_db!, 'admins')) != null) return DiagnosticoAdmin.si;
      // El administrador general lo es de todas las oposiciones.
      if (!oposicion.esPrincipal && (await _docAdmin(_db.collection('admins')))?.data()?['general'] == true) return DiagnosticoAdmin.si;
      return DiagnosticoAdmin.no;
    } on FirebaseException catch (e) {
      return e.code == 'permission-denied' ? DiagnosticoAdmin.sinPermiso : DiagnosticoAdmin.sinRed;
    } catch (_) {
      return DiagnosticoAdmin.sinRed;
    }
  }

  /// Verificación del usuario (null si no está verificado o se la retiraron).
  Future<PreparadorVerificado?> miVerificacion() async {
    final v = await miFicha();
    return v != null && v.activo ? v : null;
  }

  /// Su ficha de verificado, también si se la retiraron (activo = false).
  Future<PreparadorVerificado?> miFicha() async {
    if (!conSesion) return null;
    final d = await _verificados.doc(uid).get();
    return d.exists ? PreparadorVerificado.fromJson({...d.data()!, 'uid': d.id}) : null;
  }

  /// Preparadores verificados en activo, por nombre.
  Future<List<PreparadorVerificado>> verificados({bool incluirRetirados = false}) async {
    if (!conSesion) return const [];
    final snap = await _verificados.get();
    return [for (final d in snap.docs) PreparadorVerificado.fromJson({...d.data(), 'uid': d.id})]
        .where((v) => incluirRetirados || v.activo)
        .toList()
      ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  }

  Future<SolicitudPreparador?> miSolicitud() async {
    if (!conSesion) return null;
    final d = await _solicitudes.doc(uid).get();
    return d.exists ? SolicitudPreparador.fromJson({...d.data()!, 'uid': d.id}) : null;
  }

  /// Pide la verificación al administrador y a cualquier verificado o, con
  /// [destinatario], solo a ese preparador (y al administrador). Si ya estuvo
  /// verificado y se la retiraron, la pide solo a la administración. Sin red,
  /// la petición queda en cola y se envía sola al volver la conexión: entonces
  /// devuelve false (true = ya ha llegado).
  Future<bool> solicitar({required String nombre, required List<int> ejercicios, required String presentacion, String linkedin = '', String modalidad = '', String ciudad = '', String? destinatario, String destinatarioNombre = '', Duration espera = const Duration(seconds: 10)}) async {
    if (!conSesion) throw const ErrorRed('Inicia sesión con Google para pedir la verificación.');
    PreparadorVerificado? ficha;
    try {
      ficha = await miFicha();
    } catch (_) {}
    if (ficha != null && ficha.activo) throw const ErrorRed('Ya estás verificado: no hace falta pedirlo otra vez.');
    final ciudadCorta = ciudad.trim();
    final escritura = _solicitudes.doc(uid).set(SolicitudPreparador(
      uid: uid!,
      nombre: _corta(nombre.trim(), 100),
      email: _auth!.currentUser!.email ?? '',
      ejercicios: ejercicios,
      presentacion: _corta(presentacion.trim(), 2000),
      linkedin: enlaceLinkedin(linkedin) ?? '',
      modalidad: const ['online', 'presencial', 'ambas'].contains(modalidad) ? modalidad : '',
      ciudad: _corta(ciudadCorta, 60),
      destinatario: destinatario,
      destinatarioNombre: _corta(destinatarioNombre, 100),
      creada: DateTime.now(),
      reverificacion: ficha != null,
    ).toJson());
    try {
      await escritura.timeout(espera);
      return true;
    } on TimeoutException {
      // Sigue en la cola de Firestore; si luego la rechazara el servidor, se
      // vería al abrir la sección (no aparecería como pendiente).
      unawaited(escritura.catchError((_) {}));
      return false;
    }
  }

  static String _corta(String s, int max) => s.length <= max ? s : s.substring(0, max);

  Future<void> retirarSolicitud() async {
    if (conSesion) await _solicitudes.doc(uid).delete();
  }

  /// Solicitudes pendientes: el administrador las ve todas; un verificado,
  /// las abiertas a cualquiera y las que le piden a él.
  Future<List<SolicitudPreparador>> solicitudesPendientes({bool admin = false}) async {
    if (!conSesion) return const [];
    final docs = admin
        ? (await _solicitudes.get()).docs
        : [...(await _solicitudes.where('paraTodos', isEqualTo: true).get()).docs, ...(await _solicitudes.where('destinatario', isEqualTo: uid).get()).docs];
    final porId = {for (final d in docs) d.id: SolicitudPreparador.fromJson({...d.data(), 'uid': d.id})};
    return porId.values.where((s) => s.uid != uid).toList()..sort((a, b) => (a.creada ?? DateTime(0)).compareTo(b.creada ?? DateTime(0)));
  }

  /// Verifica a quien lo pidió, avalado por el usuario (verificado o administrador).
  Future<void> aprobar(SolicitudPreparador s, {String? avalNombre}) async {
    final v = PreparadorVerificado(uid: s.uid, nombre: s.nombre, ejercicios: s.ejercicios, linkedin: s.linkedin, modalidad: s.modalidad, ciudad: s.ciudad.length > 60 ? s.ciudad.substring(0, 60) : s.ciudad, avaladoPor: uid, avaladoPorNombre: avalNombre ?? _miNombre, desde: DateTime.now());
    final lote = _db!.batch()
      ..set(_verificados.doc(s.uid), v.toJson())
      ..delete(_solicitudes.doc(s.uid));
    await lote.commit();
  }

  Future<void> rechazar(SolicitudPreparador s) => _solicitudes.doc(s.uid).delete();

  /// Solo el administrador: se verifica a sí mismo (primer preparador de la red).
  Future<void> verificarme({required String nombre, List<int>? ejercicios}) =>
      _verificados.doc(uid).set(PreparadorVerificado(uid: uid!, nombre: nombre, ejercicios: ejercicios ?? ejerciciosConCante, avaladoPor: uid, avaladoPorNombre: nombre, desde: DateTime.now()).toJson());

  /// Solo el administrador: retira (o devuelve) la verificación. Con [cascada]
  /// retira también a quienes verificó esa persona.
  Future<int> cambiarActivo(PreparadorVerificado v, {required bool activo, bool cascada = false}) async {
    final afectados = <String>{v.uid};
    if (cascada && !activo) {
      final todos = await verificados(incluirRetirados: true);
      // Toda la cadena de avales que cuelga de él.
      var nuevos = {v.uid};
      while (nuevos.isNotEmpty) {
        nuevos = {for (final x in todos) if (nuevos.contains(x.avaladoPor) && !afectados.contains(x.uid) && x.uid != x.avaladoPor) x.uid};
        afectados.addAll(nuevos);
      }
    }
    final lote = _db!.batch();
    for (final u in afectados) {
      lote.update(_verificados.doc(u), {'activo': activo});
    }
    await lote.commit();
    return afectados.length;
  }

  /// El preparador cambia cómo aparece en la lista (no su verificación).
  Future<void> actualizarMiFicha({String? nombre, List<int>? ejercicios, String? linkedin, String? modalidad, String? ciudad}) => _verificados.doc(uid).update({
        if (nombre != null) 'nombre': nombre,
        if (ejercicios != null) 'ejercicios': ejercicios,
        if (linkedin != null) 'linkedin': linkedin.isEmpty ? '' : (enlaceLinkedin(linkedin) ?? ''),
        if (modalidad != null) 'modalidad': modalidad,
        if (ciudad != null) 'ciudad': ciudad.trim().length > 60 ? ciudad.trim().substring(0, 60) : ciudad.trim(),
      });

  // ------------------------------------------------------------- Sustituciones

  /// El alumno publica la petición con su contacto, que solo verá quien la coja.
  Future<void> publicarSustitucion(Sustitucion s, ContactoRed contacto) async {
    if (!conSesion) throw const ErrorRed('Inicia sesión con Google para buscar sustituto.');
    if (telefonoWhatsApp(contacto.telefono) == null) throw const ErrorRed('Escribe un teléfono válido para que el sustituto pueda escribirte por WhatsApp.');
    final ref = _sustituciones.doc(s.id);
    final lote = _db!.batch()
      ..set(ref, s.toJson())
      ..set(ref.collection('privado').doc('alumno'), contacto.toJson());
    await lote.commit();
  }

  /// La vuelve a enseñar 2 semanas más a los preparadores (o hasta la clase).
  Future<void> renovarSustitucion(Sustitucion s) => _sustituciones.doc(s.id).update({'updatedAt': DateTime.now().toIso8601String()});

  Future<void> cancelarSustitucion(Sustitucion s) => _sustituciones.doc(s.id).update({'estado': EstadoSustitucion.cancelada.name, 'updatedAt': DateTime.now().toIso8601String()});

  /// Peticiones del usuario como alumno (las más recientes primero).
  Future<List<Sustitucion>> misPeticiones() async {
    if (!conSesion) return const [];
    final snap = await _sustituciones.where('alumno', isEqualTo: uid).get();
    return [for (final d in snap.docs) Sustitucion.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => b.fecha.compareTo(a.fecha));
  }

  /// El alumno quita al preparador que le cogió clases sueltas: se borran esas
  /// peticiones, y con ellas el acceso de ese preparador a esas clases (su
  /// cronómetro, su pizarra y los temas). Devuelve cuántas.
  Future<int> olvidarSustituto(String preparador) async {
    if (!conSesion) return 0;
    final suyas = (await misPeticiones()).where((s) => s.cogidaPor == preparador).toList();
    for (final s in suyas) {
      await _sustituciones.doc(s.id).delete();
    }
    return suyas.length;
  }

  /// Tablón del preparador verificado: peticiones abiertas y futuras dirigidas
  /// a todos o a él, salvo las suyas propias.
  Future<List<Sustitucion>> tablon() async {
    if (!conSesion) return const [];
    final todas = await _sustituciones.where('paraTodos', isEqualTo: true).get();
    final mias = await _sustituciones.where('destinatarios', arrayContains: uid).get();
    final porId = {for (final d in [...todas.docs, ...mias.docs]) d.id: Sustitucion.fromJson({...d.data(), 'id': d.id})};
    final ahora = DateTime.now();
    return porId.values.where((s) => s.disponible(ahora) && s.alumno != uid).toList()..sort((a, b) => a.fecha.compareTo(b.fecha));
  }

  /// Sustituciones que ha cogido el usuario.
  Future<List<Sustitucion>> cogidasPorMi() async {
    if (!conSesion) return const [];
    final snap = await _sustituciones.where('cogidaPor', isEqualTo: uid).get();
    return [for (final d in snap.docs) Sustitucion.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => b.fecha.compareTo(a.fecha));
  }

  /// El preparador coge la petición (gana el primero), a una [hora] dentro de
  /// la franja que dio el alumno, y deja su contacto. Devuelve el del alumno.
  Future<ContactoRed> coger(Sustitucion s, ContactoRed yo, {DateTime? hora}) async {
    if (telefonoWhatsApp(yo.telefono) == null) throw const ErrorRed('Escribe un teléfono válido para que el alumno pueda escribirte por WhatsApp.');
    final h = hora ?? s.fecha;
    if (h.isBefore(s.fecha) || h.isAfter(s.hasta ?? s.fecha)) throw const ErrorRed('Elige una hora dentro de la franja que ha dado el alumno.');
    final ref = _sustituciones.doc(s.id);
    await _db!.runTransaction((t) async {
      final d = await t.get(ref);
      final actual = d.exists ? Sustitucion.fromJson({...d.data()!, 'id': d.id}) : null;
      if (actual == null || !actual.abierta) throw const ErrorRed('Otro preparador ya ha cogido este cante o el alumno lo ha retirado.');
      t.update(ref, {'estado': EstadoSustitucion.cogida.name, 'cogidaPor': uid, 'cogidaPorNombre': yo.nombre, 'hora': h.toIso8601String(), 'updatedAt': DateTime.now().toIso8601String()});
    });
    await ref.collection('privado').doc('preparador').set(yo.toJson());
    return (await contacto(s.id, 'alumno'))!;
  }

  /// Contacto del alumno ('alumno') o del sustituto ('preparador').
  Future<ContactoRed?> contacto(String sustitucion, String quien) async {
    final d = await _sustituciones.doc(sustitucion).collection('privado').doc(quien).get();
    return d.exists ? ContactoRed.fromJson(d.data()!) : null;
  }

  // ------------------------------------------------------------ Huecos y reservas

  Future<void> publicarHuecos(HuecosPublicos h) async {
    if (conSesion) await oposicion.red(_db!, 'huecos').doc(uid).set(h.toJson());
  }

  Future<HuecosPublicos?> huecosDe(String preparador) async {
    if (!conSesion) return null;
    final d = await oposicion.red(_db!, 'huecos').doc(preparador).get();
    return d.exists ? HuecosPublicos.fromJson(d.data()!) : null;
  }

  Future<void> pedirReserva(Reserva r) => _reservas.doc(r.id).set(r.toJson());

  Future<List<Reserva>> reservasRecibidas() async {
    if (!conSesion) return const [];
    final snap = await _reservas.where('preparador', isEqualTo: uid).get();
    return [for (final d in snap.docs) Reserva.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => a.fecha.compareTo(b.fecha));
  }

  Future<List<Reserva>> misReservas() async {
    if (!conSesion) return const [];
    final snap = await _reservas.where('alumno', isEqualTo: uid).get();
    return [for (final d in snap.docs) Reserva.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => a.fecha.compareTo(b.fecha));
  }

  Future<void> cambiarReserva(Reserva r, EstadoReserva estado) => _reservas.doc(r.id).update({'estado': estado.name, 'updatedAt': DateTime.now().toIso8601String()});

  // --------------------------------------------------------- Buscar preparador

  /// El opositor publica (o cambia) lo que busca.
  Future<void> guardarBusqueda(Busqueda b) async {
    if (!conSesion) throw const ErrorRed('Inicia sesión con Google para buscar preparador.');
    await _busquedas.doc(b.id).set(b.toJson());
  }

  Future<void> borrarBusqueda(String id) => _busquedas.doc(id).delete();

  /// Las búsquedas del opositor (abiertas y cerradas, la más reciente primero).
  Future<List<Busqueda>> misBusquedas() async {
    if (!conSesion) return const [];
    final snap = await _busquedas.where('alumno', isEqualTo: uid).get();
    return [for (final d in snap.docs) Busqueda.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => (b.creada ?? DateTime(0)).compareTo(a.creada ?? DateTime(0)));
  }

  /// Tablón del preparador verificado: lo que buscan los opositores.
  Future<List<Busqueda>> busquedasAbiertas() async {
    if (!conSesion) return const [];
    final snap = await _busquedas.where('estado', isEqualTo: 'abierta').get();
    final ahora = DateTime.now();
    // Las caducadas (2 semanas sin renovar) ya no salen.
    return [for (final d in snap.docs) Busqueda.fromJson({...d.data(), 'id': d.id})].where((b) => b.alumno != uid && b.vigente(ahora)).toList()..sort((a, b) => (b.creada ?? DateTime(0)).compareTo(a.creada ?? DateTime(0)));
  }

  /// El preparador dice que le interesa una búsqueda y deja su contacto.
  Future<void> interesarme(String busqueda, Interesado yo) => _busquedas.doc(busqueda).collection('interesados').doc(uid).set(yo.toJson());

  Future<void> retirarInteres(String busqueda) => _busquedas.doc(busqueda).collection('interesados').doc(uid).delete();

  /// Búsquedas en las que este preparador ya se ha interesado.
  Future<Set<String>> misIntereses(Iterable<String> busquedas) async {
    if (!conSesion) return const {};
    final out = <String>{};
    for (final b in busquedas) {
      try {
        if ((await _busquedas.doc(b).collection('interesados').doc(uid).get()).exists) out.add(b);
      } catch (_) {}
    }
    return out;
  }

  /// Los preparadores interesados en una búsqueda del opositor.
  Future<List<Interesado>> interesados(String busqueda) async {
    if (!conSesion) return const [];
    final snap = await _busquedas.doc(busqueda).collection('interesados').get();
    return [for (final d in snap.docs) Interesado.fromJson({...d.data(), 'uid': d.id})]..sort((a, b) => (a.creado ?? DateTime(0)).compareTo(b.creado ?? DateTime(0)));
  }

  /// Plazas del preparador (las suyas).
  Future<Plazas?> misPlazas() async {
    if (!conSesion) return null;
    final d = await _plazas.doc(uid).get();
    return d.exists ? Plazas.fromJson(d.data()!) : null;
  }

  Future<void> guardarPlazas(Plazas p) => _plazas.doc(uid).set(p.toJson());

  /// Preparadores que admiten alumnos nuevos (solo lo pueden leer los
  /// opositores: a un preparador verificado las reglas no se lo dejan).
  Future<List<Plazas>> plazasAbiertas() async {
    if (!conSesion) return const [];
    final snap = await _plazas.where('admite', isEqualTo: true).get();
    return [for (final d in snap.docs) Plazas.fromJson(d.data())];
  }

  // --------------------------------------------------------------- Materiales

  /// El preparador comparte (o cambia) un material.
  Future<void> guardarMaterial(MaterialCompartido m) async {
    if (!conSesion) throw const ErrorRed('Inicia sesión con Google para compartir materiales.');
    await _materiales.doc(m.id).set(m.toJson());
  }

  Future<void> borrarMaterial(String id) => _materiales.doc(id).delete();

  /// Los materiales que ha compartido el preparador (los más recientes primero).
  Future<List<MaterialCompartido>> misMateriales() async {
    if (!conSesion) return const [];
    final snap = await _materiales.where('preparador', isEqualTo: uid).get();
    return [for (final d in snap.docs) MaterialCompartido.fromJson({...d.data(), 'id': d.id})]..sort((a, b) => (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)));
  }

  /// Los materiales de [preparador] que van al alumno: los de todos sus
  /// alumnos y los dirigidos a él (dos consultas, que son las que las reglas
  /// dejan hacer).
  Future<List<MaterialCompartido>> materialesDe(String preparador) async {
    if (!conSesion) return const [];
    final todos = await _materiales.where('preparador', isEqualTo: preparador).where('paraTodos', isEqualTo: true).get();
    final mios = await _materiales.where('preparador', isEqualTo: preparador).where('alumnos', arrayContains: uid).get();
    final porId = {for (final d in [...todos.docs, ...mios.docs]) d.id: MaterialCompartido.fromJson({...d.data(), 'id': d.id})};
    return porId.values.toList()..sort((a, b) => (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)));
  }

  /// Los materiales de todos los preparadores con los que el alumno ha
  /// enlazado. Sin [preparadores] los lee de la nube (la tarea en segundo
  /// plano no tiene la lista local).
  Future<List<MaterialCompartido>> materialesParaMi({Iterable<String>? preparadores}) async {
    if (!conSesion) return const [];
    final lista = preparadores?.toList() ?? [for (final d in (await oposicion.raizUsuario(_db!, uid!).collection('preparadores').get()).docs) d.id];
    final out = <MaterialCompartido>[];
    for (final p in lista) {
      try {
        out.addAll(await materialesDe(p));
      } catch (_) {}
    }
    return out..sort((a, b) => (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0)));
  }

  // ------------------------------------------------------------------- Avisos

  /// Lo que merece una notificación y aún no se ha notificado ([vistos]).
  /// [preparador]: el usuario es preparador verificado con los avisos de
  /// clases sueltas activados; [reservas], con los de reservas (por defecto,
  /// los mismos). Solo cuenta lo reciente (dos días), para no avisar de golpe
  /// de lo de antes.
  Future<List<AvisoRed>> avisosNuevos({required Set<String> vistos, required bool preparador, bool? reservas, bool admin = false, String Function(DateTime)? cuando}) async {
    if (!conSesion) return const [];
    String f(DateTime d) => cuando?.call(d) ?? '${d.day}/${d.month} a las ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final out = <AvisoRed>[];
    final ahora = DateTime.now();
    try {
      // Solicitudes de verificación: al preparador al que se la piden y, las
      // abiertas, solo al administrador (no a todos los preparadores).
      final verificacion = await miVerificacion();
      final reciente = ahora.subtract(const Duration(days: 2));
      // Al aprobarse su verificación.
      if (verificacion != null && (verificacion.desde?.isAfter(reciente) ?? false)) {
        out.add(AvisoRed(id: 'verif:${oposicion.id}', titulo: 'Ya estás verificado como preparador', texto: 'Ya puedes dar tu código a tus alumnos y coger clases sueltas. Lo tienes en Más → Preparador.', ruta: '/mas/preparador'));
      }
      if (verificacion != null) {
        // Alumnos que acaban de conectar con su código.
        final enlazados = await oposicion.red(_db!, 'preparadores').doc(uid).collection('alumnos').get();
        for (final d in enlazados.docs) {
          final desde = DateTime.tryParse(d.data()['desde'] as String? ?? '');
          if (desde == null || desde.isBefore(reciente)) continue;
          final nombre = (d.data()['nombre'] as String?)?.trim() ?? '';
          if (d.data()['aceptado'] == false) {
            out.add(AvisoRed(id: 'enl-pide:${d.id}', titulo: '${nombre.isEmpty ? 'Un opositor' : nombre} quiere conectar contigo', texto: 'Ha escrito tu código. Acéptalo o recházalo en Más → Preparador.', ruta: '/mas/preparador'));
          } else if (d.data()['aceptadoEn'] == null) {
            out.add(AvisoRed(id: 'enl:${d.id}', titulo: '${nombre.isEmpty ? 'Un alumno' : nombre} se ha conectado contigo', texto: 'Ya ves sus temas y sus cantes en Más → Preparador.', ruta: '/mas/preparador'));
          }
        }
      }
      // Al preparador: lo que pasa con cada alumno enlazado y sus otros
      // preparadores (notas, tablón, preparadores nuevos, respuestas a sus
      // cronogramas y propuestas).
      if (verificacion != null) {
        final perfil = await _miPerfil();
        final alumnos = await oposicion.red(_db!, 'preparadores').doc(uid).collection('alumnos').get();
        for (final d in alumnos.docs.where((d) => d.data()['aceptado'] != false)) {
          out.addAll(await _avisosDeCoordinacion(d.id, (d.data()['nombre'] as String?)?.trim() ?? '', reciente, perfil: perfil, ahora: ahora));
        }
      }
      if (admin || verificacion != null) {
        for (final sol in await solicitudesPendientes(admin: admin)) {
          if (sol.destinatario == uid || (admin && sol.destinatario == null)) {
            out.add(AvisoRed(id: 'sol:${sol.uid}:${sol.creada?.millisecondsSinceEpoch ?? 0}', titulo: '${sol.nombre} pide que le verifiques', texto: 'Como preparador o preparadora. Revísalo en Más → Preparador → Verificar preparadores.', ruta: '/mas/preparador'));
          }
        }
      }
      if (preparador) {
        for (final s in await tablon()) {
          out.add(AvisoRed(id: 'sust:${s.id}', titulo: 'Un alumno pide una clase suelta', texto: '${f(s.fecha)}${s.conFranja ? ' – ${_hm(s.hasta!)}' : ''} · ${s.descripcion}. Toca para verla y cogerla.', ruta: '/tablon'));
        }
      }
      if (reservas ?? preparador) {
        for (final r in (await reservasRecibidas()).where((r) => r.pedida && r.fecha.isAfter(ahora))) {
          out.add(AvisoRed(id: 'res:${r.id}', titulo: 'Reserva de ${r.alumnoNombre.isEmpty ? 'un alumno' : r.alumnoNombre}', texto: 'Quiere clase el ${f(r.fecha)}. Toca para aceptarla o rechazarla.', ruta: '/semana'));
        }
      }
      // Al alumno: preparadores que acaban de aceptar su conexión.
      final misPreparadores = await oposicion.raizUsuario(_db!, uid!).collection('preparadores').get().then((q) => q.docs, onError: (_) => <QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      for (final d in misPreparadores) {
        final suyo = (await oposicion.red(_db, 'preparadores').doc(d.id).collection('alumnos').doc(uid).get()).data();
        final aceptadoEn = DateTime.tryParse(suyo?['aceptadoEn'] as String? ?? '');
        if (suyo?['aceptado'] != true || aceptadoEn == null || aceptadoEn.isBefore(reciente)) continue;
        final nombre = (d.data()['nombre'] as String?)?.trim() ?? '';
        out.add(AvisoRed(id: 'enl-ok:${d.id}', titulo: '${nombre.isEmpty ? 'Tu preparador' : nombre} ha aceptado tu conexión', texto: 'Ya ve tus temas y tus cantes, y puede programarte clases.', ruta: '/mas/mi-preparador'));
      }
      // Al alumno: lo que le escriben sus preparadores en el tablón común.
      try {
        final tablon = await oposicion.raizUsuario(_db, uid!).collection('tablon').where('fecha', isGreaterThan: reciente.toIso8601String()).get();
        for (final d in tablon.docs) {
          final de = d.data()['de'] as String? ?? '';
          if (de == uid) continue;
          final nombre = (d.data()['deNombre'] as String?)?.trim() ?? '';
          out.add(AvisoRed(id: 'tab:$uid:${d.id}', titulo: '${nombre.isEmpty ? 'Tu preparador' : nombre} ha escrito en el tablón', texto: _resumen(d.data()['texto']), ruta: '/mas/mi-preparador'));
        }
      } catch (_) {}
      // Al alumno: cronogramas que le acaba de mandar un preparador.
      final recibidos = await oposicion.raizUsuario(_db, uid!).collection('cronogramasRecibidos').get().then((q) => q.docs, onError: (_) => <QueryDocumentSnapshot<Map<String, dynamic>>>[]);
      for (final d in recibidos) {
        final enviado = DateTime.tryParse(d.data()['enviado'] as String? ?? '');
        if (enviado == null || enviado.isBefore(reciente) || d.data()['respuesta'] != null) continue;
        final nombre = (d.data()['deNombre'] as String?)?.trim() ?? '';
        out.add(AvisoRed(id: 'crono:${d.id}', titulo: '${nombre.isEmpty ? 'Tu preparador' : nombre} te ha mandado un cronograma', texto: 'Toca para verlo y decidir si lo usas.', ruta: '/organizacion/cronograma'));
      }
      // Al alumno: clases que su preparador acaba de cancelar, programar o mover.
      final cantes = await oposicion.raizUsuario(_db, uid!).collection('cantes').where('preparador', isNull: false).get();
      for (final d in cantes.docs) {
        final c = Cante.fromJson(d.data());
        // Las de reservas ya tienen su propio aviso; las clases sueltas, al
        // cogerse (sus cambios de hora o cancelación sí se avisan).
        final suelta = c.id.startsWith('sust_');
        if (c.id.startsWith('res_')) continue;
        if (c.borrado || !c.fecha.isAfter(ahora) || !(c.updatedAt?.isAfter(reciente) ?? false) || c.preparador == uid) continue;
        final quien = (c.preparadorNombre ?? '').isEmpty ? 'Tu preparador' : c.preparadorNombre!;
        final ruta = '/cantes?cante=${c.id}';
        // Se sabe que es un cambio de hora porque ya se avisó de la misma clase con otra fecha.
        final avisada = vistos.any((v) => v.startsWith('prog:${c.id}:') || v.startsWith('mov:${c.id}:') || v == 'cog:${c.sustitucion ?? ''}');
        // La ha cancelado el propio alumno: no hay nada que avisarle.
        if (c.cancelado && c.canceladoPor == uid) continue;
        if (c.cancelado) {
          out.add(AvisoRed(id: 'canc:${c.id}', titulo: '$quien ha cancelado tu clase', texto: 'La del ${f(c.fecha)}${c.motivo.isEmpty ? '' : ' (${c.motivo})'}. Toca para verla o pedir una clase suelta.', ruta: ruta));
        } else if (!c.hecho && avisada) {
          out.add(AvisoRed(id: 'mov:${c.id}:${c.fecha.toIso8601String()}', titulo: '$quien ha movido tu clase', texto: 'Ahora es el ${f(c.fecha)}. Toca para verla.', ruta: ruta));
        } else if (!c.hecho && !suelta) {
          out.add(AvisoRed(id: 'prog:${c.id}:${c.fecha.toIso8601String()}', titulo: '$quien te ha programado una clase', texto: 'El ${f(c.fecha)}. Toca para verla.', ruta: ruta));
        }
      }
      for (final s in (await misPeticiones()).where((s) => s.cogida && s.vigente(ahora))) {
        out.add(AvisoRed(id: 'cog:${s.id}', titulo: '${s.cogidaPorNombre.isEmpty ? 'Un preparador' : s.cogidaPorNombre} te coge el cante', texto: 'El ${f(s.inicio)}. Toca para verlo y escribirle por WhatsApp.', ruta: '/cantes?cante=sust_${s.id}'));
      }
      for (final r in (await misReservas()).where((r) => !r.pedida && r.estado != EstadoReserva.cancelada && r.fecha.isAfter(ahora))) {
        out.add(AvisoRed(id: 'resp:${r.id}:${r.estado.name}', titulo: r.estado == EstadoReserva.aceptada ? 'Reserva aceptada' : 'Reserva rechazada', texto: 'Tu clase del ${f(r.fecha)}.', ruta: r.estado == EstadoReserva.aceptada ? '/cantes?cante=res_${r.id}' : '/mas/mi-preparador'));
      }
      // Al preparador: opositores que buscan preparador (si prepara ese ejercicio).
      if (preparador) {
        for (final b in await busquedasAbiertas()) {
          if (!(b.creada?.isAfter(reciente) ?? false)) continue;
          if (verificacion != null && compatibilidad(b, verificacion) == 0) continue;
          out.add(AvisoRed(id: 'busq:${b.id}', titulo: 'Un opositor busca preparador', texto: '${b.descripcion}. Toca para verlo y, si te interesa, dejarle tu contacto.', ruta: '/busquedas'));
        }
      }
      // Al opositor: su búsqueda o su clase suelta caducan en menos de 2 días (o han caducado).
      for (final b in (await misBusquedas()).where((b) => b.abierta && b.caduca.isBefore(ahora.add(const Duration(days: 2))))) {
        out.add(AvisoRed(
          id: 'busqCaduca:${b.id}:${b.caduca.toIso8601String().substring(0, 10)}',
          titulo: b.caducada(ahora) ? 'Tu búsqueda de preparador ha caducado' : 'Tu búsqueda de preparador caduca pronto',
          texto: b.caducada(ahora) ? 'Los preparadores ya no la ven. Si sigues buscando, renuévala con un toque.' : 'Los preparadores la ven hasta el ${f(b.caduca)}. Si sigues buscando, renuévala; si ya tienes preparador, quítala.',
          ruta: '/buscar-preparador',
        ));
      }
      for (final s in (await misPeticiones()).where((s) => s.abierta && s.vigente(ahora) && s.renovable && s.caduca.isBefore(ahora.add(const Duration(days: 2))))) {
        out.add(AvisoRed(
          id: 'sustCaduca:${s.id}:${s.caduca.toIso8601String().substring(0, 10)}',
          titulo: s.disponible(ahora) ? 'Tu petición de clase suelta caduca pronto' : 'Tu petición de clase suelta ha caducado',
          texto: 'La del ${f(s.inicio)}. Si aún la necesitas, renuévala con un toque; si no, retírala.',
          ruta: '/mas/mi-preparador',
        ));
      }
      // Al opositor: preparadores a los que les interesa su búsqueda.
      for (final b in (await misBusquedas()).where((b) => b.abierta)) {
        final lista = await interesados(b.id);
        // Solo presencial y nadie le ha escrito en casi dos semanas: que añada online.
        if (b.soloPresencial && lista.isEmpty && (b.creada?.isBefore(ahora.subtract(const Duration(days: 12))) ?? false)) {
          out.add(AvisoRed(
            id: 'busqOnline:${b.id}',
            titulo: 'Aún no te ha escrito ningún preparador',
            texto: esMadrid(b.ciudad)
                ? 'Buscas solo presencial. Si añades online (puedes decir que prefieres presencial), encajarás con bastantes más. Toca para cambiarlo.'
                : 'Buscas solo presencial${b.ciudad.isEmpty ? '' : ' en ${b.ciudad}'}, y casi toda la preparación presencial está en Madrid. Si añades online, tendrás muchas más opciones. Toca para cambiarlo.',
            ruta: '/buscar-preparador',
          ));
        }
        for (final i in lista) {
          if (!(i.creado?.isAfter(reciente) ?? false)) continue;
          out.add(AvisoRed(id: 'int:${b.id}:${i.uid}', titulo: 'A ${i.nombre.isEmpty ? 'un preparador' : i.nombre} le interesa prepararte', texto: 'Toca para ver su perfil y escribirle.', ruta: '/buscar-preparador'));
        }
      }
      // Materiales que un preparador acaba de compartir conmigo.
      for (final m in await materialesParaMi()) {
        if (m.preparador == uid || !(m.updatedAt?.isAfter(reciente) ?? false)) continue;
        out.add(AvisoRed(id: 'mat:${m.id}', titulo: '${m.preparadorNombre.isEmpty ? 'Tu preparador' : m.preparadorNombre} te ha compartido material', texto: '${m.titulo}${m.tema == null ? '' : ' · Tema ${m.tema}'}. Toca para abrirlo.', ruta: '/mas/mi-preparador'));
      }
    } catch (_) {
      // Sin red o sin permiso: se intenta en la próxima.
    }
    return out.where((a) => !vistos.contains(a.id)).toList();
  }

  String _resumen(Object? texto) {
    final t = (texto?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= 120 ? t : '${t.substring(0, 117)}…';
  }

  /// Avisos al preparador sobre su alumno [alumno] ([nombre]) desde [reciente].
  /// Si el alumno le ha ocultado a los demás, las reglas no le dejan leer lo
  /// de los otros preparadores: esa parte se salta sin más.
  /// Mi perfil de preparador tal como está en la nube (los interruptores de
  /// los avisos; también lo lee la tarea en segundo plano).
  Future<PerfilPreparador> _miPerfil() async {
    try {
      final d = await oposicion.raizUsuario(_db!, uid!).collection('progress').doc('preparador').get();
      return PerfilPreparador.fromJson(d.data());
    } catch (_) {
      return const PerfilPreparador();
    }
  }

  Future<List<AvisoRed>> _avisosDeCoordinacion(String alumno, String nombre, DateTime reciente, {PerfilPreparador perfil = const PerfilPreparador(), DateTime? ahora}) async {
    final out = <AvisoRed>[];
    final raiz = oposicion.raizUsuario(_db!, alumno);
    final quien = nombre.isEmpty ? 'tu alumno' : nombre;
    final desde = reciente.toIso8601String();
    Future<void> intentar(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {}
    }

    // La actividad del alumno, solo la que él comparte (Ajustes.avisosPreparador)
    // y el preparador quiere (interruptores de su perfil).
    await intentar(() async {
      final ajustes = (await raiz.collection('progress').doc('settings').get()).data() ?? const {};
      final compartido = ((ajustes['avisosPreparador'] as List?) ?? const []).map((e) => e.toString()).toSet();
      if (compartido.isEmpty) return;
      final quiereTemas = perfil.avisoTemasClase && compartido.contains('temas');
      final quiereCantes = perfil.avisoCantesPropios && compartido.contains('cantes');
      final quiereEstudiados = perfil.avisoEstudiados && compartido.contains('estudiados');
      final misClases = <Cante>[];
      if (quiereTemas) {
        final mias = await oposicion.raizUsuario(_db, uid!).collection('sesiones').where('alumno', isEqualTo: alumno).get();
        misClases.addAll([for (final d in mias.docs) Cante.fromJson({...d.data(), 'id': d.id})]);
      }
      final cantes = <Cante>[];
      var verPropios = true;
      if (quiereCantes) {
        verPropios = (await ajustesCoordinacionDe(alumno)).verCantesPropios;
        if (verPropios) cantes.addAll([for (final d in (await raiz.collection('cantes').get()).docs) Cante.fromJson({...d.data(), 'id': d.id})]);
      }
      final estudiados = ((ajustes['temasEstudiados'] as List?) ?? const []).map((e) => e.toString()).toSet();
      Set<String>? antes;
      if (quiereEstudiados) {
        // La instantánea anterior, en un fichero (también la lee la tarea en
        // segundo plano); la primera vez solo se guarda.
        antes = await leerVistos(lista: 'estudiados_${oposicion.id}_$alumno');
        if (antes.isEmpty) antes = null;
        await guardarVistos(estudiados, lista: 'estudiados_${oposicion.id}_$alumno', maximo: 1000);
      }
      out.addAll(avisosDeActividad(
        alumno: alumno,
        nombre: nombre,
        perfil: perfil,
        compartido: compartido,
        temasClases: TemasClase.deLista(ajustes['temasClases']),
        misClases: misClases,
        cantesAlumno: cantes,
        verCantesPropios: verPropios,
        estudiados: estudiados,
        estudiadosAntes: antes,
        ultimoUso: ajustes['ultimoUso'] as String?,
        fechaExamen: DateTime.tryParse(ajustes['fechaConvocatoria'] as String? ?? ''),
        ahora: ahora ?? DateTime.now(),
        reciente: reciente,
      ));
    });

    await intentar(() async {
      for (final d in (await raiz.collection('notasPreparadores').where('fecha', isGreaterThan: desde).get()).docs) {
        if (d.data()['de'] == uid) continue;
        final de = (d.data()['deNombre'] as String?)?.trim() ?? '';
        out.add(AvisoRed(id: 'notaprep:$alumno:${d.id}', titulo: '${de.isEmpty ? 'Otro preparador' : de} te deja una nota sobre $quien', texto: _resumen(d.data()['texto']), ruta: '/mas/preparador'));
      }
    });
    await intentar(() async {
      for (final d in (await raiz.collection('tablon').where('fecha', isGreaterThan: desde).get()).docs) {
        final de = d.data()['de'] as String? ?? '';
        if (de == uid) continue;
        final deNombre = de == alumno ? quien : ((d.data()['deNombre'] as String?)?.trim() ?? 'Otro preparador');
        out.add(AvisoRed(id: 'tab:$alumno:${d.id}', titulo: '$deNombre ha escrito en el tablón${de == alumno ? '' : ' de $quien'}', texto: _resumen(d.data()['texto']), ruta: '/mas/preparador'));
      }
    });
    await intentar(() async {
      // Sin los que el alumno ha ocultado a los demás.
      final ocultos = {for (final x in ((await raiz.collection('coordinacion').doc('ajustes').get()).data()?['aislados'] as List?) ?? const []) x.toString()};
      for (final d in (await raiz.collection('preparadores').get()).docs) {
        final aceptadoEn = DateTime.tryParse(d.data()['aceptadoEn'] as String? ?? '');
        if (d.id == uid || ocultos.contains(d.id) || d.data()['aceptado'] == false || aceptadoEn == null || aceptadoEn.isBefore(reciente)) continue;
        final otro = (d.data()['nombre'] as String?)?.trim() ?? '';
        out.add(AvisoRed(id: 'nuevoprep:$alumno:${d.id}', titulo: '$quien tiene otro preparador', texto: '${otro.isEmpty ? 'Otro preparador' : otro} también le prepara. Os podéis coordinar en su ficha: tablón, notas y quién lleva qué.', ruta: '/mas/preparador'));
      }
    });
    await intentar(() async {
      for (final d in (await raiz.collection('cronogramasRecibidos').where('de', isEqualTo: uid).get()).docs) {
        final r = d.data()['respuesta'] as String?;
        final cuando = DateTime.tryParse(d.data()['respondido'] as String? ?? '');
        if (r == null || cuando == null || cuando.isBefore(reciente)) continue;
        out.add(AvisoRed(id: 'cresp:$alumno:${d.id}:$r', titulo: r == 'aceptado' ? '$quien usa el cronograma que le mandaste' : '$quien no usará el cronograma que le mandaste', texto: r == 'aceptado' ? 'Ya es su cronograma: lo ves en su ficha y puedes proponerle cambios.' : 'Lo ha descartado.', ruta: '/mas/preparador'));
      }
    });
    await intentar(() async {
      for (final d in (await raiz.collection('cronogramas').where('compartir', isEqualTo: true).get()).docs) {
        final r = ((d.data()['respuestas'] as Map?) ?? const {})[uid] as String?;
        final cuando = DateTime.tryParse(((d.data()['resueltas'] as Map?) ?? const {})[uid] as String? ?? '');
        if (r == null || cuando == null || cuando.isBefore(reciente)) continue;
        out.add(AvisoRed(id: 'presp:$alumno:${d.id}:${cuando.toIso8601String()}', titulo: r == 'aceptada' ? '$quien acepta tu propuesta de cronograma' : '$quien rechaza tu propuesta de cronograma', texto: r == 'aceptada' ? 'Ya va con tu orden y tu ritmo.' : 'Sigue con su cronograma como estaba.', ruta: '/mas/preparador'));
      }
    });
    await intentar(() async {
      // Temas que el alumno pide no cantar por ahora (Ajustes.noCantar): aviso
      // de cada uno nuevo y, si ya se lo había mandado para una clase, cuál.
      final ajustes = (await raiz.collection('progress').doc('settings').get()).data() ?? const {};
      final noCantar = Ajustes.noCantarDe(ajustes);
      if (noCantar.isEmpty) return;
      final mias = await oposicion.raizUsuario(_db, uid!).collection('sesiones').where('alumno', isEqualTo: alumno).get();
      final clases = [for (final d in mias.docs) if (Cante.fromJson({...d.data(), 'id': d.id}) case final c when c.pendiente && !c.borrado) c];
      for (final e in noCantar.entries) {
        final desde = e.value;
        if (desde.isBefore(reciente)) continue;
        final tema = e.key;
        final clase = clases.where((c) => c.temasMandados.contains(tema)).firstOrNull;
        out.add(AvisoRed(
          id: 'nocantar:$alumno:$tema:${desde.millisecondsSinceEpoch}',
          titulo: '$quien pide no cantar el tema $tema',
          texto: clase == null
              ? 'No entrará en el sorteo de sus clases hasta que lo quite. Lo ves en su ficha.'
              : 'Ya se lo habías mandado para la clase del ${clase.fecha.day}/${clase.fecha.month}: cámbialo.',
          ruta: clase == null ? '/mas/preparador' : '/clase?id=${clase.id}',
        ));
      }
    });
    return out;
  }

  /// Devuelve el documento del alumno enlazado [alumno] en esta red.
  Future<AjustesCoordinacion> ajustesCoordinacionDe(String alumno) async {
    try {
      final d = await oposicion.raizUsuario(_db!, alumno).collection('coordinacion').doc('ajustes').get();
      return AjustesCoordinacion.fromJson(d.data());
    } catch (_) {
      return const AjustesCoordinacion();
    }
  }

  /// ¿Tiene activados los avisos de reservas? (lo lee la tarea en segundo plano).
  Future<bool> quiereAvisosDeReservas() async {
    if (!conSesion) return false;
    try {
      if (await miVerificacion() == null) return false;
      final d = await oposicion.raizUsuario(_db!, uid!).collection('progress').doc('preparador').get();
      return PerfilPreparador.fromJson(d.data()).avisosReservas;
    } catch (_) {
      return false;
    }
  }

  /// ¿Tiene activados los avisos de clases sueltas? (lo lee la tarea en segundo plano).
  Future<bool> quiereAvisosDeSustitucion() async {
    if (!conSesion) return false;
    try {
      final v = await miVerificacion();
      if (v == null) return false;
      final d = await oposicion.raizUsuario(_db!, uid!).collection('progress').doc('preparador').get();
      return PerfilPreparador.fromJson(d.data()).avisosSustitucion;
    } catch (_) {
      return false;
    }
  }
}

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Avisos de la actividad de un alumno para su preparador (lógica pura, sin
/// Firestore): solo de los tipos que el alumno comparte ([compartido], de
/// `Ajustes.avisosPreparador`) y que el preparador quiere ([perfil]).
///   - `temas:`        ha fijado (o cambiado) los temas de una clase conmigo.
///   - `cante-propio:` ha cantado por su cuenta y lo ha valorado (si además comparte sus cantes).
///   - `estudiados:`   temas nuevos marcados como estudiados desde la instantánea anterior.
///   - `inactivo:`     lleva una semana o más sin usar la app (un aviso por semana).
///   - `examen:`       le quedan 30 o 7 días para el examen (una vez cada uno).
List<AvisoRed> avisosDeActividad({
  required String alumno,
  required String nombre,
  required PerfilPreparador perfil,
  required Set<String> compartido,
  Map<String, TemasClase> temasClases = const {},
  Iterable<Cante> misClases = const [],
  Iterable<Cante> cantesAlumno = const [],
  bool verCantesPropios = true,
  Set<String> estudiados = const {},
  Set<String>? estudiadosAntes,
  String? ultimoUso,
  DateTime? fechaExamen,
  required DateTime ahora,
  required DateTime reciente,
}) {
  final out = <AvisoRed>[];
  final quien = nombre.isEmpty ? 'Tu alumno' : nombre;
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  String dm(DateTime d) => '${d.day}/${d.month}';

  if (perfil.avisoTemasClase && compartido.contains('temas')) {
    for (final c in misClases) {
      if (!c.pendiente || c.borrado || !c.fecha.isAfter(ahora)) continue;
      final tc = temasClases[c.id];
      if (tc == null || tc.temas.isEmpty) continue;
      out.add(AvisoRed(
        id: 'temas:$alumno:${c.id}:${tc.temas.join(',')}',
        titulo: '$quien ha fijado los temas de la clase del ${dm(c.fecha)}',
        texto: tc.temas.join(', '),
        ruta: '/clase?id=${c.id}',
      ));
    }
  }
  if (perfil.avisoCantesPropios && compartido.contains('cantes') && verCantesPropios) {
    for (final c in cantesAlumno) {
      final r = c.resultado;
      if (c.preparador != null || !c.hecho || c.borrado || r == null) continue;
      final cuando = c.updatedAt ?? c.fecha;
      if (cuando.isBefore(reciente)) continue;
      out.add(AvisoRed(
        id: 'cante-propio:$alumno:${c.id}',
        titulo: '$quien ha cantado ${c.temas.isEmpty ? 'un tema' : c.temas.join(' y ')} por su cuenta',
        texto: '${r.valoracion > 0 ? '${r.valoracion} de 5 estrellas' : 'Sin valorar'}${r.comentarios.trim().isEmpty ? '' : ' · ${r.comentarios.trim()}'}',
        ruta: '/mas/preparador',
      ));
    }
  }
  if (perfil.avisoEstudiados && compartido.contains('estudiados') && estudiadosAntes != null) {
    final nuevos = estudiados.difference(estudiadosAntes).toList()..sort();
    if (nuevos.isNotEmpty) {
      out.add(AvisoRed(
        id: 'estudiados:$alumno:${nuevos.join(',')}',
        titulo: '$quien ha marcado ${nuevos.length == 1 ? 'un tema más' : '${nuevos.length} temas más'} como ${nuevos.length == 1 ? 'estudiado' : 'estudiados'}',
        texto: '${nuevos.take(8).join(', ')}${nuevos.length > 8 ? '…' : ''} · ${estudiados.length} en total',
        ruta: '/mas/preparador',
      ));
    }
  }
  if (perfil.avisoInactividad && compartido.contains('uso') && ultimoUso != null) {
    final ultimo = DateTime.tryParse(ultimoUso);
    if (ultimo != null) {
      final dias = hoy.difference(DateTime(ultimo.year, ultimo.month, ultimo.day)).inDays;
      if (dias >= 7) {
        // Una vez por semana natural mientras siga sin usarla.
        final semana = (hoy.difference(DateTime(hoy.year)).inDays ~/ 7);
        out.add(AvisoRed(id: 'inactivo:$alumno:${hoy.year}-$semana', titulo: '$quien lleva $dias días sin usar la app', texto: 'Última vez: ${dm(ultimo)}. Quizá le venga bien un mensaje.', ruta: '/mas/preparador'));
      }
    }
  }
  if (perfil.avisoExamen && compartido.contains('examen') && fechaExamen != null) {
    final dias = DateTime(fechaExamen.year, fechaExamen.month, fechaExamen.day).difference(hoy).inDays;
    final hito = dias >= 0 && dias <= 7 ? 7 : (dias >= 8 && dias <= 30 ? 30 : null);
    if (hito != null) {
      out.add(AvisoRed(id: 'examen:$alumno:$hito', titulo: 'A $quien le ${dias == 1 ? 'queda 1 día' : 'quedan $dias días'} para el examen', texto: 'El ${dm(fechaExamen)}, según la fecha que tiene puesta.', ruta: '/mas/preparador'));
    }
  }
  return out;
}
