import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/models/revisado.dart';

/// «Reportar un error» (Víctor, 6/12/2026): el usuario cuenta qué ha fallado y
/// le llega a Víctor por correo, con los últimos errores de la app para poder
/// arreglarlo. Va a la función reportarError de Google Cloud
/// (nube/functions/src/errores.js), que funciona aunque Cloudflare esté
/// bloqueado y sin sesión. No manda el uid ni el correo de la cuenta: solo el
/// correo que el usuario escriba, si quiere respuesta.
class ReporteErrores {
  ReporteErrores._();

  static const destino = 'https://europe-west1-web-vgm.cloudfunctions.net/reportarError';
  static final List<String> _errores = [];

  /// Los últimos errores (los apunta Analitica.instalarErrores).
  static List<String> get errores => List.unmodifiable(_errores);

  static void apuntar(Object error, [StackTrace? pila]) {
    final hora = DateTime.now().toIso8601String().substring(11, 19);
    final primera = pila?.toString().split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '') ?? '';
    _errores.add(_corta('$hora $error${primera.isEmpty ? '' : ' @ ${primera.trim()}'}', 500));
    if (_errores.length > 20) _errores.removeAt(0);
  }

  static String _corta(String s, int n) => s.length <= n ? s : s.substring(0, n);

  /// Los datos técnicos que se mandan (se enseñan antes de enviar).
  static Future<Map<String, dynamic>> tecnico() async {
    String version = '';
    try {
      final p = await PackageInfo.fromPlatform();
      version = '${p.version} (${p.buildNumber})';
    } catch (_) {}
    bool sesion = false;
    try {
      sesion = FirebaseAuth.instance.currentUser != null;
    } catch (_) {}
    return {
      'version': version,
      'plataforma': kIsWeb ? 'navegador' : defaultTargetPlatform.name,
      'sesion': sesion,
      'servidor': AccesoTemario.servidor,
      'errores': errores,
    };
  }

  /// Lo manda; devuelve null si ha ido bien o el mensaje de error.
  static Future<String?> enviar({required String descripcion, String correo = '', String donde = '', Map<String, dynamic>? tecnico, Dio? dio}) async {
    try {
      final r = await (dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30)))).post<Map<String, dynamic>>(
        destino,
        data: {
          'descripcion': descripcion,
          'correo': correo,
          'donde': donde,
          'origen': kIsWeb ? 'app-web' : 'app',
          'tecnico': tecnico ?? await ReporteErrores.tecnico(),
        },
        options: Options(responseType: ResponseType.json, validateStatus: (_) => true),
      );
      if (r.statusCode == 200) return null;
      return (r.data?['error'] as String?) ?? 'Error ${r.statusCode}';
    } catch (e) {
      return 'No hay conexión con el servidor';
    }
  }
}
