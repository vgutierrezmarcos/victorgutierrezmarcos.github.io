import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/cache_http.dart';
import '../models/autoevaluacion.dart';
import '../models/coyuntura.dart';
import '../models/dificultad.dart';
import '../models/esquema.dart';
import '../models/estructura.dart';
import '../models/explicacion.dart';
import '../models/frecuencia_test.dart';
import '../models/oposicion.dart';
import '../models/pregunta.dart';
import '../models/revisado.dart';
import '../models/temario.dart';

/// Acceso al contenido que publica la web de una oposición (con caché offline).
class ContenidoRepo {
  ContenidoRepo(this._http, this.oposicion);
  final CacheHttp _http;
  final Oposicion oposicion;

  /// Sube cada vez que el refresco silencioso trae contenido nuevo (para que
  /// las pantallas vuelvan a leerlo sin reiniciar la app).
  final cambios = ValueNotifier<int>(0);

  Future<BancoPreguntas> preguntas({bool forzar = false}) async =>
      BancoPreguntas.fromJson(await _http.json(oposicion.urlPreguntas, preferirCache: !forzar, forzar: forzar));

  Future<Bloques> bloques({bool forzar = false}) async {
    try {
      return Bloques.fromJson(await _http.json(oposicion.urlBloques, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      return Bloques.vacio;
    }
  }

  /// Frecuencia de cada tema en el test. Solo en TCEE (sus temas son los del
  /// tercer ejercicio de TCEE); sin descargar todavía, null.
  Future<FrecuenciaTest?> frecuenciaTest({bool forzar = false}) async {
    if (!oposicion.esPrincipal) return null;
    try {
      return FrecuenciaTest.fromJson(Map<String, dynamic>.from(await _http.json(oposicion.urlFrecuenciaTest, preferirCache: !forzar, forzar: forzar) as Map));
    } catch (_) {
      return null;
    }
  }

  /// Cuántos fallan cada pregunta, con los tests de todos (solo TCEE); vacía sin datos.
  Future<Dificultad> dificultad({bool forzar = false}) async {
    if (!oposicion.esPrincipal) return Dificultad.vacia;
    try {
      return Dificultad.fromJson(await _http.json(oposicion.urlDificultad, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      return Dificultad.vacia;
    }
  }

  /// Material exclusivo del almacén privado del conector (autoevaluación y
  /// explicaciones del test): se pide con la dirección firmada de la sesión y la
  /// copia se guarda con la ruta, que no cambia. Sin sesión ni copia, falla.
  Future<Map<String, dynamic>> _privado(String ruta, {required bool forzar}) async {
    final clave = 'privado:$ruta';
    if (!forzar && _http.tieneCache(clave)) return _http.json(clave, preferirCache: true, clave: clave);
    if (!await AccesoTemario.asegurar()) {
      if (_http.tieneCache(clave)) return _http.json(clave, preferirCache: true, clave: clave);
      throw StateError('Sin sesión: material exclusivo');
    }
    return _http.json('${AccesoTemario.base}$ruta', preferirCache: !forzar, forzar: forzar, clave: clave);
  }

  /// Qué temas revisados tienen autoevaluación (vacío fuera de TCEE, sin sesión o sin datos).
  Future<IndiceAutoevaluacion> indiceAutoevaluacion({bool forzar = false}) async {
    if (!oposicion.esPrincipal) return IndiceAutoevaluacion.vacio;
    try {
      return IndiceAutoevaluacion.fromJson(await _privado(rutaAutoevaluacion('indice'), forzar: forzar));
    } catch (_) {
      return IndiceAutoevaluacion.vacio;
    }
  }

  /// Las preguntas de autoevaluación de un tema (null sin red ni copia).
  Future<Autoevaluacion?> autoevaluacion(String archivo, {bool forzar = false}) async {
    try {
      return Autoevaluacion.fromJson(await _privado(rutaAutoevaluacion(archivo), forzar: forzar));
    } catch (_) {
      return null;
    }
  }

  /// Cuadro de coyuntura (vacío sin red ni copia).
  Future<Coyuntura> coyuntura({bool forzar = false}) async {
    try {
      return Coyuntura.fromJson(await _http.json(oposicion.urlCoyuntura, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      return Coyuntura.vacia;
    }
  }

  /// Explicaciones de las preguntas de un examen; vacío si aún no las hay, sin sesión o sin red ni copia.
  Future<Map<int, Explicacion>> explicaciones(String examen, {bool forzar = false}) async {
    if (!oposicion.esPrincipal) return const {};
    try {
      return Explicacion.deExamen(await _privado(rutaExplicaciones(examen), forzar: forzar));
    } catch (_) {
      return const {};
    }
  }

  Future<Temario> temario({bool forzar = false}) async =>
      Temario.fromJson(await _http.json(oposicion.urlTemario, preferirCache: !forzar, forzar: forzar));

  /// Temas revisados, exclusivos de la app (solo TCEE). Sin red ni copia, o
  /// si el manifiesto no se entiende, vacío: la app sigue con el temario de la web.
  Future<ManifiestoRevisados> revisados({bool forzar = false}) async {
    if (!oposicion.esPrincipal) return ManifiestoRevisados.vacio;
    try {
      return ManifiestoRevisados.fromJson(await _http.json(urlManifiestoRevisados, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      // El principal no contesta (bloqueos de LaLiga a IP de Cloudflare): por workers.dev y, si
      // tampoco, por Google Cloud, con la misma caché.
      for (final url in urlsManifiestoRevisadosAlternativas) {
        try {
          return ManifiestoRevisados.fromJson(await _http.json(url, forzar: true, clave: urlManifiestoRevisados));
        } catch (_) {}
      }
      return ManifiestoRevisados.vacio;
    }
  }

  Future<List<CategoriaEnlaces>> enlaces({bool forzar = false}) async =>
      CategoriaEnlaces.listaFromJson(await _http.json(oposicion.urlEnlaces, preferirCache: !forzar, forzar: forzar));

  /// Organización del temario. Si aún no se ha podido descargar, se devuelve
  /// vacía: la app funciona igual, sin colores de bloque ni esquemas.
  Future<EstructuraTemario> estructura({bool forzar = false}) async {
    try {
      return EstructuraTemario.fromJson(await _http.json(oposicion.urlEstructura, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      return EstructuraTemario.vacia;
    }
  }

  /// Esquemas (marcadores) de los PDF del temario. Si no se puede descargar
  /// (una oposición sin ellos, sin red), vacío: el tema se lee igual.
  Future<Esquemas> esquemas({bool forzar = false}) async {
    try {
      return Esquemas.fromJson(await _http.json(oposicion.urlEsquemas, preferirCache: !forzar, forzar: forzar));
    } catch (_) {
      return Esquemas.vacio;
    }
  }

  Future<AppConfig> config() async {
    try {
      // La configuración remota se revalida siempre que hay red.
      final j = Map<String, dynamic>.from(await _http.json(oposicion.urlAppConfig) as Map);
      // La app es una sola: su versión y sus descargas salen siempre de la
      // configuración de TCEE, aunque se prepare otra oposición.
      if (!oposicion.esPrincipal) {
        try {
          j['app'] = (await _http.json(Oposiciones.tcee.urlAppConfig) as Map)['app'];
        } catch (_) {}
      }
      // Sin correo en su app-config.json, el de la oposición.
      final contacto = Map<String, dynamic>.from((j['contacto'] as Map?) ?? {});
      if (oposicion.correo != null && (contacto['email'] as String?)?.isNotEmpty != true) contacto['email'] = oposicion.correo;
      j['contacto'] = contacto;
      return AppConfig.fromJson(j);
    } catch (_) {
      return oposicion.correo == null ? AppConfig.porDefecto : AppConfig(email: oposicion.correo!);
    }
  }

  /// Documentos del proceso selectivo (de todas las oposiciones). Se
  /// revalida siempre que hay red; sin red, la última copia.
  /// Si la web aún no lo tiene publicado (404), vacío.
  Future<Map<String, dynamic>> proceso() async {
    try {
      return Map<String, dynamic>.from(await _http.json(oposicion.urlProceso) as Map);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const {};
      rethrow;
    }
  }

  /// Refresco silencioso de todo el contenido (al arrancar con red).
  Future<void> refrescarTodo() async {
    var hayNuevo = false;
    for (final u in [oposicion.urlPreguntas, oposicion.urlBloques, oposicion.urlTemario, oposicion.urlEnlaces, oposicion.urlEstructura, if (oposicion.esPrincipal) oposicion.urlFrecuenciaTest, if (oposicion.esPrincipal) oposicion.urlDificultad, oposicion.urlCoyuntura, if (oposicion.esPrincipal) urlManifiestoRevisados]) {
      if (await _http.refrescar(u)) hayNuevo = true;
    }
    if (hayNuevo) cambios.value++;
  }
}
