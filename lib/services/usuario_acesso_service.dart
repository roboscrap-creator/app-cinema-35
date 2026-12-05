import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/midia_model.dart';
import 'supabase_service.dart';

// [BLINDADO - ACESSO USUARIO 12H TOTAL E LISTAS ISOLADAS]
class UsuarioAcessoService {
  static const String _prefCodigo = 'cinemax_codigo_acesso_v1';
  static String codigoAtual = '';
  static String nomeUsuario = '';
  static String tipoAcesso = '';
  static DateTime? expiraEm;
  static bool acessoValido = false;
  static String statusMensagem = 'Sem codigo ativo (somente fontes globais)';
  static List<Map<String, dynamic>> listasDoUsuario = [];
  static final Map<String, List<FonteMidia>> _indiceListas = {};
  static bool _inicializado = false;

  static bool ehFonteGlobal(String url) {
    final u = url.trim().toLowerCase();
    if (u.isEmpty) return false;
    return u.startsWith('magnet:') || u.contains('.torrent') || u.contains('torrserver') ||
        u.contains('vps-e2db130e.vps.ovh.ca') || u.contains('51.161.161.190') || u.contains('gcorecdn.com');
  }

  static String _normKey(String s) {
    var t = SupabaseService.normalizarTexto(s);
    t = t.replaceAll(RegExp(r'^\[.*?\]\s*|^\(.*?\)\s*'), '');
    t = t.replaceAll(RegExp(r'\b(19|20)\d{2}\b'), '');
    return t.replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  static String _limparTituloBase(String s) {
    return s.replaceAll(RegExp(
      r'[\|\-\[\(]?\s*((S|T)\s*\d{1,2}\s*[\|\-:\.\s]*E(P)?\s*\d{1,3}|TEMPORADA\s*\d{1,2}|EP(IS[OÓ]DIO)?\s*\d{1,3}).*$',
      caseSensitive: false,
    ), '').trim();
  }

  static Future<void> inicializarEmSegundoPlano() async {
    if (_inicializado) return;
    _inicializado = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final salvo = (prefs.getString(_prefCodigo) ?? '').trim();
      if (salvo.isNotEmpty) await validarECarregar(salvo);
    } catch (_) {}
  }

  static Future<void> sair() async {
    codigoAtual = ''; nomeUsuario = ''; tipoAcesso = ''; expiraEm = null;
    acessoValido = false; listasDoUsuario = []; _indiceListas.clear();
    statusMensagem = 'Sem codigo ativo (somente fontes globais)';
    try { (await SharedPreferences.getInstance()).remove(_prefCodigo); } catch (_) {}
  }
  static Future<bool> validarECarregar(String codigo) async {
    final cod = codigo.trim().toUpperCase();
    if (cod.isEmpty) return false;
    try {
      final key = await SupabaseService.getAnonKey();
      final resp = await http.post(
        Uri.parse('${SupabaseService.baseUrl}/rest/v1/rpc/validar_acesso_usuario'),
        headers: {'apikey': key, 'Authorization': 'Bearer $key', 'Content-Type': 'application/json'},
        body: jsonEncode({'p_codigo': cod}),
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) { statusMensagem = 'Erro ao validar (${resp.statusCode})'; return false; }
      dynamic data = jsonDecode(utf8.decode(resp.bodyBytes));
      if (data is List) data = data.isNotEmpty ? data.first : null;
      if (data is! Map) { acessoValido = false; _indiceListas.clear(); statusMensagem = 'Codigo nao encontrado'; return false; }
      final ativo = data['ok'] == true || data['ativo'] == true;
      final tipo = (data['tipo_liberacao'] ?? data['tipo_acesso'] ?? '12h').toString();
      final expStr = (data['expira_em'] ?? '').toString();
      final exp = expStr.isNotEmpty ? DateTime.tryParse(expStr) : null;
      if (!ativo || (exp != null && exp.isBefore(DateTime.now().toUtc()))) {
        acessoValido = false; _indiceListas.clear();
        statusMensagem = (data['motivo'] ?? (ativo ? 'Acesso 12h expirado' : 'Acesso bloqueado')).toString();
        return false;
      }
      codigoAtual = cod; nomeUsuario = (data['nome'] ?? cod).toString(); tipoAcesso = tipo; expiraEm = exp; acessoValido = true;
      final rawListas = data['listas'];
      listasDoUsuario = rawListas is List ? rawListas.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
      (await SharedPreferences.getInstance()).setString(_prefCodigo, cod);
      await _baixarEIndexarListasAtivas();
      return true;
    } catch (_) { statusMensagem = 'Falha de conexao ao validar'; return false; }
  }
  static Future<void> _baixarEIndexarListasAtivas() async {
    _indiceListas.clear();
    final ativas = listasDoUsuario.where((l) => l['ativa'] == true && (l['url'] ?? '').toString().trim().isNotEmpty).toList();
    if (ativas.isEmpty) { statusMensagem = '$nomeUsuario ($tipoAcesso) • Sem lista ativa'; return; }
    final rxSe = RegExp(r'(?:S|T)\s*(\d{1,2})\s*[\|\-:\.\s]*E(?:P)?\s*(\d{1,3})', caseSensitive: false);
    final rxEp = RegExp(r'(?:EP(?:IS[OÓ]DIO)?)\s*(\d{1,3})', caseSensitive: false);
    int total = 0;
    for (final lista in ativas) {
      final url = (lista['url'] ?? '').toString().trim();
      final nome = (lista['nome'] ?? 'Lista').toString();
      try {
        final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
        if (r.statusCode != 200) continue;
        String? tit; String cat = 'Lista';
        for (final raw in utf8.decode(r.bodyBytes, allowMalformed: true).split(RegExp(r'\r?\n'))) {
          final l = raw.trim();
          if (l.isEmpty) continue;
          if (l.startsWith('#EXTINF')) {
            final idx = l.lastIndexOf(',');
            tit = idx != -1 ? l.substring(idx + 1).trim() : '';
            final gm = RegExp(r'group-title="([^"]*)"', caseSensitive: false).firstMatch(l);
            if (gm != null && (gm.group(1) ?? '').isNotEmpty) cat = gm.group(1)!;
          } else if (!l.startsWith('#') && l.startsWith('http') && tit != null && tit.isNotEmpty) {
            total += _adicionarLinhaM3u(tit, cat, nome, l, total, rxSe, rxEp);
            tit = null;
          }
        }
      } catch (_) {}
    }
    statusMensagem = '$nomeUsuario ($tipoAcesso) • ${ativas.length} lista(s), $total links';
  }
  static int _adicionarLinhaM3u(String tit, String cat, String nome, String l, int total, RegExp rxSe, RegExp rxEp) {
    final base = _limparTituloBase(tit);
    final k = _normKey(base.isNotEmpty ? base : tit);
    if (k.isEmpty) return 0;
    int? t; int? e;
    final mSe = rxSe.firstMatch(tit);
    if (mSe != null) { t = int.tryParse(mSe.group(1) ?? ''); e = int.tryParse(mSe.group(2) ?? ''); }
    else { final mEp = rxEp.firstMatch(tit); if (mEp != null) { t = 1; e = int.tryParse(mEp.group(1) ?? ''); } }
    final low = l.toLowerCase();
    final fmt = low.contains('.mp4') ? 'mp4' : (low.contains('.mkv') ? 'mkv' : (low.contains('.ts') ? 'ts' : 'm3u8'));
    _indiceListas.putIfAbsent(k, () => []).add(FonteMidia(
      id: 'usr_${total}_$k', titulo: tit, categoria: cat, urlStream: l, urlStreamBackup: '',
      formato: fmt, resolucao: 'HD', tipoAudio: nome, idiomasAudio: const ['PT'], headers: const {},
      temporada: t, episodio: e,
    ));
    return 1;
  }
  // [BLINDADO - BUSCA CANAL SPORTS NA LISTA USUARIO]
  static ObraAgrupada? buscarCanalEsportivoNaLista(String emissora) {
    if (!acessoValido || _indiceListas.isEmpty) return null;
    final tokens = emissora.toLowerCase().split(RegExp(r'[/,|+]+')).map((e) => e.trim()).where((e) => e.length >= 2).toList();
    if (tokens.isEmpty) return null;
    for (final tok in tokens) {
      final kTok = tok.replaceAll(RegExp(r'[^a-z0-9]'), '');
      for (final e in _indiceListas.entries) {
        if (e.key.contains(kTok) && e.value.isNotEmpty) {
          final f = e.value.first;
          return ObraAgrupada(
            chaveGrupo: 'usr_tv_${e.key}', titulo: f.titulo, tituloOriginal: f.titulo,
            categoria: 'TV Ao Vivo', genero: 'Esportes', sinopse: 'Canal ao vivo (${f.tipoAudio})',
            capaUrl: '', bannerUrl: '', ano: '2026', notaImdb: 0,
            fontes: e.value, totalFontes: e.value.length, isSerieFlag: false,
          );
        }
      }
    }
    return null;
  }

  static List<FonteMidia> buscarFontesNaListaDoUsuario(ObraAgrupada obra) {
    if (!acessoValido || _indiceListas.isEmpty) return const [];
    if (expiraEm != null && expiraEm!.isBefore(DateTime.now().toUtc())) {
      acessoValido = false; _indiceListas.clear(); statusMensagem = 'Acesso 12h expirado'; return const [];
    }
    final kOrig = _normKey(obra.titulo);
    final kBase = _normKey(_limparTituloBase(obra.titulo));
    final out = <FonteMidia>[];
    final seen = <String>{};
    void addAll(List<FonteMidia>? list) {
      if (list == null) return;
      for (final f in list) { if (seen.add(f.urlStream)) out.add(f); }
    }
    addAll(_indiceListas[kOrig]);
    if (kBase != kOrig) addAll(_indiceListas[kBase]);
    if (out.isEmpty && kBase.length >= 4) {
      for (final e in _indiceListas.entries) {
        if (e.key.contains(kBase) || kBase.contains(e.key)) {
          addAll(e.value);
          if (out.length >= 40) break;
        }
      }
    }
    return out;
  }
  static Future<void> abrirModalAcesso(BuildContext context) async {
    final ctrl = TextEditingController(text: codigoAtual);
    bool busy = false;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: const Color(0xFF141923),
          title: const Text('Acesso & Listas Pessoais', style: TextStyle(color: Colors.white, fontSize: 17)),
          content: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(statusMensagem, style: TextStyle(color: acessoValido ? Colors.greenAccent : Colors.amberAccent, fontSize: 12)),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl, style: const TextStyle(color: Colors.white),
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Codigo de acesso', labelStyle: TextStyle(color: Colors.white70),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFFF5B82E))),
                ),
              ),
            ],
          ),
          actions: [
            if (acessoValido) TextButton(onPressed: busy ? null : () async { await sair(); if (ctx.mounted) Navigator.pop(ctx); }, child: const Text('Sair', style: TextStyle(color: Colors.redAccent))),
            TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.white60))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF5B82E), foregroundColor: Colors.black),
              onPressed: busy ? null : () async {
                setS(() => busy = true);
                final ok = await validarECarregar(ctrl.text);
                if (ctx.mounted) setS(() => busy = false);
                if (ok && ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(busy ? 'Validando...' : 'Ativar'),
            ),
          ],
        ),
      ),
    );
  }
}
