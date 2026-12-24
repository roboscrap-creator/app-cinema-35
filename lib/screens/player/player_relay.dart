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
