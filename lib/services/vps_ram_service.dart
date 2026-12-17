import 'dart:convert';
import 'package:http/http.dart' as http;

// [BLINDADO - RAM PROVISORIA E IMG PROXY]
class VpsRamService {
  static const String baseUrl = 'https://vps-e2db130e.vps.ovh.ca/vps-db';
  static String imgProxy(String url, {int w = 320}) {
    final u = url.trim();
    if (u.isEmpty || !u.startsWith('http') || u.contains('/img-proxy')) return u;
    return '$baseUrl/img-proxy?url=${Uri.encodeComponent(u)}&w=$w';
  }
  static Future<void> limparSessao(String codigo, String deviceId) async {
    try {
      await http.post(
        Uri.parse('$baseUrl/sessao/limpar'),
        headers: {'Content-Type': 'application/json', 'X-Vps-Key': 'cinemax_vps_2026'},
        body: jsonEncode({'codigo': codigo, 'device_id': deviceId}),
      ).timeout(const Duration(seconds: 3));
    } catch (_) {}
  }
}
