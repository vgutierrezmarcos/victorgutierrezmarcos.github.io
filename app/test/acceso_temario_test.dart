import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tcee_app/data/models/revisado.dart';

class _Usuario implements User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Adaptador de Dio de mentira: los hosts de [caidos] no conectan; el resto da una base firmada.
class _Red implements HttpClientAdapter {
  _Red(this.caidos);
  final Set<String> caidos;
  final pedidos = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? cuerpo, Future<void>? cancelar) async {
    pedidos.add(o.uri.host);
    if (caidos.contains(o.uri.host)) throw DioException.connectionTimeout(timeout: const Duration(seconds: 8), requestOptions: o);
    final base = o.uri.toString().replaceFirst('/temario/acceso', '/t/9999999999.abc/');
    return ResponseBody.fromString(jsonEncode({'base': base, 'expira': 9999999999}), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(AccesoTemario.olvidar);

  test('sin bloqueo, la base sale de mcp.', () async {
    final red = _Red({});
    expect(await AccesoTemario.asegurar(dio: Dio()..httpClientAdapter = red, usuario: _Usuario()), isTrue);
    expect(AccesoTemario.base, startsWith('https://mcp.victorgutierrezmarcos.es/t/'));
  });

  test('con Cloudflare bloqueado entero, la base sale de Google Cloud', () async {
    final red = _Red({'mcp.victorgutierrezmarcos.es', 'prepara-con-claude.victorgutierrezmarcos.workers.dev'});
    expect(await AccesoTemario.asegurar(dio: Dio()..httpClientAdapter = red, usuario: _Usuario()), isTrue);
    expect(AccesoTemario.base, 'https://europe-west1-web-vgm.cloudfunctions.net/temario/t/9999999999.abc/');
    expect(red.pedidos, ['mcp.victorgutierrezmarcos.es', 'prepara-con-claude.victorgutierrezmarcos.workers.dev', 'europe-west1-web-vgm.cloudfunctions.net']);
    // La siguiente vez empieza por la que contestó.
    AccesoTemario.olvidar();
    final red2 = _Red({'mcp.victorgutierrezmarcos.es', 'prepara-con-claude.victorgutierrezmarcos.workers.dev'});
    expect(await AccesoTemario.asegurar(dio: Dio()..httpClientAdapter = red2, usuario: _Usuario()), isTrue);
    expect(red2.pedidos, ['europe-west1-web-vgm.cloudfunctions.net']);
  });
}
