import 'dart:convert';

// [BLINDADO - RELAY HTTPS OVH] Trafego criptografado via HTTPS + chave configuravel via dart-define.
const String playerRelayBaseUrl = 'https://vps-e2db130e.vps.ovh.ca';
// [BLINDADO - SEM SEGREDO HARDCODED RELAY] Chave injetada exclusivamente via GitHub Secret --dart-define.
const String playerRelayKey = String.fromEnvironment('RELAY_KEY', defaultValue: '');

String gerarCidDeterministico(String url) {
  int hash = 2166136261;
  for (final code in utf8.encode(url)) {
    hash ^= code;
    hash = (hash * 16777619) & 0xFFFFFFFF;
  }
  return 'ch_${hash.toRadixString(16)}';
}

// [BLINDADO - CONVERTER RELAY V2] Protege contra loop no relay e cobre canais ao vivo .m3u8.
String converterParaRelay(String urlOriginal, {bool forcarAoVivo = false}) {
  final u = urlOriginal.trim();
  if (u.isEmpty ||
      u.contains('gcorecdn.com') ||
      u.contains('127.0.0.1') ||
      u.contains('localhost') ||
      u.contains('51.161.161.190') ||
      u.contains('biafzvvv.lat')) {
    return u;
  }
  final ehCanalAoVivo =
      forcarAoVivo || u.contains('/live/') || u.endsWith('.ts') || u.contains('.ts?');
  if (!ehCanalAoVivo) return u;

  final cid = gerarCidDeterministico(u);
  final srcB64 = base64Url.encode(utf8.encode(u)).replaceAll('=', '');
  return '$playerRelayBaseUrl/live/$cid/index.m3u8?src=$srcB64&key=$playerRelayKey';
}

/// Remove credenciais (user:pass@, /live/user/pass/id) e query params sensiveis
/// antes de enviar URLs para logs, telemetria ou relato de link quebrado.
String sanitizarUrlSegura(String raw) {
  final u = raw.trim();
  if (u.isEmpty) return '';
  final uri = Uri.tryParse(u);
  if (uri == null || uri.host.isEmpty) {
    return u.replaceAll(RegExp(r'([?&](?:token|pass|password|user|username|key|api_key|auth|sig|signature)=)[^&]+', caseSensitive: false), r'\1***');
  }
  final segs = List<String>.from(uri.pathSegments);
  if (segs.length >= 4 && (segs[0] == 'live' || segs[0] == 'movie' || segs[0] == 'series')) {
    segs[1] = '***';
    segs[2] = '***';
  } else if (segs.length == 3 && RegExp(r'^\d+(\.[a-z0-9]+)?$', caseSensitive: false).hasMatch(segs[2])) {
    segs[0] = '***';
    segs[1] = '***';
  }
  final safeQuery = <String, String>{};
  final sensitiveKeys = {
    'token', 'pass', 'password', 'pwd', 'user', 'username',
    'key', 'api_key', 'apikey', 'auth', 'authorization', 'sig', 'signature', 'expires',
  };
  uri.queryParameters.forEach((k, v) {
    safeQuery[k] = sensitiveKeys.contains(k.toLowerCase()) ? '***' : v;
  });
  final cleaned = Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    pathSegments: segs,
    queryParameters: safeQuery.isEmpty ? null : safeQuery,
  );
  return cleaned.toString();
}

/// Bloqueia fallback direto (sem relay) para fontes/tokens protegidos do backend.
bool podeFallbackDiretoSemRelay(String raw) {
  final low = raw.trim().toLowerCase();
  if (low.isEmpty || !low.startsWith('http')) return false;
  const protegidos = [
    'vps-e2db130e.vps.ovh.ca',
    'torbox',
    'gcore',
    'api_key=',
    'token=',
    'signature=',
    'sig=',
    'x-amz-signature',
    'signed=',
  ];
  for (final p in protegidos) {
    if (low.contains(p)) return false;
  }
  return true;
}
