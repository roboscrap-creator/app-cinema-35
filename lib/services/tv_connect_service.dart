// [BLINDADO - CINEMAX CONNECT SERVICO] Controle remoto, voz e envio de midia do Celular para a TV.
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'supabase_service.dart';

class TvConnectService {
  static const String _prefSala = 'cinemax_tv_connect_sala';
  static Timer? _pollTimer;
  static bool _consultando = false;

  static Future<String> obterOuGerarCodigoSala() async {
    final prefs = await SharedPreferences.getInstance();
    String? cod = prefs.getString(_prefSala);
    if (cod != null && cod.trim().length == 6) return cod.trim();
    final par = prefs.getString('cinemax_codigo_pareamento') ?? prefs.getString('codigo_pareamento');
    if (par != null && par.trim().length == 6) {
      await prefs.setString(_prefSala, par.trim());
      return par.trim();
    }
    final rnd = Random();
    cod = (100000 + rnd.nextInt(900000)).toString();
    await prefs.setString(_prefSala, cod);
    return cod;
  }

  static Future<void> salvarCodigoSala(String codigo) async {
    final limpo = codigo.replaceAll(RegExp(r'[^0-9]'), '');
    if (limpo.length == 6) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefSala, limpo);
    }
  }

  static Future<bool> enviarComando({
    required String acao,
    Map<String, dynamic> payload = const {},
  }) async {
    try {
      final sala = await obterOuGerarCodigoSala();
      final key = await SupabaseService.getAnonKey();
      final r = await http.post(
        Uri.parse('${SupabaseService.baseUrl}/rest/v1/comandos_tv'),
        headers: {
          'apikey': key,
          'Authorization': 'Bearer $key',
          'Content-Type': 'application/json',
          'Prefer': 'return=minimal',
        },
        body: jsonEncode({
          'sala_codigo': sala,
          'acao': acao,
          'payload': payload,
          'executado': false,
        }),
      ).timeout(const Duration(seconds: 6));
      return r.statusCode == 200 || r.statusCode == 201 || r.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  static void iniciarEscutaTv(void Function(String acao, Map<String, dynamic> payload) onComando) {
    _pollTimer?.cancel();
    // [BLINDADO - BACKOFF PROGRESSIVO CONNECT] Polls a 2.5s ativo e desacelera ate 8s ocioso.
    int intervaloMs = 2500;
    bool ativo = true;
    void agendar() {
      _pollTimer?.cancel();
      if (!ativo) return;
      _pollTimer = Timer(Duration(milliseconds: intervaloMs), () async {
        int antes = _ultimoIdProcessado;
      if (_consultando) return;
      _consultando = true;
      try {
        final sala = await obterOuGerarCodigoSala();
        final key = await SupabaseService.getAnonKey();
        final uri = Uri.parse(
          '${SupabaseService.baseUrl}/rest/v1/comandos_tv?sala_codigo=eq.$sala&executado=eq.false&order=id.desc&limit=1',
        );
        final r = await http.get(uri, headers: {'apikey': key, 'Authorization': 'Bearer $key'}).timeout(const Duration(seconds: 4));
        if (r.statusCode == 200) {
          final rows = jsonDecode(utf8.decode(r.bodyBytes));
          if (rows is List && rows.isNotEmpty && rows.first is Map) {
            final row = Map<String, dynamic>.from(rows.first as Map);
            final id = row['id'];
            final acao = (row['acao'] ?? '').toString();
            final pl = row['payload'] is Map ? Map<String, dynamic>.from(row['payload'] as Map) : <String, dynamic>{};
            if (id != null) {
              await http.patch(
                Uri.parse('${SupabaseService.baseUrl}/rest/v1/comandos_tv?id=eq.$id'),
                headers: {'apikey': key, 'Authorization': 'Bearer $key', 'Content-Type': 'application/json'},
                body: jsonEncode({'executado': true}),
              ).timeout(const Duration(seconds: 4));
            }
            if (acao.isNotEmpty) onComando(acao, pl);
          }
        }
      } catch (_) {}
      _consultando = false;
        if (_ultimoIdProcessado != antes) {
          intervaloMs = 2500;
        } else if (intervaloMs < 8000) {
          intervaloMs = (intervaloMs + 1500).clamp(2500, 8000);
        }
        agendar();
      });
    }
    agendar();
  }

  static void pararEscutaTv() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  static Future<void> abrirModalControleTv(BuildContext context) async {
    final codAtual = await obterOuGerarCodigoSala();
    if (!context.mounted) return;
    final salaCtrl = TextEditingController(text: codAtual);
    final buscaCtrl = TextEditingController();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141923),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.cast_connected, color: Color(0xFFF5B82E)),
                SizedBox(width: 10),
                Text('CineMAX Connect • Controle da TV', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: salaCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, letterSpacing: 2),
                    decoration: const InputDecoration(
                      labelText: 'Código de 6 dígitos da TV',
                      labelStyle: TextStyle(color: Colors.white70),
                      counterText: '',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF5B82E), foregroundColor: Colors.black),
                  onPressed: () async {
                    await salvarCodigoSala(salaCtrl.text);
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('Código da TV salvo!'), duration: Duration(seconds: 2)));
                    }
                  },
                  child: const Text('Conectar'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: buscaCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Digite ou dite no microfone para buscar na TV...',
                      hintStyle: TextStyle(color: Colors.white54, fontSize: 13),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  style: IconButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
                  icon: const Icon(Icons.send, color: Colors.white),
                  onPressed: () async {
                    final q = buscaCtrl.text.trim();
                    if (q.isEmpty) return;
                    await salvarCodigoSala(salaCtrl.text);
                    final ok = await enviarComando(acao: 'buscar', payload: {'texto': q});
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(ok ? 'Busca "$q" enviada para a TV!' : 'Erro ao enviar para a TV')));
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Use o microfone do teclado do celular no campo acima para buscar por voz direto na TV, ou toque em "Enviar p/ TV" em qualquer filme ou série.', style: TextStyle(color: Colors.white60, fontSize: 12)),
          ],
        ),
      ),
    );
    salaCtrl.dispose();
    buscaCtrl.dispose();
  }
}
