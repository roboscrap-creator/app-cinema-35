import 'dart:convert';
import 'package:http/http.dart' as http;
import 'supabase_service.dart';
import 'usuario_acesso_service.dart';

// [BLINDADO - ESPELHO_RAM_VPS] Cache efêmero exclusivamente na RAM da VPS (zero disco no aparelho).
class EspelhoVpsService {
  static String get _base => '${SupabaseService.vpsDbUrl}/espelho/ram';

  static Future<Map<String, dynamic>?> lerEConsumir(String chave, {bool consumir = true}) async {
    try {
      final codigo = Uri.encodeQueryComponent(UsuarioAcessoService.codigoAtual);
      final deviceId = Uri.encodeQueryComponent(await SupabaseService.obterDeviceId());
      final ck = Uri.encodeQueryComponent(chave);
      final uri = Uri.parse('$_base/ler?codigo=$codigo&device_id=$deviceId&chave=$ck&consumir=$consumir');
      final res = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map && data['ok'] == true) {
          return Map<String, dynamic>.from(data['dados'] ?? {});
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<void> limparSessao({String chave = ''}) async {
    try {
      final codigo = Uri.encodeQueryComponent(UsuarioAcessoService.codigoAtual);
      final deviceId = Uri.encodeQueryComponent(await SupabaseService.obterDeviceId());
      final ck = Uri.encodeQueryComponent(chave);
      final uri = Uri.parse('$_base/limpar?codigo=$codigo&device_id=$deviceId&chave=$ck');
      await http.delete(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }
}
