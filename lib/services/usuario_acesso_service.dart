import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/midia_model.dart';
import 'supabase_service.dart';
import 'max_memory_service.dart';
import 'app_logger.dart';

// [BLINDADO - PARSE M3U ISOLATE ZERO ANR]
// [BLINDADO - ACESSO USUARIO 12H TOTAL E LISTAS ISOLADAS]
// [BLINDADO - ACESSO PERSISTENTE 1 DISPOSITIVO POR CODIGO]
// [BLINDADO - REGRA MESTRA 1: APP SOMENTE ESPELHO DA NUVEM]
class UsuarioAcessoService {
  static const String _prefCodigo = 'cinemax_codigo_acesso_v1';
  static const String _prefManterAtivo = 'cinemax_manter_ativo_v1'; // [BLINDADO - SESSAO SEMPRE ATIVA]
  static bool manterAtivo = false;
  static Timer? _keepAliveTimer;
  static const String _prefDevice = 'cinemax_device_id_v1';
  static const String _beUrl = 'https://vps-e2db130e.vps.ovh.ca/vps-db';
  static const String _renderUrl = 'https://vps-e2db130e.vps.ovh.ca/vps-db';
  static Future<List<ObraAgrupada>> carregarCatalogoUsuarioVps(String aba, {String genero = 'Todos', int offset = 0, int limit = 60}) async {
    if (!acessoValido || codigoAtual.isEmpty) return const [];
    final a = aba.toLowerCase();
    if (a.contains('anime') || a.contains('kid') || a.contains('infantil')) return const []; // [BLINDADO - SEM VAZAR M3U EM ANIME/KIDS]
    final t = a.contains('tv') || a.contains('sport') ? 'tv' : (a.contains('ser') || a.contains('sér') ? 'series' : 'filmes');
    final qs = 'codigo=${Uri.encodeQueryComponent(codigoAtual)}&tipo=$t&genero=${Uri.encodeQueryComponent(genero)}&offset=$offset&limit=$limit';
    try {
      http.Response r;
      r = await http.get(Uri.parse('$_beUrl/acesso/catalogo?$qs')).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return const [];
      final l = jsonDecode(utf8.decode(r.bodyBytes));
      if (l is! List) return const [];
      final out = <ObraAgrupada>[];
      for (final m in l) {
        if (m is! Map) continue;
        final tit = _limparTituloBase('${m['titulo'] ?? ''}').trim(), lg = '${m['logo'] ?? ''}'.trim();
        final fs = _parseFontesUsuarioJson([m], tit);
        if (tit.isEmpty || fs.isEmpty) continue;
        final tv = t == 'tv', ser = t == 'series';
        out.add(ObraAgrupada(chaveGrupo: 'usr_cat_${t}_${_normKey(tit)}', titulo: tit, tituloOriginal: tit, categoria: tv ? 'TV Ao Vivo' : (ser ? 'Série' : 'Filme'), genero: '${m['genero'] ?? ''}'.trim().isNotEmpty ? '${m['genero']}'.trim() : '${m['categoria'] ?? (tv ? 'TV' : 'Pessoal')}', sinopse: '', capaUrl: lg, bannerUrl: lg, tmdbId: (int.tryParse('${m['tmdb_id'] ?? ''}') ?? 0) > 0 ? int.tryParse('${m['tmdb_id'] ?? ''}') : null, ano: '${m['ano'] ?? ''}'.trim().isNotEmpty ? '${m['ano']}'.trim() : (RegExp(r'\b(19\d{2}|20[0-2]\d)\b').firstMatch(tit)?.group(1) ?? ''), notaImdb: double.tryParse('${m['nota_imdb'] ?? 0}') ?? 0, isSerieFlag: ser, fontes: fs));
      }
      return out;
    } catch (_) { return const []; }
  }
  // [BLINDADO - VPS 100% FALLBACK RENDER E SEM MAGNET]
  static Future<http.Response> _postVps(String path, Map<String, dynamic> body, {int sec = 15}) async {
    final hdr = {'Content-Type': 'application/json'};
    final payload = jsonEncode(body);
    return http.post(Uri.parse('$_beUrl$path'), headers: hdr, body: payload).timeout(Duration(seconds: sec));
  }
  static String codigoAtual = '';
  static String nomeUsuario = '';
  static String tipoAcesso = '';
  static DateTime? expiraEm;
  static bool acessoValido = false;
  static final ValueNotifier<bool> statusNotifier = ValueNotifier<bool>(false);
  // [BLINDADO - AVISO EXPIRACAO PLAYER]
  static final ValueNotifier<String> motivoNotifier = ValueNotifier<String>('');
  static String statusMensagem = 'Sem codigo ativo (somente fontes globais)';
  static List<Map<String, dynamic>> listasDoUsuario = [];
  static final Map<String, List<FonteMidia>> _cache = {};
  static bool _inicializado = false;
  static Future<void>? _syncFuture;
  static Future<void> aguardarSeCarregando() async { try { await _syncFuture?.timeout(const Duration(seconds: 4)); } catch (_) {} }

  static Future<String> _obterDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = (prefs.getString(_prefDevice) ?? '').trim();
    if (id.isEmpty) {
      id = 'dev_${DateTime.now().millisecondsSinceEpoch}_${Random.secure().nextInt(999999)}';
      await prefs.setString(_prefDevice, id);
    }
    return id;
  }

  static bool ehFonteGlobal(String url) {
    final u = url.trim().toLowerCase();
    if (u.isEmpty) return false;
    return u.startsWith('magnet:') || u.contains('.torrent') || u.contains('torrserver') ||
        u.contains('vps-e2db130e.vps.ovh.ca') || u.contains('51.161.161.190') || u.contains('gcorecdn.com');
  }

  // [BLINDADO - REGEXP ESTATICO USUARIO] Compila uma vez por classe, nao a cada titulo.
  static final RegExp _rxPrefixoSufixo = RegExp(r'^\[.*?\]\s*|^\(.*?\)\s*|^.*?\|\s*');
  static final RegExp _rxQualidade = RegExp(r'\b(19|20)\d{2}\b|\b(fhd|uhd|4k|hd|sd|h265|hevc|dublado|legendado)\b', caseSensitive: false);
  static final RegExp _rxNaoAlfaNum = RegExp(r'[^a-z0-9]');
  static final RegExp _rxEpisodio = RegExp(r'[\|\-\[\(]?\s*((S|T)\s*\d{1,2}\s*[\|\-:\.\s]*E(P)?\s*\d{1,3}|TEMPORADA\s*\d{1,2}|EP(IS[OÓ]DIO)?\s*\d{1,3}).*$', caseSensitive: false);
  // [BLINDADO - NORMALIZACAO CANAIS E ESPORTES M3U]
  static String _normKey(String s) => SupabaseService.normalizarTexto(s).replaceAll(_rxPrefixoSufixo, '').replaceAll(_rxQualidade, '').replaceAll(_rxNaoAlfaNum, '');
  static String _limparTituloBase(String s) => s.replaceAll(_rxEpisodio, '').trim();

  static Future<void> inicializarEmSegundoPlano() async {
    if (_inicializado) return;
    _inicializado = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final salvo = (prefs.getString(_prefCodigo) ?? '').trim();
      manterAtivo = prefs.getBool(_prefManterAtivo) ?? salvo.isNotEmpty;
      http.get(Uri.parse('$_beUrl/')).timeout(const Duration(seconds: 35)).catchError((_) => http.Response('', 500));
      if (salvo.isNotEmpty && manterAtivo) {
        codigoAtual = salvo;
        acessoValido = true;
        statusNotifier.value = true;
        statusMensagem = '$salvo • Reconectando automaticamente...';
        _iniciarKeepAlive();
        final ok = await validarECarregar(salvo);
        if (!ok) { _agendarReconexao(); }
      }
    } catch (e) {
      AppLogger.erro('AcessoService.sair', e);
    }
  }

  static void _iniciarKeepAlive() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(minutes: 3), (_) async {
      if (!manterAtivo || codigoAtual.isEmpty) return;
      final expirou = expiraEm != null && DateTime.now().isAfter(expiraEm!.subtract(const Duration(minutes: 10)));
      if (!acessoValido || expirou || !statusNotifier.value) {
        await validarECarregar(codigoAtual);
      }
    });
  }

  static void _agendarReconexao() {
    Future.delayed(const Duration(seconds: 12), () async {
      if (manterAtivo && codigoAtual.isNotEmpty) { await validarECarregar(codigoAtual); }
    });
  }

  static Future<void> sair() async {
    final cod = codigoAtual;
    manterAtivo = false;
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    codigoAtual = ''; nomeUsuario = ''; tipoAcesso = ''; expiraEm = null;
    acessoValido = false; statusNotifier.value = false; listasDoUsuario = []; _cache.clear();
    statusMensagem = 'Desconectado (somente fontes globais)';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefManterAtivo, false);
      await prefs.remove(_prefCodigo);
      if (cod.isNotEmpty) {
        final dev = await _obterDeviceId();
        await _postVps('/acesso/liberar', {'codigo': cod, 'device_id': dev}, sec: 8);
      }
    } catch (e) {
      AppLogger.erro('AcessoService.persistir', e);
    }
  }

  static Future<bool> validarECarregar(String codigo) async {
    final cod = codigo.trim().toUpperCase();
    if (cod.isEmpty) { await sair(); return false; }
    try {
      final key = await SupabaseService.getAnonKey();
      final dev = await _obterDeviceId();
      final res = await _postVps('/acesso/validar', {'codigo': cod, 'device_id': dev}, sec: 20);
      if (res.statusCode != 200) { statusMensagem = 'Erro ao validar codigo (${res.statusCode})'; return false; }
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      if (data is! Map || data['ok'] != true) {
        acessoValido = false; statusNotifier.value = false; _cache.clear();
        statusMensagem = (data is Map ? (data['motivo'] ?? 'Acesso invalido ou bloqueado') : 'Codigo invalido').toString();
        return false;
      }
      codigoAtual = cod; nomeUsuario = (data['nome'] ?? cod).toString();
      tipoAcesso = (data['tipo_liberacao'] ?? 'total').toString();
      expiraEm = DateTime.tryParse((data['expira_em'] ?? '').toString());
      acessoValido = true; _cache.clear();
      final rawListas = data['listas'];
      listasDoUsuario = rawListas is List ? rawListas.map((e) => Map<String, dynamic>.from(e as Map)).toList() : [];
      final prefs = await SharedPreferences.getInstance();
      manterAtivo = true;
      await prefs.setBool(_prefManterAtivo, true);
      await prefs.setString(_prefCodigo, cod);
      _iniciarKeepAlive();
      statusMensagem = '$nomeUsuario ($tipoAcesso) • Sincronizando nuvem...';
      _syncFuture = _sincronizarNuvem(cod);
      MaxMemoryService.instance.recarregarDaNuvem();
      return true;
    } catch (e) {
      try {
        final dev2 = await _obterDeviceId();
        final k2 = await SupabaseService.getAnonKey();
        final r2 = await http.post(Uri.parse('${SupabaseService.vpsDbUrl}/acesso/validar'), headers: {'apikey': k2, 'Authorization': 'Bearer $k2', 'Content-Type': 'application/json'}, body: jsonEncode({'codigo': cod, 'device_id': dev2})).timeout(const Duration(seconds: 8));
        if (r2.statusCode == 200) {
          final d2 = jsonDecode(utf8.decode(r2.bodyBytes));
          if (d2 is Map && d2['ok'] == true) {
            codigoAtual = cod; nomeUsuario = (d2['nome'] ?? cod).toString(); tipoAcesso = (d2['tipo_liberacao'] ?? 'total').toString();
            expiraEm = DateTime.tryParse((d2['expira_em'] ?? '').toString()); acessoValido = true; _cache.clear();
            final rl = d2['listas']; listasDoUsuario = rl is List ? rl.map((x) => Map<String, dynamic>.from(x as Map)).toList() : [];
            final prefs = await SharedPreferences.getInstance(); manterAtivo = true; await prefs.setBool(_prefManterAtivo, true); await prefs.setString(_prefCodigo, cod); _iniciarKeepAlive();
            statusMensagem = '$nomeUsuario ($tipoAcesso) • Sincronizando nuvem...'; _syncFuture = _sincronizarNuvem(cod); return true;
          }
        }
      } catch (_) {}
      statusMensagem = 'Erro: ${e.toString().split('\n').first}';
      return false;
    }
  }

  // [BLINDADO - SYNC NUVEM RESILIENTE COLD START]
  static Future<void> _sincronizarNuvem(String cod) async {
    for (int i = 0; i < 12; i++) {
      final int _limiteSync = 3;
      if (i >= _limiteSync) return;
      try {
        final r = await _postVps('/acesso/sincronizar', {'codigo': cod}, sec: i == 0 ? 25 : 10);
        if (r.statusCode == 200) {
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          final tot = int.tryParse('${j['total'] ?? 0}') ?? 0;
          final idx = j['indexando'] == true;
          statusNotifier.value = acessoValido && tot > 0;
          statusMensagem = tot > 0 ? '$nomeUsuario ($tipoAcesso) • Nuvem ($tot links)' : (idx ? '$nomeUsuario ($tipoAcesso) • Indexando nuvem...' : 'Lista vazia ou offline');
          if (tot > 0 || !idx) return;
        }
      } catch (e) {
        AppLogger.erro('AcessoService.expirar', e);
      }
      await Future.delayed(Duration(seconds: 8 * (i + 1)));
    }
  }

  // [BLINDADO - BUSCA MULTI VARIACOES M3U] Gera variacoes (titulo, original, sem siglas, antes de ':') para nunca ocultar filmes/series da lista.
  static List<String> _candidatosTituloUsuario(ObraAgrupada obra) {
    final out = <String>[];
    final minLen = obra.isTvAoVivo ? 2 : 3;
    void addRaw(String raw) {
      final base = _limparTituloBase(raw);
      final k = _normKey(base);
      if (k.length >= minLen && !out.contains(k)) out.add(k);
    }
    addRaw(obra.titulo);
    if (obra.tituloOriginal.trim().isNotEmpty) addRaw(obra.tituloOriginal);
    for (final raw in [obra.titulo, obra.tituloOriginal]) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      if (t.contains(':')) addRaw(t.split(':').first);
      if (t.contains(' - ')) addRaw(t.split(' - ').first);
      final semSigla = SupabaseService.normalizarTexto(t)
          .replaceFirst(RegExp(r'^(?:[a-z]\.?\s+){1,3}'), '')
          .replaceFirst(RegExp(r'^(?:the|a|o|os|as|um|uma)\s+'), '')
          .trim();
      if (semSigla.length >= 4) addRaw(semSigla);
    }
    return out.take(5).toList();
  }

  static List<FonteMidia> _parseFontesUsuarioJson(dynamic list, String tituloPadrao) {
    if (list is! List) return const [];
    final out = <FonteMidia>[];
    for (final m in list) {
      if (m is! Map) continue;
      final u = (m['url_stream'] ?? '').toString().trim();
      if (u.isEmpty) continue;
      final tit = (m['titulo'] ?? tituloPadrao).toString();
      out.add(FonteMidia(
        id: 'usr_${out.length}',
        titulo: tit,
        categoria: (m['categoria'] ?? '').toString(),
        temporada: m['temporada'] is int ? m['temporada'] as int : int.tryParse('${m['temporada'] ?? ""}'),
        episodio: m['episodio'] is int ? m['episodio'] as int : int.tryParse('${m['episodio'] ?? ""}'),
        urlStream: u,
        urlStreamBackup: '',
        formato: u.contains('.m3u8') ? 'm3u8' : (u.contains('.mp4') ? 'mp4' : 'ts'),
        resolucao: 'HD',
        tipoAudio: 'Dublado',
        idiomasAudio: const ['PT'],
        headers: const {'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18'},
      ));
    }
    return out;
  }

  // [BLINDADO - MATCH CANAIS CURTOS TV M3U]
  static Future<List<FonteMidia>> buscarFontesNaListaDoUsuario(ObraAgrupada obra) async {
    if (!acessoValido || codigoAtual.isEmpty) return const [];
    if (expiraEm != null && DateTime.now().isAfter(expiraEm!)) {
      acessoValido = false; statusNotifier.value = false; _cache.clear();
      statusMensagem = 'Acesso 12h expirado';
      motivoNotifier.value = 'Seu acesso expirou. Digite o codigo novamente para continuar assistindo.';
      return const [];
    }
    final cands = _candidatosTituloUsuario(obra);
    if (cands.isEmpty) return const [];
    final cKey = '${obra.isTvAoVivo ? "tv" : "v"}_${cands.first}';
    if (_cache.containsKey(cKey)) return _cache[cKey]!;
    try {
      for (final cand in cands) {
        final r = await _postVps('/acesso/buscar', {'codigo': codigoAtual, 'titulo_norm': cand, 'is_tv': obra.isTvAoVivo, 'limit': 2000}, sec: 8);
        if (r.statusCode != 200) continue;
        final out = _parseFontesUsuarioJson(jsonDecode(utf8.decode(r.bodyBytes)), obra.titulo);
        // [BLINDADO - BUSCA NUVEM SEM CACHE VAZIO] Nunca grava lista vazia no cache de memoria.
        if (out.isNotEmpty) {
          if (_cache.length >= 40) _cache.remove(_cache.keys.first);
          _cache[cKey] = out;
          return out;
        }
      }
      return const [];
    } catch (_) { return const []; }
  }

  static Future<List<ObraAgrupada>> buscarObrasNuvemUsuario(String query) async {
    if (!acessoValido || codigoAtual.isEmpty) return const [];
    final q = _normKey(_limparTituloBase(query));
    if (q.length < 3) return const [];
    final out = <ObraAgrupada>[];
    final vistos = <String>{};
    for (final isTv in [true]) { // [BLINDADO - CATALOGO GLOBAL] Filmes/series so do catalogo global; lista pessoal fornece apenas links
      try {
        final r = await _postVps('/acesso/buscar', {'codigo': codigoAtual, 'titulo_norm': q, 'is_tv': isTv, 'limit': 400}, sec: 6);
        if (r.statusCode != 200) continue;
        final list = jsonDecode(utf8.decode(r.bodyBytes));
        if (list is! List) continue;
        final grupos = <String, List<FonteMidia>>{};
        final meta = <String, Map>{};
        for (final m in list) {
          if (m is! Map) continue;
          final u = '${m['url_stream'] ?? ''}'.trim();
          final titRaw = '${m['titulo'] ?? ''}'.trim();
          if (u.isEmpty || titRaw.isEmpty) continue;
          final titBase = _limparTituloBase(titRaw);
          final gk = '${isTv ? 'tv' : 'vod'}_${_normKey(titBase)}';
          grupos.putIfAbsent(gk, () => []);
          meta[gk] ??= m;
          grupos[gk]!.addAll(_parseFontesUsuarioJson([m], titBase));
        }
        for (final entry in grupos.entries) {
          if (!vistos.add(entry.key) || entry.value.isEmpty) continue;
          final m = meta[entry.key]!;
          final titBase = _limparTituloBase('${m['titulo'] ?? ''}');
          final lg = '${m['logo'] ?? ''}'.trim();
          final temEp = entry.value.any((f) => f.temporada != null || f.episodio != null);
          final cat = isTv ? 'TV Ao Vivo' : (temEp ? 'Série' : 'Filme');
          out.add(ObraAgrupada(
            chaveGrupo: 'usr_${entry.key}',
            titulo: titBase.isNotEmpty ? titBase : '${m['titulo'] ?? ''}',
            tituloOriginal: titBase,
            categoria: cat,
            genero: isTv ? 'TV' : 'Catálogo Pessoal',
            sinopse: '',
            capaUrl: lg,
            bannerUrl: lg,
            ano: '2026',
            notaImdb: 0,
            isSerieFlag: temEp,
            fontes: entry.value,
          ));
        }
      } catch (_) {}
    }
    return out;
  }
  // [BLINDADO - BUSCA CANAL SPORTS NA LISTA USUARIO]
  // [BLINDADO - JOGO PELO NOME TIMES PRIMEIRO]
  static Future<ObraAgrupada?> buscarJogoPorTimesNaLista(String c, String f) async {
    if (!acessoValido || codigoAtual.isEmpty) return null;
    final t1 = _normKey(c), t2 = _normKey(f);
    for (final q in [t1, t2]) {
      if (q.length < 4) continue;
      try {
        final r = await _postVps('/acesso/buscar', {'codigo': codigoAtual, 'titulo_norm': q, 'is_tv': true}, sec: 5);
        if (r.statusCode == 200) {
          final ls = jsonDecode(utf8.decode(r.bodyBytes));
          if (ls is List) {
            final m = ls.firstWhere((e) => e is Map && _normKey('${e['titulo'] ?? ''}').contains(t1) && _normKey('${e['titulo'] ?? ''}').contains(t2), orElse: () => null);
            if (m is Map && '${m['url_stream'] ?? ''}'.trim().isNotEmpty) {
              final tit = '${m['titulo'] ?? '$c x $f'}';
              return ObraAgrupada(chaveGrupo: 'usr_tv_${t1}_$t2', titulo: tit, tituloOriginal: tit, categoria: 'TV Ao Vivo', genero: 'Esportes', sinopse: '$c x $f ao vivo.', capaUrl: '${m['logo'] ?? ''}', bannerUrl: '', ano: '2026', notaImdb: 0, fontes: [FonteMidia(id: 'usr_0', titulo: tit, categoria: 'TV Ao Vivo', urlStream: '${m['url_stream']}'.trim(), urlStreamBackup: '', formato: 'ts', resolucao: 'HD', tipoAudio: 'Dublado', idiomasAudio: const ['PT'], headers: const {'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18'})]);
            }
          }
        }
      } catch (e) {
        AppLogger.erro('AcessoService.fontes', e);
      }
    }
    return null;
  }

  // [BLINDADO - PLATAFORMA ESPN NUVEM PESSOAL]
  static Future<List<ObraAgrupada>> buscarCanaisNuvemPorTermos(List<String> ts) async {
    if (!acessoValido || codigoAtual.isEmpty) return const [];
    final out = <ObraAgrupada>[]; final v = <String>{};
    for (final tr in ts) {
      final q = _normKey(tr); if (q.length < 3) continue;
      try {
        final r = await _postVps('/acesso/buscar', {'codigo': codigoAtual, 'titulo_norm': q, 'is_tv': true}, sec: 8);
        if (r.statusCode != 200) continue;
        for (final m in (jsonDecode(utf8.decode(r.bodyBytes)) as List? ?? [])) {
          if (m is! Map) continue;
          final u = '${m['url_stream'] ?? ''}'.trim(), t = '${m['titulo'] ?? ''}'.trim(), lg = '${m['logo'] ?? ''}'.trim();
          if (u.isEmpty || t.isEmpty || !v.add(t.toLowerCase())) continue;
          out.add(ObraAgrupada(chaveGrupo: 'usr_tv_${_normKey(t)}', titulo: t, tituloOriginal: t, categoria: 'TV Ao Vivo', genero: 'Esportes', sinopse: 'Canal ao vivo.', capaUrl: lg, bannerUrl: lg, ano: '2026', notaImdb: 0, fontes: [FonteMidia(id: 'usr_${out.length}', titulo: t, categoria: 'TV Ao Vivo', urlStream: u, urlStreamBackup: '', formato: 'ts', resolucao: 'HD', tipoAudio: 'Dublado', idiomasAudio: const ['PT'], headers: const {'User-Agent': 'VLC/3.0.18 LibVLC/3.0.18'})]));
        }
      } catch (e) {
        AppLogger.erro('AcessoService.canais', e);
      }
    }
    return out;
  }

  static ObraAgrupada? buscarCanalEsportivoNaLista(String emissora) {
    if (!acessoValido || codigoAtual.isEmpty) return null;
    final lp = emissora.replaceAll(RegExp(r'\(epg[^)]*\)|\(a confirmar\)', caseSensitive: false), '').trim();
    final tokens = lp.toLowerCase().split(RegExp(r'[/,|+]+')).map((e) => e.trim()).where((e) => e.length >= 2).toList();
    if (tokens.isEmpty) return null;
    final tN = SupabaseService.normalizarTexto(tokens.first).replaceAll(RegExp(r'[^a-z0-9]'), '');
    final alvo = tN.contains('disney') ? 'Disney+' : ((tN.contains('youtube') || tN.contains('caze')) ? 'CAZE TV' : (tN.contains('max') ? 'HBO MAX Sports' : tokens.first));
    return ObraAgrupada(chaveGrupo: 'usr_tv_$tN', titulo: alvo, tituloOriginal: alvo, categoria: 'TV Ao Vivo', genero: 'Esportes', sinopse: 'Canal ao vivo da sua nuvem pessoal.', capaUrl: '', bannerUrl: '', ano: '2026', notaImdb: 0, fontes: const []);
  }

  static Future<void> abrirModalAcesso(BuildContext context) async {
    final ctrl = TextEditingController(text: codigoAtual);
    final fnCodigoAcesso = FocusNode(onKeyEvent: (n, e) {
      if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
      if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
        n.unfocus();
        if (!n.focusInDirection(TraversalDirection.down)) n.nextFocus();
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
        n.unfocus();
        if (!n.focusInDirection(TraversalDirection.up)) n.previousFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    });
    bool busy = false;
    await showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => AlertDialog(
      backgroundColor: const Color(0xFF141923),
      title: const Text('Acesso & Listas Pessoais', style: TextStyle(color: Colors.white, fontSize: 17)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(statusMensagem, style: TextStyle(color: acessoValido ? Colors.greenAccent : Colors.white70, fontSize: 12)),
        const SizedBox(height: 12),
        TextField(controller: ctrl, focusNode: fnCodigoAcesso, textInputAction: TextInputAction.done, onSubmitted: (_) { fnCodigoAcesso.unfocus(); fnCodigoAcesso.nextFocus(); }, textCapitalization: TextCapitalization.characters, style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(labelText: 'Codigo de Acesso', labelStyle: TextStyle(color: Colors.white60), enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)), focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFFE50914))))),
      ]),
      actions: [
        if (acessoValido || manterAtivo) TextButton(onPressed: busy ? null : () async { setSt(() => busy = true); await sair(); if (ctx.mounted) Navigator.pop(ctx); }, child: const Text('Desconectar', style: TextStyle(color: Colors.redAccent))),
        TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.white60))),
        ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914)),
          onPressed: busy ? null : () async { setSt(() { busy = true; statusMensagem = 'Validando acesso...'; }); final ok = await validarECarregar(ctrl.text); if (ctx.mounted) setSt(() => busy = false); if (ok && ctx.mounted) Navigator.pop(ctx); },
          child: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Ativar')),
      ],
    )));
    Future.delayed(const Duration(milliseconds: 350), () {
      ctrl.dispose();
      fnCodigoAcesso.dispose();
    });
  }
}
