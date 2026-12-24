import 'dart:math';
import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/midia_model.dart';
import 'usuario_acesso_service.dart';

class SupabaseService {
  static const String baseUrl = 'https://vps-e2db130e.vps.ovh.ca/vps-db';
  static const String defaultAnonKey = 'cinemax_vps_2026';
  static const String tmdbApiKey =
      String.fromEnvironment('TMDB_API_KEY', defaultValue: '');

  static final ValueNotifier<int> catalogoAtualizadoNotifier = ValueNotifier<int>(0);
  static List<ObraAgrupada>? _memoriaRapida;
  // [BLINDADO - CANAIS TV ZAPPING]
  static List<ObraAgrupada> get canaisTvEmMemoria => (_memoriaRapida ?? const []).where((o) => o.isTvAoVivo).toList();
  static final Map<String, Map<String, dynamic>> _cacheCreditosTmdb = {};

  // [BLINDADO - CACHE MEMORIA ANON KEY] Evita leituras repetidas do SharedPreferences na mesma sessao.
  static String? _cachedAnonKey;

  static final Map _cachePaginasNuvem = {}; // [BLINDADO - CACHE PAGINA NUVEM RAM 3MIN]
  static final Map _cachePaginasTs = {};
  static Future<String> getAnonKey() async {
    if (_cachedAnonKey != null && _cachedAnonKey!.isNotEmpty) {
      return _cachedAnonKey!;
    }
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('cinema_anon_key') ?? '';
    _cachedAnonKey = saved.isNotEmpty ? saved : defaultAnonKey;
    return _cachedAnonKey!;
  }

  static Future<void> salvarAnonKey(String key) async {
    _cachedAnonKey = key.trim().isNotEmpty ? key.trim() : defaultAnonKey;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cinema_anon_key', key.trim());
  }

  static Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = (prefs.getString('cinemax_device_id_v1') ?? '').trim();
    if (id.isEmpty || id.startsWith('{') || id.contains(' ') || id.length > 64) {
      id = 'dev_${DateTime.now().microsecondsSinceEpoch}';
      await prefs.setString('cinemax_device_id_v1', id);
    }
    return id;
  }

  /// Chave compartilhada da conta: usa o codigo de ativacao (TV e celular
  /// no mesmo codigo compartilham perfis, Continuar Assistindo e favoritos).
  static Future<String> getContaIdSync() async {
    final prefs = await SharedPreferences.getInstance();
    final cod = (prefs.getString('cinemax_codigo_acesso_v1') ?? '').trim().toLowerCase();
    if (cod.isNotEmpty) {
      final limpo = cod.replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (limpo.isNotEmpty) return 'cod_$limpo';
    }
    return (await getDeviceId()).toLowerCase();
  }

  // [BLINDADO - PAREAMENTO 6 DIGITOS TV CELULAR] Espelha historico, favoritos e perfis entre TV e celular.
  static Future<String?> gerarCodigoPareamento() async {
    try {
      final contaId = await getContaIdSync();
      final rng = Random.secure();
      final codigo = (100000 + rng.nextInt(900000)).toString();
      final resp = await http.post(
        Uri.parse('$vpsDbUrl/kv/contas_pareamento'),
        headers: vpsHeaders,
        body: jsonEncode({
          'id': codigo,
          'codigo': codigo,
          'device_id': contaId,
          'user_id': contaId,
          'criado_em': DateTime.now().millisecondsSinceEpoch ~/ 1000,
          'usado': false,
        }),
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode >= 200 && resp.statusCode < 300) return codigo;
    } catch (_) {}
    return null;
  }

  static Future<bool> aplicarCodigoPareamento(String codigoRaw) async {
    final codigo = codigoRaw.replaceAll(RegExp(r'[^0-9]'), '');
    if (codigo.length != 6) return false;
    try {
      final key = await getAnonKey();
      // [BLINDADO - PAREAMENTO RPC TTL USO UNICO] Valida codigo via RPC com expiracao 10 min e uso unico.
      final respRpc = await http.post(
        Uri.parse('$vpsDbUrl/pareamento/consumir'),
        headers: vpsHeaders,
        body: jsonEncode({'codigo': codigo}),
      ).timeout(const Duration(seconds: 8));
      if (respRpc.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(respRpc.bodyBytes));
        String devRpc = '';
        if (decoded is Map && decoded['ok'] == true) {
          devRpc = (decoded['user_id'] ?? decoded['device_id'] ?? '').toString().trim();
        } else if (decoded is String) {
          final t = decoded.trim();
          if (!t.startsWith('{') && !t.contains(' ')) devRpc = t;
        }
        if (devRpc.isNotEmpty && !devRpc.startsWith('{') && !devRpc.contains(' ')) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('cinemax_device_id_v1', devRpc);
          return true;
        }
        return false;
      }
      final resp = await http.get(
        Uri.parse('$vpsDbUrl/kv/contas_pareamento?codigo=$codigo'),
        headers: vpsHeaders,
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final list = jsonDecode(utf8.decode(resp.bodyBytes));
        if (list is List && list.isNotEmpty && list.first is Map) {
          final novoDevId = (list.first['device_id'] ?? '').toString().trim();
          if (novoDevId.isNotEmpty) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('cinemax_device_id_v1', novoDevId);
            return true;
          }
        }
      }
    } catch (_) {}
    return false;
  }

  static Future<String> _perfilAtualChave() async {
    final prefs = await SharedPreferences.getInstance();
    final conta = await getContaIdSync();
    final pRaw = (prefs.getString('cinemax_max_perfil_ativo_v2') ?? 'geral').trim();
    final p = normalizarTexto(pRaw).replaceAll(RegExp(r'\s+'), ' ');
    return '${conta}_${p.isEmpty ? 'geral' : p}';
  }

  static Future<void> salvarProgressoAssistido({
    required String chaveGrupo,
    required double progresso,
    String? etiquetaEp,
    int? posicaoSegundos,
    int? duracaoSegundos,
    String? fonteId,
  }) async {
    final pct = progresso.clamp(0.01, 0.99);
    try {
      final perfil = await _perfilAtualChave();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cinemax_prog_local_v1');
      final Map<String, dynamic> tudo = raw != null && raw.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(raw)) : {};
      final Map<String, dynamic> doPerfil = tudo[perfil] is Map ? Map<String, dynamic>.from(tudo[perfil]) : {};
      doPerfil[chaveGrupo] = {'progresso': pct, 'etiqueta': etiquetaEp ?? '', 'posicao_seg': posicaoSegundos ?? 0, 'duracao_seg': duracaoSegundos ?? 0, 'fonte_id': fonteId ?? '', 'atualizado_em': DateTime.now().toIso8601String()};
      tudo[perfil] = doPerfil;
      await prefs.setString('cinemax_prog_local_v1', jsonEncode(tudo));
      // [BLINDADO - SUPABASE SOMENTE LEITURA] [BLINDADO - PROGRESSO ASSISTIDO 100% VPS]
      await http.post(
        Uri.parse('$vpsDbUrl/kv/user_progresso'),
        headers: vpsHeaders,
        body: jsonEncode({
          'id': '${perfil}_$chaveGrupo',
          'perfil': perfil,
          'chave_grupo': chaveGrupo,
          'progresso': pct,
          'etiqueta': etiquetaEp ?? '',
          'posicao_seg': posicaoSegundos ?? 0,
          'duracao_seg': duracaoSegundos ?? 0,
          'fonte_id': fonteId ?? '',
          'atualizado_em': DateTime.now().toIso8601String(),
        }),
      ).timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  static Future<Map<String, Map<String, dynamic>>> carregarProgressoAssistido() async {
    final Map<String, Map<String, dynamic>> out = {};
    try {
      final perfil = await _perfilAtualChave();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cinemax_prog_local_v1');
      if (raw != null && raw.isNotEmpty) {
        final tudo = jsonDecode(raw);
        if (tudo is Map && tudo[perfil] is Map) {
          (tudo[perfil] as Map).forEach((k, v) { if (v is Map) out[k.toString()] = Map<String, dynamic>.from(v); });
        }
      }
    } catch (_) {}
    try {
      final perfil = await _perfilAtualChave();
      final key = await getAnonKey();
      final uri = Uri.parse('$vpsDbUrl/kv/user_progresso?perfil=${Uri.encodeComponent(perfil)}');
      final resp = await http.get(
        uri,
        headers: vpsHeaders,
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        for (final r in (jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>)) {
          if (r is Map && (r['chave_grupo'] ?? '').toString().isNotEmpty) {
            final cg = r['chave_grupo'].toString();
            out[cg] = {
              'progresso': (r['progresso'] as num?)?.toDouble() ?? 0.0,
              'etiqueta': (r['etiqueta'] ?? '').toString(),
              'posicao_seg': (r['posicao_seg'] as num?)?.toInt() ?? 0,
              'duracao_seg': (r['duracao_seg'] as num?)?.toInt() ?? 0,
              'fonte_id': (r['fonte_id'] ?? '').toString(),
              'atualizado_em': (r['atualizado_em'] ?? '').toString(),
            };
          }
        }
      }
    } catch (_) {}
    return out;
  }

  static Future<void> removerDoHistorico(List<String> chaves) async {
    try {
      final perfil = await _perfilAtualChave();
      final key = await getAnonKey();
      for (final c in chaves) {
        await http.delete(
          Uri.parse(
            '$vpsDbUrl/kv/user_progresso?perfil=${Uri.encodeComponent(perfil)}&chave_grupo=${Uri.encodeComponent(c)}',
          ),
          headers: vpsHeaders,
        ).timeout(const Duration(seconds: 4));
      }
    } catch (_) {}
  }

  static Future<void> limparTodoHistorico() async {
    try {
      final perfil = await _perfilAtualChave();
      final key = await getAnonKey();
      await http.delete(
        Uri.parse('$vpsDbUrl/kv/user_progresso?perfil=${Uri.encodeComponent(perfil)}'),
        headers: vpsHeaders,
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  static Future<Set<String>> carregarFavoritos() async {
    final set = <String>{};
    try {
      final perfil = await _perfilAtualChave();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cinemax_fav_keys_v1');
      if (raw != null && raw.isNotEmpty) {
        final tudo = jsonDecode(raw);
        if (tudo is Map && tudo[perfil] is List) { for (final x in (tudo[perfil] as List)) { set.add(x.toString()); } }
      }
    } catch (_) {}
    try {
      final perfil = await _perfilAtualChave();
      final key = await getAnonKey();
      final uri = Uri.parse(
        '$vpsDbUrl/kv/user_favoritos?perfil=${Uri.encodeComponent(perfil)}',
      );
      final resp = await http.get(
        uri,
        headers: vpsHeaders,
      ).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        for (final r in (jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>)) {
          if (r is Map && (r['chave_grupo'] ?? '').toString().isNotEmpty) {
            set.add(r['chave_grupo'].toString());
          }
        }
      }
    } catch (_) {}
    return set;
  }

  static Future<List<ObraAgrupada>> carregarObrasFavoritasLocais() async {
    final out = <ObraAgrupada>[];
    try {
      final perfil = await _perfilAtualChave();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cinemax_fav_obras_v1');
      if (raw != null && raw.isNotEmpty) {
        final tudo = jsonDecode(raw);
        if (tudo is Map && tudo[perfil] is Map) {
          (tudo[perfil] as Map).forEach((_, v) {
            if (v is Map) {
              out.add(ObraAgrupada(chaveGrupo: (v['c']??'').toString(), tmdbId: (v['t'] as num?)?.toInt(), titulo: (v['n']??'').toString(), categoria: (v['k']??'Filme').toString(), genero: (v['g']??'').toString(), sinopse: (v['s']??'').toString(), capaUrl: (v['p']??'').toString(), bannerUrl: (v['b']??'').toString(), ano: (v['a']??'').toString(), notaImdb: (v['i'] as num?)?.toDouble()??0.0, isSerieFlag: v['sr']==true, totalFontes: (v['f'] as num?)?.toInt()??1));
            }
          });
        }
      }
    } catch (_) {}
    return out;
  }

  static Future<bool> alternarFavorito(String chaveGrupo, {ObraAgrupada? obra}) async {
    final atuais = await carregarFavoritos();
    final adicionado = !atuais.contains(chaveGrupo);
    try {
      final perfil = await _perfilAtualChave();
      final prefs = await SharedPreferences.getInstance();
      final nk = Set<String>.from(atuais);
      if (adicionado) { nk.add(chaveGrupo); } else { nk.remove(chaveGrupo); }
      final rk = prefs.getString('cinemax_fav_keys_v1');
      final Map<String, dynamic> tk = rk != null && rk.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(rk)) : {};
      tk[perfil] = nk.toList();
      await prefs.setString('cinemax_fav_keys_v1', jsonEncode(tk));
      final ro = prefs.getString('cinemax_fav_obras_v1');
      final Map<String, dynamic> to = ro != null && ro.isNotEmpty ? Map<String, dynamic>.from(jsonDecode(ro)) : {};
      final Map<String, dynamic> po = to[perfil] is Map ? Map<String, dynamic>.from(to[perfil]) : {};
      if (adicionado && obra != null) {
        po[chaveGrupo] = {'c': obra.chaveGrupo, 't': obra.tmdbId, 'n': obra.titulo, 'k': obra.categoria, 'g': obra.genero, 's': obra.sinopse, 'p': obra.capaUrl, 'b': obra.bannerUrl, 'a': obra.ano, 'i': obra.notaImdb, 'sr': obra.isSerie, 'f': obra.totalFontes > 0 ? obra.totalFontes : obra.fontes.length};
      } else if (!adicionado) { po.remove(chaveGrupo); }
      to[perfil] = po;
      // [BLINDADO - RAM PROVISORIA E IMG PROXY] sem dump fav_obras no disco
    } catch (_) {}
    try {
      final perfil = await _perfilAtualChave();
      // [BLINDADO - SUPABASE SOMENTE LEITURA] sync favorito na VPS
      if (adicionado) {
        await http.post(
          Uri.parse('$vpsDbUrl/kv/user_favoritos'),
          headers: vpsHeaders,
          body: jsonEncode({'perfil': perfil, 'chave_grupo': chaveGrupo}),
        ).timeout(const Duration(seconds: 5));
      } else {
        await http.delete(
          Uri.parse(
            '$vpsDbUrl/kv/user_favoritos?perfil=${Uri.encodeComponent(perfil)}&chave_grupo=${Uri.encodeComponent(chaveGrupo)}',
          ),
          headers: vpsHeaders,
        ).timeout(const Duration(seconds: 5));
      }
    } catch (_) {}
    return adicionado;
  }

    // [BLINDADO - TENDENCIAS HOJE E SEMANA NO TOPO]
  static final Set<int> _trendingHojeIds = <int>{};
  static final Set<int> _trendingSemanaIds = <int>{};
  static final Set<int> _trendingMesIds = <int>{};
  static final Map<int, int> _rankHojeTmdb = <int, int>{};
  static final Map<int, int> _rankSemanaTmdb = <int, int>{};
  static final List<Map<String, dynamic>> _itensTendenciasTmdb = <Map<String, dynamic>>[];
  static bool _trendingCarregado = false;

  static Future<void> sincronizarTendenciasTmdb() async {
    if (_trendingCarregado) return;
    try {
      final resp = await http
          .get(Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/trending'))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        final hoj = (data['hoje'] as List? ?? []);
        final sem = (data['semana'] as List? ?? []);
        final mes = (data['mes'] as List? ?? []);
        final itens = (data['itens'] as List? ?? []);

        _trendingHojeIds.clear();
        _rankHojeTmdb.clear();
        for (int i = 0; i < hoj.length; i++) {
          final id = int.tryParse('${hoj[i]}') ?? 0;
          if (id > 0) {
            _trendingHojeIds.add(id);
            _rankHojeTmdb.putIfAbsent(id, () => i);
          }
        }

        _trendingSemanaIds.clear();
        _rankSemanaTmdb.clear();
        for (int i = 0; i < sem.length; i++) {
          final id = int.tryParse('${sem[i]}') ?? 0;
          if (id > 0) {
            _trendingSemanaIds.add(id);
            _rankSemanaTmdb.putIfAbsent(id, () => i);
          }
        }

        _trendingMesIds
          ..clear()
          ..addAll(mes.map((e) => int.tryParse('$e') ?? 0).where((e) => e > 0));

        _itensTendenciasTmdb.clear();
        for (final it in itens) {
          if (it is Map) {
            final m = Map<String, dynamic>.from(it);
            final tid = int.tryParse('${m['tmdb_id'] ?? ''}') ?? 0;
            if (tid > 0) {
              final ph = int.tryParse('${m['posicao_hoje'] ?? 999}') ?? 999;
              final ps = int.tryParse('${m['posicao_semana'] ?? 999}') ?? 999;
              if (ph < 999) _rankHojeTmdb[tid] = ph;
              if (ps < 999) _rankSemanaTmdb[tid] = ps;
              _itensTendenciasTmdb.add(m);
            }
          }
        }

        if (_trendingHojeIds.isNotEmpty || _trendingSemanaIds.isNotEmpty || _trendingMesIds.isNotEmpty) {
          _trendingCarregado = true;
        }
      }
    } catch (_) {}
  }

  static void _mesclarTendenciasEmBreve(List<ObraAgrupada> obras) {
    if (_itensTendenciasTmdb.isEmpty) return;
    final idsExistentes = <int>{};
    final titulosExistentes = <String>{};
    for (final o in obras) {
      if (o.tmdbId != null && o.tmdbId! > 0) idsExistentes.add(o.tmdbId!);
      final nt = normalizarTexto(o.titulo);
      if (nt.isNotEmpty) titulosExistentes.add(nt);
    }
    for (final it in _itensTendenciasTmdb) {
      final tid = int.tryParse('${it['tmdb_id'] ?? ''}') ?? 0;
      final tit = (it['titulo'] ?? '').toString().trim();
      if (tid <= 0 || tit.isEmpty) continue;
      final nt = normalizarTexto(tit);
      if (idsExistentes.contains(tid) || titulosExistentes.contains(nt)) continue;
      final ph = int.tryParse('${it['posicao_hoje'] ?? 999}') ?? 999;
      final tagTr = ph < 999 ? 'trending_hoje' : 'trending_semana';
      final o = _obraFromViewRow({
        'chave_grupo': 'tmdb_${it['is_serie'] == true ? 's' : 'm'}_$tid',
        'titulo': tit,
        'tmdb_id': tid,
        'categoria': it['categoria'] ?? (it['is_serie'] == true ? 'Série' : 'Filme'),
        'genero': it['genero'] ?? '',
        'sinopse': it['sinopse'] ?? '',
        'capa_url': it['capa_url'] ?? '',
        'banner_url': it['banner_url'] ?? '',
        'ano': it['ano'] ?? '',
        'nota_imdb': it['nota_imdb'] ?? 0.0,
        'tags': ['em breve', tagTr],
        'total_fontes': 0,
        'is_serie': it['is_serie'] == true,
      });
      if (!ehConteudoAdulto(o.titulo, o.genero, o.categoria)) {
        obras.add(o);
        idsExistentes.add(tid);
        titulosExistentes.add(nt);
      }
    }
  }

  // [BLINDADO - CLASSIFICACAO ESPELHO] Evita que UFC/lutas contaminem a aba Filmes.
  // [BLINDADO - REGRAS UNIFICADAS TV CELULAR] Mesma regra de Serie/Filme para TV e Celular.
  static bool ehSerieCatalogo(ObraAgrupada o) {
    final t = o.categoria.toLowerCase();
    final g = o.genero.toLowerCase();
    return (o.isSerie || t.contains('série') || t.contains('serie')) &&
        !t.contains('anime') &&
        !g.contains('anime');
  }

  static bool ehFilmeCatalogo(ObraAgrupada o) {
    final t = o.categoria.toLowerCase();
    return t.contains('filme') && !o.isSerie && !ehEventoEsportivo(o);
  }

  static bool ehEventoEsportivo(ObraAgrupada o) {
    final tit = normalizarTexto(o.titulo);
    final cat = normalizarTexto(o.categoria);
    final gen = normalizarTexto(o.genero);
    if (cat.contains("sport") || cat.contains("esporte") || cat.contains("luta")) return true;
    if (gen.contains("ufc") || gen.contains("lutas") || gen.contains("mma") || gen.contains("esporte")) return true;
    return RegExp(r"^(?:ufc|bellator|one championship|pfl|wwe|aew|boxe|fight night)\b").hasMatch(tit);
  }

  static bool estaEmAltaHoje(ObraAgrupada o) {
    if (o.tmdbId != null && _trendingHojeIds.contains(o.tmdbId)) return true;
    final low = '${o.tags} ${o.sinopse}'.toLowerCase();
    return low.contains('trending_hoje');
  }

  static bool estaEmAltaNaSemana(ObraAgrupada o) {
    if (estaEmAltaHoje(o)) return true;
    if (o.tmdbId != null && _trendingSemanaIds.contains(o.tmdbId)) return true;
    final low = '${o.tags} ${o.sinopse}'.toLowerCase();
    return low.contains('trending_week') || low.contains('trending_semana') || low.contains('em alta na semana');
  }

  static bool estaEmAltaNoMes(ObraAgrupada o) {
    if (estaEmAltaNaSemana(o)) return true;
    if (o.tmdbId != null && _trendingMesIds.contains(o.tmdbId)) return true;
    final low = '${o.tags} ${o.sinopse}'.toLowerCase();
    return low.contains('trending') || low.contains('popular') || low.contains('em alta');
  }

  static bool estaEmAltaTmdbImdb(ObraAgrupada o) {
    return estaEmAltaNaSemana(o) || estaEmAltaNoMes(o) || o.notaImdb >= 7.5;
  }

  // [BLINDADO - RANKING SEMANA MES ANO IMDB] Hoje -> Semana -> Mes -> Ano decrescente -> Nota IMDb.
  static int compararRelevanciaCatalogo(ObraAgrupada a, ObraAgrupada b) {
    final aHoj = estaEmAltaHoje(a) ? 1 : 0;
    final bHoj = estaEmAltaHoje(b) ? 1 : 0;
    if (aHoj != bHoj) return bHoj.compareTo(aHoj);
    if (aHoj == 1) {
      final pa = (a.tmdbId != null ? _rankHojeTmdb[a.tmdbId!] : null) ?? 9999;
      final pb = (b.tmdbId != null ? _rankHojeTmdb[b.tmdbId!] : null) ?? 9999;
      if (pa != pb) return pa.compareTo(pb);
      final cmpNotaHoj = b.notaImdb.compareTo(a.notaImdb);
      if (cmpNotaHoj != 0) return cmpNotaHoj;
    }

    final aSem = estaEmAltaNaSemana(a) ? 1 : 0;
    final bSem = estaEmAltaNaSemana(b) ? 1 : 0;
    if (aSem != bSem) return bSem.compareTo(aSem);
    if (aSem == 1) {
      final pa = (a.tmdbId != null ? _rankSemanaTmdb[a.tmdbId!] : null) ?? 9999;
      final pb = (b.tmdbId != null ? _rankSemanaTmdb[b.tmdbId!] : null) ?? 9999;
      if (pa != pb) return pa.compareTo(pb);
      final cmpNotaSem = b.notaImdb.compareTo(a.notaImdb);
      if (cmpNotaSem != 0) return cmpNotaSem;
    }

    final aMes = estaEmAltaNoMes(a) ? 1 : 0;
    final bMes = estaEmAltaNoMes(b) ? 1 : 0;
    if (aMes != bMes) return bMes.compareTo(aMes);
    if (aMes == 1) {
      final cmpNotaMes = b.notaImdb.compareTo(a.notaImdb);
      if (cmpNotaMes != 0) return cmpNotaMes;
    }

    final cmpAno = b.anoInt.compareTo(a.anoInt);
    if (cmpAno != 0) return cmpAno;

    final cmpNota = b.notaImdb.compareTo(a.notaImdb);
    if (cmpNota != 0) return cmpNota;

    return b.visualizacoes.compareTo(a.visualizacoes);
  }

  static String? _extrairLogoM3u(String texto) {
    final m = RegExp(r'tvg-logo\s*=\s*"([^"]+)"', caseSensitive: false)
        .firstMatch(texto);
    return (m != null && m.group(1)!.startsWith('http'))
        ? m.group(1)!.trim()
        : null;
  }

  static String _limparExtinf(String texto) {
    var s = texto.trim();
    if (s.toUpperCase().startsWith('#EXTINF')) {
      final cut = s.lastIndexOf('"') > s.lastIndexOf(',')
          ? s.lastIndexOf('"')
          : s.lastIndexOf(',');
      if (cut != -1 && cut + 1 < s.length) s = s.substring(cut + 1).trim();
    }
    return s;
  }

  static Map<String, int>? _extrairTempEp(String titulo) {
    for (final rx in [
      RegExp(r'(?:S|T)\s*(\d{1,2})\s*[\|\-:\.\s]*E(?:P)?\s*(\d{1,3})',
          caseSensitive: false),
      RegExp(r'(\d{1,2})\s*[xX]\s*(\d{1,3})'),
      RegExp(r'TEMPORADA\s*(\d{1,2}).*?EP(?:IS[OÓ]DIO)?\s*(\d{1,3})',
          caseSensitive: false),
    ]) {
      final m = rx.firstMatch(titulo);
      if (m != null) {
        return {'t': int.parse(m.group(1)!), 'e': int.parse(m.group(2)!)};
      }
    }
    final epOnly = RegExp(
            r'(?:^|[\s\|\-\[\(])EP(?:IS[OÓ]DIO)?\s*0*(\d{1,3})(?:$|[\s\|\-\]\)])',
            caseSensitive: false)
        .firstMatch(titulo);
    if (epOnly != null) return {'t': 1, 'e': int.parse(epOnly.group(1)!)};
    return null;
  }

  static String _separarCamelCase(String texto) {
    if (texto.contains(' ')) return texto;
    return texto.replaceAllMapped(
        RegExp(r'([a-záàâãéêíóôõúç])([A-ZÁÀÂÃÉÊÍÓÔÕÚÇ])'),
        (m) => '${m.group(1)} ${m.group(2)}');
  }

  static String _limparNomeObra(String titulo) {
    var s = _limparExtinf(titulo)
        .replaceAll(
            RegExp(
                r'[\|\-\[\(]?\s*(?:S|T)\s*\d{1,2}\s*[\|\-:\.\s]*E(?:P)?\s*\d{1,3}.*$',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'[\|\-\[\(]?\s*\d{1,2}\s*[xX]\s*\d{1,3}.*$',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'[\|\-\[\(]?\s*TEMPORADA\s*\d{1,2}.*$',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(r'[\|\-\[\(]?\s*EP(?:IS[OÓ]DIO)?\s*\d{1,3}.*$',
                caseSensitive: false),
            '')
        .replaceAll(
            RegExp(
                r'\s*[\(\[]?(?:dublado|legendado|dual|nacional|hd|fhd|4k|1080p|720p)[\)\]]',
                caseSensitive: false),
            '')
        .replaceAll(RegExp(r'[\|\-:\s]+$'), '')
        .trim();
    final base = s.isEmpty ? _limparExtinf(titulo) : s;
    return _separarCamelCase(base);
  }

  // [BLINDADO - REGEXP ESTATICO CPU] Evita recriar RegExp em loops de ordenacao/busca.
  static final RegExp _rxNormA = RegExp(r'[áàâãä]');
  static final RegExp _rxNormE = RegExp(r'[éèêë]');
  static final RegExp _rxNormI = RegExp(r'[íìîï]');
  static final RegExp _rxNormO = RegExp(r'[óòôõö]');
  static final RegExp _rxNormU = RegExp(r'[úùûü]');
  static final RegExp _rxNaoAlfaNum = RegExp(r'[^a-z0-9]');

  static String normalizarTexto(String texto) => texto
      .toLowerCase()
      .replaceAll(_rxNormA, 'a')
      .replaceAll(_rxNormE, 'e')
      .replaceAll(_rxNormI, 'i')
      .replaceAll(_rxNormO, 'o')
      .replaceAll(_rxNormU, 'u')
      .replaceAll('ç', 'c');

  static String _normalizarChave(String texto) =>
      normalizarTexto(_limparNomeObra(texto))
          .replaceAll(_rxNaoAlfaNum, '');

  // [BLINDADO - CAPA LEVE TV W342] Evita forcar w780 em todas as capas para economizar RAM e cache na TV Box.
  static String _normalizarUrlImagem(String url) {
    var u = url.trim().replaceAll("/t/p/w780/", "/t/p/w342/").replaceAll("/t/p/w342/", "/t/p/w342/");
    if (u.startsWith("http://image.tmdb.org") ||
        u.startsWith("http://i.imgur.com")) {
      u = u.replaceFirst("http://", "https://");
    }
    return u;
  }


  static double _parseNotaImdb(dynamic raw) {
    if (raw == null) return 0.0;
    if (raw is num) {
      final v = raw.toDouble();
      return (v > 0 && v <= 10) ? v : 0.0;
    }
    final s = raw.toString().trim().replaceAll(',', '.');
    final v = double.tryParse(s) ?? 0.0;
    return (v > 0 && v <= 10) ? v : 0.0;
  }

  static bool ehConteudoAdulto(String titulo, String genero, String categoria) {
    final txt = ' ${normalizarTexto('$titulo $genero $categoria')} ';
    const allow = [
      'adult swim', 'hot wheels', 'red hot', 'hot fuzz', 'sex education', 'planeta venus',
    ];
    if (allow.any((a) => txt.contains(a))) return false;
    final re = RegExp(
      r'(?:^|\W)(?:xxx|porn|porno|sexo|sexy ?hot|sexyhot|sexy ?club|playboy|sextreme|venus|prive|sex ?prive|brasileirinhas|brasilerinha|redtube|xvideos|pornhub|brazzers|bangbros|penthouse|hustler|erotic|erotico|erotica|onlyfans|hentai|adulto|adultos|hot ?tv|hot ?club)(?:\W|$)|\+18|18\+',
    );
    return re.hasMatch(txt);
  }

  static bool ehLinkValido(String url) {
    final u = url.trim();
    if (u.isEmpty) return false;
    final low = u.toLowerCase();
    if (low.startsWith('magnet:?xt=urn:btih:')) {
      return RegExp(
              r'^magnet:\?xt=urn:btih:(?:[a-f0-9]{40}|[a-z2-7]{32})(?:&|#|$)',
              caseSensitive: false)
          .hasMatch(u);
    }
    if (low.startsWith('https://') || low.startsWith('http://')) {
      final uri = Uri.tryParse(u);
      return uri != null && uri.host.isNotEmpty;
    }
    return false;
  }

  static bool _urlEstaAtiva(String url) {
    if (!ehLinkValido(url)) return false;
    final u = url.toLowerCase();
    for (final m in [
      'staniptv',
      'ntcdn.us',
      'vstreaming.net',
      'popfilmeshd.net',
      'themediafire.club',
      'cdnv12.ec.cx',
      'cdnv18.ec.cx',
      '0.0.0.0',
      'lh3.googleusercontent.com',
      'dailymotion.com/sec('
    ]) {
      if (u.contains(m)) return false;
    }
    return true;
  }

  static List<ObraAgrupada> _agruparDados(List<dynamic> dados) {
    final Map<String, List<Map<String, dynamic>>> grupos = {};
    final Set<String> idsVistos = {};

    for (final item in dados) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item as Map);
      final id = (map['id'] ?? '').toString();
      if (id.isNotEmpty && !idsVistos.add(id)) continue;
      final url = (map['url_stream'] ?? '').toString().trim();
      if (url.isEmpty || !_urlEstaAtiva(url)) continue;

      final tituloBruto = (map['titulo'] ?? 'Sem Título').toString().trim();
      var capa = _normalizarUrlImagem((map['capa_url'] ?? '').toString());
      if (capa.isEmpty) {
        final logo = _extrairLogoM3u(tituloBruto);
        if (logo != null) capa = _normalizarUrlImagem(logo);
      }
      map['capa_url'] = capa;
      map['banner_url'] =
          _normalizarUrlImagem((map['banner_url'] ?? '').toString());
      final tituloLimpo = _limparExtinf(tituloBruto);
      map['titulo'] = tituloLimpo;

      final te = _extrairTempEp(tituloLimpo);
      final catOrig = (map['categoria'] ?? 'Filme').toString().trim();
      final isSerie = te != null ||
          map['episodio'] != null ||
          catOrig.toLowerCase().contains('série') ||
          catOrig.toLowerCase().contains('serie');
      if (te != null) {
        map['temporada'] = te['t'];
        map['episodio'] = te['e'];
      }
      if (isSerie &&
          !catOrig.toLowerCase().contains('anime') &&
          !catOrig.toLowerCase().contains('infantil') &&
          !catOrig.toLowerCase().contains('kids')) {
        map['categoria'] = 'Série';
      }

      final serieNome = (map['serie_nome'] ?? '').toString().trim();
      final norm = _normalizarChave(
          serieNome.isNotEmpty ? _limparNomeObra(serieNome) : _limparNomeObra(tituloLimpo));
      grupos.putIfAbsent(isSerie ? 'serie_$norm' : 'filme_$norm', () => []).add(map);
    }

    final List<ObraAgrupada> obras = [];
    grupos.forEach((chave, lista) {
      lista.sort((a, b) => ((b['capa_url'] ?? '').toString().isNotEmpty ? 1 : 0)
          .compareTo((a['capa_url'] ?? '').toString().isNotEmpty ? 1 : 0));
      final p = lista.first;
      final isSerie = chave.startsWith('serie_');
      final catOrig = (p['categoria'] ?? 'Filme').toString().trim();
      final cat = isSerie &&
              !catOrig.toLowerCase().contains('anime') &&
              !catOrig.toLowerCase().contains('infantil') &&
              !catOrig.toLowerCase().contains('kids')
          ? 'Série'
          : catOrig;
      final serieNome = (p['serie_nome'] ?? '').toString().trim();
      final tituloFinal = serieNome.isNotEmpty
          ? _limparNomeObra(serieNome)
          : _limparNomeObra((p['titulo'] ?? '').toString());

      final Set<String> tagsSet = {};
      int viewsTotal = 0;
      double maiorNota = 0.0;
      bool algumDestaque = false;
      int menorOrdem = 999;

      for (final row in lista) {
        if (row['tags'] is List) {
          for (final t in (row['tags'] as List)) {
            if (t != null && t.toString().trim().isNotEmpty) {
              tagsSet.add(t.toString().trim());
            }
          }
        }
        if (row['em_destaque'] == true) {
          algumDestaque = true;
          tagsSet.add('Banner Principal');
        }
        final ord =
            row['ordem_destaque'] is int ? row['ordem_destaque'] as int : 999;
        if (ord < menorOrdem) menorOrdem = ord;
        viewsTotal +=
            (row['visualizacoes'] is num) ? (row['visualizacoes'] as num).toInt() : 0;
        final nt =
            _parseNotaImdb(row['nota_imdb'] ?? row['nota'] ?? row['vote_average']);
        if (nt > maiorNota) maiorNota = nt;
      }

      obras.add(ObraAgrupada(
        chaveGrupo: chave,
        tmdbId: p['tmdb_id'] is int
            ? p['tmdb_id']
            : int.tryParse('${p['tmdb_id'] ?? ''}'),
        titulo: tituloFinal,
        tituloOriginal: (p['titulo_original'] ?? '').toString(),
        categoria: cat,
        genero: (p['genero'] ?? '').toString(),
        sinopse: (p['sinopse'] ?? '').toString(),
        capaUrl: (p['capa_url'] ?? '').toString(),
        bannerUrl: (p['banner_url'] ?? '').toString(),
        ano: (p['ano'] ?? '').toString(),
        pais: (p['pais'] ?? '').toString(),
        diretor: (p['diretor'] ?? '').toString(),
        elenco: (p['elenco'] ?? '').toString(),
        aberturaSegundos: p['abertura_segundos'] is int
            ? p['abertura_segundos']
            : int.tryParse('${p['abertura_segundos'] ?? 85}') ?? 85,
        emDestaque: algumDestaque,
        ordemDestaque: menorOrdem,
        tags: tagsSet.toList(),
        notaImdb: maiorNota,
        visualizacoes: viewsTotal,
        fontes: lista.map<FonteMidia>((e) => FonteMidia.fromJson(e)).toList(),
      ));
    });

    obras.sort((a, b) =>
        (a.capaUrl.isNotEmpty ? 0 : 1).compareTo(b.capaUrl.isNotEmpty ? 0 : 1));
    obras.sort(compararRelevanciaCatalogo);
    return obras;
  }

  static Future<List<dynamic>> _fetchLote(
    String key, String filtroQuery, int limite) async {
    // [BLINDADO - BOOT RAPIDO SEM VIEW 57014]
    const cols =
        "id,tmdb_id,titulo,serie_nome,categoria,genero,sinopse,capa_url,banner_url,ano,temporada,episodio,url_stream,url_stream_backup,headers_customizados,formato,tipo_audio,resolucao,em_destaque,ordem_destaque,tags,nota_imdb,visualizacoes";
    final headers = {
      "apikey": key,
      "Authorization": "Bearer $key",
      "Content-Type": "application/json",
    };
    final uri = Uri.parse(
        "$vpsDbUrl/catalogo?limit=$limite");
    try {
      final resp = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 || resp.statusCode == 206) {
        return jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>;
      }
    } catch (e) { print('[VPS] _buscarVpsAgrupado erro: $e'); }
    return [];
  }

  // [BLINDADO - CATALOGO DUPLO SUPABASE VPS] Mantem Supabase congelado e le novos itens/fontes da VPS em paralelo.
  static const String vpsDbUrl = 'https://vps-e2db130e.vps.ovh.ca/vps-db';
  static const String vpsKey = 'cinemax_vps_2026'; // [BLINDADO - ZERO SUPABASE 100% OVH VPS]
  static const Map<String, String> vpsHeaders = {'Content-Type': 'application/json', 'X-Vps-Key': vpsKey};
  static ObraAgrupada _obraFromVpsRow(Map<String, dynamic> r) {
    final m = Map<String, dynamic>.from(r);
    final cat = (m['categoria'] ?? '').toString().toLowerCase();
    final sn = (m['serie_nome'] ?? '').toString().trim();
    final isS = m['is_serie'] == true || cat.contains('sér') || cat.contains('ser') || cat.contains('anime') || (sn.isNotEmpty && !cat.contains('filme') && !cat.contains('tv'));
    m['is_serie'] = isS;
    if (isS && sn.isNotEmpty) m['titulo'] = sn;
    m['total_fontes'] = m['total_fontes'] ?? m['qtd_eps'] ?? 1;
    return _obraFromViewRow(m);
  }
  // [BLINDADO - BUSCA RAPIDA VPS FTS5] Exposicao publica da busca FTS5 na VPS para a Max e busca rapida.
  static Future<List<ObraAgrupada>> buscarRapidoVps(String q, {String aba = '', int limit = 25}) =>
      _buscarVpsAgrupado(q: q, aba: aba, limit: limit);
  static Future<List<ObraAgrupada>> _buscarVpsAgrupado({String q = '', String aba = '', String genero = '', int offset = 0, int limit = 60}) async {
    try {
      final qp = <String, String>{'limit': '$limit', 'offset': '$offset'};
      if (q.trim().isNotEmpty) qp['q'] = q.trim();
      final a = aba.toLowerCase().trim();
      if (a.contains('filme')) qp['categoria'] = 'Filme';
      else if (a.contains('série') || a.contains('serie')) qp['categoria'] = 'Série';
      else if (a.contains('anime')) qp['categoria'] = 'Anime';
      else if (a.contains('kid') || a.contains('infantil')) qp['categoria'] = 'Infantil,Kids';
      else if (a == 'tv' || a.contains('tv ao vivo') || a.contains('sport')) qp['categoria'] = 'TV ao Vivo,Esportes,TV';
      final g = genero.trim();
      if (a.contains('sport') && g.isNotEmpty && g != 'Todos') {
        final gn = normalizarTexto(g);
        if (gn.contains('espn') || gn.contains('premiere') || gn.contains('sportv') || gn.contains('combate')) qp['q'] = g;
        else if (gn.contains('caze')) qp['q'] = 'caze';
        else if (gn.contains('hbo') || gn.contains('max')) qp['q'] = 'max';
        else if (gn.contains('tnt')) qp['q'] = 'tnt';
        else qp['genero'] = 'Esportes';
      } else if (a.contains('sport')) { qp['genero'] = 'Esportes'; } else if (g.isNotEmpty && g != 'Todos' && g != 'Filmes' && g != 'Séries') qp['genero'] = g;
      final r = await http.get(Uri.parse('$vpsDbUrl/catalogo_agrupado').replace(queryParameters: qp)).timeout(const Duration(seconds: 12));
      if (r.statusCode == 200) {
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        if (d is List) return d.whereType<Map>().map((e) => _obraFromVpsRow(Map<String, dynamic>.from(e))).where((o) => !ehConteudoAdulto(o.titulo, o.genero, o.categoria)).toList();
      }
    } catch (_) {}
    return [];
  }
  // [BLINDADO - DESDUPLICACAO GLOBAL CATALOGO]
  static List<ObraAgrupada> _dedupObras(List<ObraAgrupada> src) {
    final m = <String, ObraAgrupada>{};
    for (final o in src) {
      final k = '${o.isTvAoVivo ? "tv" : (o.isSerie ? "s" : "m")}_${_normalizarChave(o.titulo)}';
      final prev = m[k];
      if (prev == null) { m[k] = o; } else {
        final mg = <FonteMidia>[...prev.fontes]; final sn = mg.map((f)=>f.urlStream).toSet();
        for (final f in o.fontes) { if (sn.add(f.urlStream)) mg.add(f); }
        m[k] = prev.copyWith(capaUrl: prev.capaUrl.isNotEmpty ? prev.capaUrl : o.capaUrl, bannerUrl: prev.bannerUrl.isNotEmpty ? prev.bannerUrl : o.bannerUrl, sinopse: prev.sinopse.isNotEmpty ? prev.sinopse : o.sinopse, fontes: mg);
      }
    }
    return m.values.toList();
  }
  static ObraAgrupada _obraFromViewRow(Map<String, dynamic> r) {
    final tagsRaw = r['tags'];
    final tagsList = tagsRaw is List
        ? tagsRaw
            .where((e) => e != null)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty && !e.contains('it.grupo'))
            .toList()
        : <String>[];
    // [BLINDADO - CHAVE GRUPO UNICA SEM COLISAO] Nunca permite chaveGrupo vazia no cache TMDB/favoritos/busca.
    final tidParsed = r['tmdb_id'] is int
        ? r['tmdb_id'] as int
        : int.tryParse('${r['tmdb_id'] ?? ''}');
    final titParsed = (r['titulo'] ?? 'Sem Título').toString();
    final rawChave = (r['chave_grupo'] ?? '').toString().trim();
    final isSerieFlag = r['is_serie'] == true;
    final chaveSegura = rawChave.isNotEmpty
        ? rawChave
        : ((tidParsed != null && tidParsed > 0)
            ? 'tmdb_${isSerieFlag ? 's' : 'm'}_$tidParsed'
            : 'tit_${isSerieFlag ? 's' : 'm'}_${normalizarTexto(titParsed)}');
    return ObraAgrupada(
      chaveGrupo: chaveSegura,
      tmdbId: tidParsed,
      titulo: titParsed,
      categoria: (r['categoria'] ?? 'Filme').toString(),
      genero: (r['genero'] ?? '').toString(),
      sinopse: (r['sinopse'] ?? '').toString(),
      capaUrl: _normalizarUrlImagem((r['capa_url'] ?? '').toString()),
      bannerUrl: _normalizarUrlImagem((r['banner_url'] ?? '').toString()),
      // [BLINDADO - ANO REAL VIEW MAT]
      ano: (() {
        var a = (r['ano'] ?? '').toString().trim();
        final m = RegExp(r'\((19\d{2}|20[0-2]\d)\)').firstMatch(titParsed);
        if (m != null && (a.isEmpty || a == '2026')) a = m.group(1)!;
        if (tidParsed == null && a == '2026') a = '';
        return a;
      })(),
      emDestaque: r['em_destaque'] == true,
      ordemDestaque: (r['ordem_destaque'] is num)
          ? (r['ordem_destaque'] as num).toInt()
          : 999,
      tags: tagsList,
      notaImdb: _parseNotaImdb(r['nota_imdb'] ?? r['nota'] ?? r['vote_average']),
      visualizacoes: (r['visualizacoes'] is num)
          ? (r['visualizacoes'] as num).toInt()
          : 0,
      fontes: const [],
      totalFontes:
          (r['total_fontes'] is num) ? (r['total_fontes'] as num).toInt() : 1,
      maxTemporada: (r['max_temporada'] is num)
          ? (r['max_temporada'] as num).toInt()
          : 1,
      maxEpisodio:
          (r['max_episodio'] is num) ? (r['max_episodio'] as num).toInt() : 0,
      isSerieFlag: r['is_serie'] == true,
    );
  }


  static Future<void> _enriquecerNotasDoCache(List<ObraAgrupada> obras) async {
    final semNota = obras.where((o) => o.notaImdb <= 0.0).toList();
    if (semNota.isEmpty) return;
    try {
      final uri = Uri.parse(
        '$vpsDbUrl/notas_tmdb');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return;
      final rows = jsonDecode(res.body);
      if (rows is! List) return;

      final porId = <int, double>{};
      final porTitulo = <String, double>{};
      for (final r in rows) {
        if (r is! Map) continue;
        final n = _parseNotaImdb(r['nota_imdb'] ?? r['vote_average']);
        if (n <= 0) continue;
        final tid = (r['tmdb_id'] is num) ? (r['tmdb_id'] as num).toInt() : int.tryParse('${r['tmdb_id'] ?? ''}') ?? 0;
        if (tid > 0) porId[tid] = n;
        final tit = (r['titulo'] ?? '').toString().toLowerCase().trim();
        if (tit.isNotEmpty) porTitulo[tit] = n;
      }

      for (int i = 0; i < obras.length; i++) {
        final o = obras[i];
        if (o.notaImdb > 0) continue;
        double nota = 0.0;
        final tidObra = o.tmdbId ?? 0;
        if (tidObra > 0 && porId.containsKey(tidObra)) {
          nota = porId[tidObra]!;
        } else {
          final k = o.titulo.toLowerCase().trim();
          if (porTitulo.containsKey(k)) nota = porTitulo[k]!;
        }
        if (nota > 0) {
          obras[i] = ObraAgrupada(
            chaveGrupo: o.chaveGrupo,
            tmdbId: o.tmdbId,
            titulo: o.titulo,
            tituloOriginal: o.tituloOriginal,
            categoria: o.categoria,
            genero: o.genero,
            sinopse: o.sinopse,
            capaUrl: o.capaUrl,
            bannerUrl: o.bannerUrl,
            ano: o.ano,
            pais: o.pais,
            diretor: o.diretor,
            elenco: o.elenco,
            aberturaSegundos: o.aberturaSegundos,
            emDestaque: o.emDestaque,
            ordemDestaque: o.ordemDestaque,
            tags: o.tags,
            notaImdb: nota,
            visualizacoes: o.visualizacoes,
            fontes: o.fontes,
            totalFontes: o.totalFontes,
            maxTemporada: o.maxTemporada,
            maxEpisodio: o.maxEpisodio,
            isSerieFlag: o.isSerieFlag,
            imdbIdReal: o.imdbIdReal,
          );
        }
      }
    } catch (_) {}
  }

  static final Map<String, Set<int>> _cachePlataformaIds = {};
  static final Map<String, Set<String>> _cachePlataformaTitulos = {};

  // [BLINDADO - PLATAFORMAS OFICIAIS] Match exato por TMDB ID ou titulo oficial da plataforma (sem mistura).
  static Future<List<ObraAgrupada>> filtrarPorPlataformaOficial(
    String plataforma,
    List<ObraAgrupada> catalogoCompleto,
  ) async {
    final chave = plataforma.trim().toLowerCase();
    if (!_cachePlataformaIds.containsKey(chave)) {
      try {
        final uri = Uri.parse(
          "https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/provider-ids?plataforma=${Uri.encodeQueryComponent(chave)}",
        );
        final resp = await http.get(uri).timeout(const Duration(seconds: 20));
        if (resp.statusCode == 200) {
          final data = jsonDecode(utf8.decode(resp.bodyBytes));
          final ids = (data["tmdb_ids"] as List? ?? [])
              .map((e) => int.tryParse("$e") ?? 0)
              .where((e) => e > 0)
              .toSet();
          final tits = (data["titulos"] as List? ?? [])
              .map((e) => normalizarTexto(e.toString()).replaceAll(RegExp(r"[^a-z0-9]"), ""))
              .where((e) => e.length >= 3)
              .toSet();
          if (ids.isNotEmpty || tits.isNotEmpty) {
            _cachePlataformaIds[chave] = ids;
            _cachePlataformaTitulos[chave] = tits;
          }
        }
      } catch (_) {}
    }

    // [BLINDADO - CATALOGO PLATAFORMAS TMDB BR NUVEM] Busca ate 240 titulos oficiais BR (populares + lancamentos) via Render com cache 6h.
    if (!_cachePlataformaIds.containsKey(chave) && chave != "espn") {
      try {
        final slugPlat = chave.replaceAll(RegExp(r'[^a-z0-9+]'), '');
        final rBe = await http.get(
          Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/plataforma/$slugPlat'),
        ).timeout(const Duration(seconds: 10));
        if (rBe.statusCode == 200) {
          final dec = jsonDecode(utf8.decode(rBe.bodyBytes));
          if (dec is Map && dec['ok'] == true) {
            final ids = <int>{};
            final tits = <String>{};
            for (final idRaw in (dec['tmdb_ids'] as List? ?? const [])) {
              final idInt = int.tryParse('$idRaw');
              if (idInt != null && idInt > 0) ids.add(idInt);
            }
            for (final it in (dec['itens'] as List? ?? const [])) {
              if (it is Map) {
                for (final kTit in ['titulo', 'titulo_original']) {
                  final rawT = (it[kTit] ?? '').toString().replaceAll(RegExp(r'\s*\(\d{4}\)|\s*\[[^\]]+\]'), '');
                  final tn = normalizarTexto(rawT).replaceAll(RegExp(r'[^a-z0-9]'), '');
                  if (tn.length >= 3) tits.add(tn);
                }
              }
            }
            if (ids.isNotEmpty || tits.isNotEmpty) {
              _cachePlataformaIds[chave] = ids;
              _cachePlataformaTitulos[chave] = tits;
            }
          }
        }
      } catch (_) {}
    }

    if (!_cachePlataformaIds.containsKey(chave) && tmdbApiKey.isNotEmpty) {
      const provMap = {
        "netflix": "8",
        "prime video": "119",
        "hbo max": "1899|384",
        "disney+": "337",
        "telecine": "227|683|307",
      };
      final prov = provMap[chave];
      if (prov != null) {
        final ids = <int>{};
        final tits = <String>{};
        try {
          final futs = <Future<http.Response>>[];
          for (final mt in ["movie", "tv"]) {
            for (int pg = 1; pg <= 5; pg++) {
              futs.add(http.get(Uri.parse(
                "https://api.themoviedb.org/3/discover/$mt?api_key=$tmdbApiKey&language=pt-BR&watch_region=BR&with_watch_providers=$prov&sort_by=popularity.desc&page=$pg",
              )).timeout(const Duration(seconds: 8)));
            }
          }
          final resps = await Future.wait(futs);
          for (final r in resps) {
            if (r.statusCode != 200) continue;
            final list = (jsonDecode(utf8.decode(r.bodyBytes))["results"] as List?) ?? [];
            for (final it in list) {
              if (it["id"] is int) ids.add(it["id"] as int);
              final tn = normalizarTexto((it["title"] ?? it["name"] ?? "").toString()).replaceAll(RegExp(r"[^a-z0-9]"), "");
              if (tn.length >= 3) tits.add(tn);
            }
          }
          if (ids.isNotEmpty || tits.isNotEmpty) {
            _cachePlataformaIds[chave] = ids;
            _cachePlataformaTitulos[chave] = tits;
          }
        } catch (_) {}
      }
    }

    final idsPlat = _cachePlataformaIds[chave] ?? const <int>{};
    final titsPlat = _cachePlataformaTitulos[chave] ?? const <String>{};
    final vistos = <String>{};
    final out = <ObraAgrupada>[];

    // [BLINDADO - HUB ESPN NUVEM MAT] Carrega todos os canais e programas ESPN direto da catalogo_agrupado_mat.
    final fonteBusca = <ObraAgrupada>[...catalogoCompleto];
    if (chave.contains("espn")||chave.contains("premiere")||chave.contains("sportv")) { final tm=chave.contains("espn")?"espn":(chave.contains("premiere")?"premiere":"sportv"); fonteBusca.addAll(await UsuarioAcessoService.buscarCanaisNuvemPorTermos(chave.contains("espn")?["espn"]:["premiere","sportv"])); fonteBusca.addAll(await _buscarVpsAgrupado(q: tm, limit: 80)); }
    if (idsPlat.isNotEmpty && chave != "espn") {
      try {
        final key = await getAnonKey();
        final idList = idsPlat.toList();
        final futsMat = <Future<http.Response>>[];
        for (int i = 0; i < idList.length; i += 80) {
          final lote = idList.sublist(i, (i + 80).clamp(0, idList.length)).join(',');
          futsMat.add(http.get(
            Uri.parse('$vpsDbUrl/catalogo_agrupado?tmdb_ids=$lote&limit=200'),
          ).timeout(const Duration(seconds: 8)));
        }
        final resMat = await Future.wait(futsMat);
        for (final rm in resMat) {
          if (rm.statusCode == 200 || rm.statusCode == 206) {
            final rows = jsonDecode(utf8.decode(rm.bodyBytes));
            if (rows is List) {
              for (final e in rows) {
                if (e is Map) {
                  final oMat = _obraFromVpsRow(Map<String, dynamic>.from(e));
                  if (!ehConteudoAdulto(oMat.titulo, oMat.genero, oMat.categoria)) {
                    fonteBusca.add(oMat);
                  }
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    for (final o in fonteBusca) {
      final ehCE = chave=="espn"||chave.contains("premiere")||chave.contains("sportv");
      if (o.isTvAoVivo && !ehCE) continue;
      if (ehEventoEsportivo(o) && !ehCE) continue;

      bool pertence = (chave.contains("espn")&&normalizarTexto("${o.titulo} ${o.genero} ${o.categoria}").contains("espn"))||((chave.contains("premiere")||chave.contains("sportv"))&&(normalizarTexto(o.titulo).contains("premiere")||normalizarTexto(o.titulo).contains("sportv")));
      if (o.tmdbId != null && o.tmdbId! > 0 && idsPlat.contains(o.tmdbId)) {
        pertence = true;
      } else {
        final titChave = normalizarTexto(o.titulo.replaceAll(RegExp(r"\s*\(\d{4}\)|\s*\[[^\]]+\]"), "")).replaceAll(RegExp(r"[^a-z0-9]"), "");
        final origChave = normalizarTexto(o.tituloOriginal).replaceAll(RegExp(r"[^a-z0-9]"), "");
        if ((titChave.length >= 3 && titsPlat.contains(titChave)) ||
            (origChave.length >= 3 && titsPlat.contains(origChave))) {
          pertence = true;
        }
      }

      if (!pertence && idsPlat.isEmpty && titsPlat.isEmpty) {
        final tagsNorm = normalizarTexto(o.tags.join(" "));
        if (chave == "netflix") pertence = tagsNorm.contains("netflix");
        if (chave == "prime video") pertence = tagsNorm.contains("prime video") || tagsNorm.contains("amazon prime");
        if (chave == "hbo max") pertence = tagsNorm.contains("hbo");
        if (chave == "disney+") pertence = tagsNorm.contains("disney") || tagsNorm.contains("pixar") || tagsNorm.contains("marvel") || tagsNorm.contains("star wars");
        if (chave == "telecine") pertence = tagsNorm.contains("telecine");
      }

      if (pertence) {
        final dedupKey = (o.tmdbId != null && o.tmdbId! > 0)
            ? "tmdb_${o.tmdbId}_${o.isSerie}"
            : normalizarTexto(o.titulo).replaceAll(RegExp(r"[^a-z0-9]"), "");
        if (dedupKey.isNotEmpty && vistos.add(dedupKey)) {
          out.add(o);
        }
      }
    }

    // [BLINDADO - PLATAFORMA COMPLETA M3U USUARIO VPS] Cruza automaticamente lista M3U do usuario na VPS.
    if (UsuarioAcessoService.acessoValido &&
        UsuarioAcessoService.codigoAtual.isNotEmpty &&
        chave != "espn" &&
        !chave.contains("premiere") &&
        !chave.contains("sportv")) {
      try {
        final uPlat = Uri.parse(
          "$vpsDbUrl/acesso/plataforma?codigo=${Uri.encodeQueryComponent(UsuarioAcessoService.codigoAtual)}&plataforma=${Uri.encodeQueryComponent(chave)}&limit=300",
        );
        final rPlat = await http.get(uPlat).timeout(const Duration(seconds: 12));
        if (rPlat.statusCode == 200) {
          final rowsPlat = jsonDecode(utf8.decode(rPlat.bodyBytes));
          if (rowsPlat is List) {
            final titulosVistos = out
                .map((x) => normalizarTexto(x.titulo).replaceAll(RegExp(r"[^a-z0-9]"), ""))
                .toSet();
            final regEp = RegExp(
              r"\s*(S\d{1,2}\s*E\d{1,3}|EP\s*\d{1,3}|TEMPORADA\s*\d{1,2}).*$",
              caseSensitive: false,
            );
            for (final m in rowsPlat) {
              if (m is! Map) continue;
              final titRaw = (m["titulo"] ?? "").toString().trim();
              final titLimpo = titRaw.replaceAll(regEp, "").trim();
              final cat = (m["categoria"] ?? "").toString().trim();
              final uStr = (m["url_stream"] ?? "").toString().trim();
              if (titLimpo.isEmpty || uStr.isEmpty) continue;
              if (ehConteudoAdulto(titLimpo, cat, cat)) continue;
              final titCh = normalizarTexto(titLimpo).replaceAll(RegExp(r"[^a-z0-9]"), "");
              if (titCh.isEmpty || !titulosVistos.add(titCh)) continue;
              final lg = (m["logo"] ?? "").toString().trim();
              final ehS = (m["eh_serie"] ?? 0) == 1;
              final tidM = int.tryParse("${m['tmdb_id'] ?? ''}");
              out.add(ObraAgrupada(
                chaveGrupo: "usr_plat_${ehS ? 's' : 'f'}_$titCh",
                tmdbId: (tidM != null && tidM > 0) ? tidM : null,
                titulo: titLimpo,
                tituloOriginal: titLimpo,
                categoria: ehS ? "Série" : "Filme",
                genero: (m["genero"] ?? "").toString().trim(),
                sinopse: "",
                capaUrl: lg,
                bannerUrl: lg,
                ano: (m["ano"] ?? "2025").toString().trim().isNotEmpty ? (m["ano"] ?? "2025").toString().trim() : "2025",
                notaImdb: double.tryParse("${m["nota_imdb"] ?? 0}") ?? 0.0,
                isSerieFlag: ehS,
                fontes: [
                  FonteMidia(
                    id: "usr_plat_0",
                    titulo: titRaw,
                    categoria: cat,
                    urlStream: uStr,
                    urlStreamBackup: "",
                    formato: uStr.contains(".m3u8") ? "m3u8" : (uStr.contains(".mp4") ? "mp4" : "ts"),
                    resolucao: "HD",
                    tipoAudio: "Dublado",
                    idiomasAudio: const ["PT"],
                    headers: const {"User-Agent": "VLC/3.0.18 LibVLC/3.0.18"},
                  ),
                ],
              ));
            }
          }
        }
      } catch (_) {}
    }

    // [BLINDADO - LANCAMENTOS PLATAFORMA NO TOPO] Mesma classificacao do catalogo principal (hoje/semana/mes -> ano DESC -> IMDb DESC).
    if (_itensTendenciasTmdb.isEmpty) {
      await sincronizarTendenciasTmdb();
    }
    out.sort(compararRelevanciaCatalogo);
    return out;
  }

  // [BLINDADO - PAGINACAO INFINITA NUVEM MAT] Paginacao real 60 em 60 direto na catalogo_agrupado_mat.
  static Future<Map<String, dynamic>> carregarPaginaCatalogoNuvem({
    required String aba,
    String genero = 'Todos',
    String ordenacao = 'lancamentos',
    int offset = 0,
    int limit = 60,
  }) async {
    final ck = '${aba.toLowerCase()}|${genero.toLowerCase()}|$ordenacao|$offset|$limit';
    final hitTs = _cachePaginasTs[ck];
    if (hitTs != null && DateTime.now().difference(hitTs).inSeconds < 180 && _cachePaginasNuvem.containsKey(ck)) {
      return Map.from(_cachePaginasNuvem[ck] as Map).cast();
    }
    Map _savePag(Map out) {
      if ((out['itens'] as List).isNotEmpty) {
        if (_cachePaginasNuvem.length >= 8) {
          final k0 = _cachePaginasNuvem.keys.first;
          _cachePaginasNuvem.remove(k0);
          _cachePaginasTs.remove(k0);
        }
        _cachePaginasNuvem[ck] = out;
        _cachePaginasTs[ck] = DateTime.now();
      }
      return out;
    }
    try {
      final key = await getAnonKey();
      final a = aba.toLowerCase().trim();
      final filtros = <String>[];
      if (a.contains('filme')) {
        filtros.add('is_serie=eq.false');
        filtros.add('categoria=not.ilike.*tv*');
        filtros.add('categoria=not.ilike.*anime*');
      } else if (a.contains('série') || a.contains('serie')) {
        filtros.add('is_serie=eq.true');
        filtros.add('categoria=not.ilike.*anime*');
      } else if (a.contains('anime')) {
        filtros.add('categoria=eq.Anime');
      } else if (a.contains('kid') || a.contains('infantil')) {
        filtros.add('or=(categoria.ilike.*kid*,categoria.ilike.*infantil*,genero.ilike.*anima*,genero.ilike.*fam*)');
      } else if (a.contains('sport')) {
        filtros.add('categoria=ilike.*tv*'); filtros.add('is_serie=eq.false'); filtros.add('or=(genero.ilike.*esport*,genero.ilike.*sport*,titulo.ilike.*espn*,titulo.ilike.*sportv*,titulo.ilike.*premiere*,titulo.ilike.*combate*,titulo.ilike.*caze tv*,titulo.ilike.*cazetv*,titulo.ilike.*cazé*,titulo.ilike.*band*sport*)');
      } else if (a == 'tv' || a.contains('tv ao vivo')) {
        filtros.add('categoria=ilike.*tv*');
      }

      // [BLINDADO - FILTRO GENERO E TV NUVEM] Suporta categorias reais de TV, Sports e generos VOD na catalogo_agrupado_mat.
      final g = genero.trim();
      final gNorm = normalizarTexto(g);
      if (g.isNotEmpty && g != 'Todos' && g != 'Filmes' && g != 'Séries') {
        if (a == 'tv' || a.contains('tv ao vivo')) {
          if (gNorm.contains('aberto')) {
            filtros.add('or=(titulo.ilike.*globo*,titulo.ilike.*sbt*,titulo.ilike.*record*,titulo.ilike.*band*,titulo.ilike.*rede*tv*,titulo.ilike.*cultura*,genero.ilike.*aberto*)');
          } else if (gNorm.contains('esporte')) {
            filtros.add('or=(titulo.ilike.*espn*,titulo.ilike.*sportv*,titulo.ilike.*premiere*,titulo.ilike.*combate*,titulo.ilike.*caze*,titulo.ilike.*band*sport*,titulo.ilike.*fox*sport*,genero.ilike.*esport*,genero.ilike.*sport*)');
          } else if (gNorm.contains('filme') || gNorm.contains('serie')) {
            filtros.add('or=(titulo.ilike.*hbo*,titulo.ilike.*telecine*,titulo.ilike.*megapix*,titulo.ilike.*tnt*,titulo.ilike.*warner*,titulo.ilike.*axn*,titulo.ilike.*sony*,titulo.ilike.*universal*,titulo.ilike.*paramount*,titulo.ilike.*cinemax*,titulo.ilike.*star*,genero.ilike.*filme*,genero.ilike.*serie*)');
          } else if (gNorm.contains('noticia')) {
            filtros.add('or=(titulo.ilike.*news*,titulo.ilike.*cnn*,titulo.ilike.*jovem*pan*,titulo.ilike.*bandnews*,titulo.ilike.*record*news*,genero.ilike.*notic*)');
          } else if (gNorm.contains('infantil')) {
            filtros.add('or=(titulo.ilike.*cartoon*,titulo.ilike.*disney*,titulo.ilike.*nick*,titulo.ilike.*gloob*,titulo.ilike.*discovery*kids*,titulo.ilike.*kids*,genero.ilike.*infantil*,genero.ilike.*kids*)');
          } else if (gNorm.contains('document')) {
            filtros.add('or=(titulo.ilike.*discovery*,titulo.ilike.*history*,titulo.ilike.*nat*geo*,titulo.ilike.*national*,titulo.ilike.*animal*planet*,genero.ilike.*document*)');
          } else if (gNorm.contains('variedade')) {
            filtros.add('or=(titulo.ilike.*multishow*,titulo.ilike.*gnt*,titulo.ilike.*viva*,titulo.ilike.*tlc*,titulo.ilike.*mtv*,titulo.ilike.*bis*,titulo.ilike.*off*,genero.ilike.*variedad*)');
          } else if (gNorm.contains('24h')) {
            filtros.add('or=(titulo.ilike.*24h*,genero.ilike.*24h*,categoria.ilike.*24h*)');
          } else {
            filtros.add('or=(genero.ilike.*${Uri.encodeQueryComponent(g)}*,titulo.ilike.*${Uri.encodeQueryComponent(g)}*)');
          }
        } else if (a.contains('sport')) {
          if (gNorm.contains('premiere')) {
            filtros.add('titulo=ilike.*premiere*');
          } else if (gNorm.contains('sportv')) {
            filtros.add('titulo=ilike.*sportv*');
          } else if (gNorm.contains('espn')) {
            filtros.add('titulo=ilike.*espn*');
          } else if (gNorm.contains('combate')) {
            filtros.add('titulo=ilike.*combate*');
          } else if (gNorm.contains('caze')) {
            filtros.add('or=(titulo.ilike.*caze tv*,titulo.ilike.*cazetv*,titulo.ilike.*cazé*)');
          } else if (gNorm.contains('hbo') || gNorm.contains('max')) {
            filtros.add('or=(titulo.ilike.*hbo*,titulo.ilike.*max*)');
          } else if (gNorm.contains('tnt')) {
            filtros.add('titulo=ilike.*tnt*');
          } else {
            filtros.add('or=(titulo.ilike.*band*sport*,titulo.ilike.*fox*sport*,titulo.ilike.*dazn*,titulo.ilike.*nba*,titulo.ilike.*tnt*sport*,titulo.ilike.*hbo*sport*,titulo.ilike.*ufc*,titulo.ilike.*sport*,titulo.ilike.*nosso*futebol*)');
          }
        } else {
          filtros.add('genero=ilike.*${Uri.encodeQueryComponent(g)}*');
        }
      }

      // [BLINDADO - TENDENCIAS TMDB TOPO FILMES E SERIES]
      String orderParam = 'ano.desc.nullslast,nota_imdb.desc.nullslast';
      if (ordenacao == 'nota') {
        orderParam = 'nota_imdb.desc.nullslast,ano.desc.nullslast';
      } else if (ordenacao == 'az') {
        orderParam = 'titulo.asc';
      }

      final qStr = filtros.isNotEmpty ? '&${filtros.join('&')}' : '';
      final vpsFut = _buscarVpsAgrupado(aba: aba, genero: g, offset: offset, limit: limit);
      // [BLINDADO - CATALOGO NUVEM COM M3U USUARIO E REPORT VPS]
      List<String> tvT(String gn){
        if(gn.contains('aberto'))return['globo','sbt','record','band','rede tv','cultura'];
        if(gn.contains('esporte'))return['espn','sportv','premiere','combate','caze','band sports'];
        if(gn.contains('filme')||gn.contains('serie'))return['hbo','telecine','megapix','tnt','warner','axn','sony','universal','paramount','cinemax','star'];
        if(gn.contains('noticia'))return['news','cnn','jovem pan','bandnews','record news'];
        if(gn.contains('infantil'))return['cartoon','disney','nick','gloob','discovery kids','kids'];
        if(gn.contains('document'))return['discovery','history','nat geo','national','animal planet'];
        if(gn.contains('variedade'))return['multishow','gnt','viva','tlc','mtv','bis','off'];
        return[gn.contains('24h')?'24h':g];
      }
      final ehTv=a=='tv'||a.contains('tv ao vivo');
      final uOk=UsuarioAcessoService.acessoValido&&UsuarioAcessoService.codigoAtual.isNotEmpty;
      final ehSp=a.contains('sport'); // [BLINDADO - ROLAGEM INFINITA SUBABAS GENEROS VPS]
      final usrCatFut = ehTv ? (g == 'Todos' ? UsuarioAcessoService.carregarCatalogoUsuarioVps(aba, offset: offset, limit: limit) : UsuarioAcessoService.buscarCanaisNuvemPorTermos(tvT(gNorm))) : UsuarioAcessoService.carregarCatalogoUsuarioVps(aba, genero: g, offset: offset, limit: limit);
      final lista = <ObraAgrupada>[];int total = 0;
      // [BLINDADO - NUVEM SEM COUNT EXACT 500] [BLINDADO - ESPORTES SEM FILMES E HUB ESPN VPS]
      if (true) {
        final usrCatItens = await usrCatFut;
        if (usrCatItens.isNotEmpty) {
          final vistosU = lista.map((x) => normalizarTexto(x.titulo)).toSet();
          final novosU = usrCatItens.where((v) => vistosU.add(normalizarTexto(v.titulo))).toList();
          if (novosU.isNotEmpty) lista.insertAll(0, novosU.cast());
        }
        if (true) { // [BLINDADO - ROLAGEM INFINITA CATALOGO COMPLETO VPS]
          final vpsItens = await vpsFut;
          if (vpsItens.isNotEmpty) {
            final vistos = lista.map((x) => normalizarTexto(x.titulo)).toSet();
            final novos = vpsItens.where((v) => vistos.add(normalizarTexto(v.titulo))).toList();
            if (novos.isNotEmpty) lista.insertAll(0, novos);
          }
          if (a.contains('sport')) {
            final gN = normalizarTexto(g);
            final termosUsr = (gN.contains('hbo') || gN.contains('max')) ? ['hbo', 'max', 'hbomax'] : (gN.contains('tnt') ? ['tnt', 'tnt sports'] : <String>[]);
            if (termosUsr.isNotEmpty) {
              final usrItens = await UsuarioAcessoService.buscarCanaisNuvemPorTermos(termosUsr);
              if (usrItens.isNotEmpty) {
                final vistos = lista.map((x) => normalizarTexto(x.titulo)).toSet();
                final novos = usrItens.where((v) => vistos.add(normalizarTexto(v.titulo))).toList();
                if (novos.isNotEmpty) lista.insertAll(0, novos);
              }
            }
          }
        }
        // Na pagina 0 de Filmes/Series em lancamentos, garante Tendencias TMDB no topo
        if (offset == 0 && g == 'Todos' && ordenacao == 'lancamentos' && (a.contains('filme') || a.contains('série') || a.contains('serie'))) {
          final ehS = a.contains('série') || a.contains('serie');
          // [BLINDADO - TENDENCIAS SEMPRE GARANTIDAS NA NUVEM] Carrega /tmdb/trending mesmo se abriu via cache instantaneo.
          if (_itensTendenciasTmdb.isEmpty) {
            await sincronizarTendenciasTmdb();
          }
          final tend = <ObraAgrupada>[];
          _mesclarTendenciasEmBreve(tend);
          final tendFiltrado = tend.where((t) => ehS ? t.isSerie : !t.isSerie).toList()
            ..sort(compararRelevanciaCatalogo);
          // [BLINDADO - TENDENCIA PRESERVA LINKS REAIS] Prioriza obra real do catalogo sobre stub em_breve.
          final mapaReais = <String, ObraAgrupada>{};
          for (final r in [...lista, ...(_memoriaRapida ?? const <ObraAgrupada>[])]) {
            if (r.isSerie != ehS) continue;
            if (r.totalFontes > 0 || r.fontes.isNotEmpty) {
              if (r.tmdbId != null && r.tmdbId! > 0) mapaReais['id_${r.tmdbId}'] = r;
              final nt = normalizarTexto(r.titulo);
              if (nt.isNotEmpty) mapaReais['t_$nt'] = r;
            }
          }
          final vistos = <String>{};
          final unificado = <ObraAgrupada>[];
          for (final item in [...tendFiltrado, ...lista]) {
            final real = (item.tmdbId != null && item.tmdbId! > 0 ? mapaReais['id_${item.tmdbId}'] : null) ??
                mapaReais['t_${normalizarTexto(item.titulo)}'];
            final escolhido = (real != null && item.totalFontes == 0 && item.fontes.isEmpty) ? real : item;
            final k = (escolhido.tmdbId != null && escolhido.tmdbId! > 0)
                ? 'id_${escolhido.tmdbId}_${escolhido.isSerie}'
                : normalizarTexto(escolhido.titulo);
            if (k.isNotEmpty && vistos.add(k)) unificado.add(escolhido);
          }
          final totEst = total > unificado.length ? total : (lista.length >= limit ? offset + limit + 60 : offset + unificado.length);
          return _savePag({'itens': _dedupObras(unificado), 'total': totEst}).cast();
        }
        final totEst2 = total > lista.length ? total : (lista.length >= limit ? offset + limit + 60 : offset + lista.length);
        return _savePag({'itens': _dedupObras(lista), 'total': totEst2}).cast();
      }
    } catch (e) { print('[VPS] carregarPaginaCatalogoNuvem erro: $e'); }
    return {'itens': <ObraAgrupada>[], 'total': 0};
  }

  // [BLINDADO - CACHE TMDB VAZIA SEM REDE] Consulta 1 linha para saber se ha cache a aplicar.
  static Future<int> _contarCacheTmdb() async {
    try {
      final key = await getAnonKey();
      final uri = Uri.parse('$vpsDbUrl/health');
      final res = await http.get(uri, headers: {'apikey': key, 'Authorization': 'Bearer ' + key}).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return 1;
      final row = jsonDecode(utf8.decode(res.bodyBytes));
      if (row is List && row.isEmpty) return 0;
      return 1;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> _enriquecerNotasEmSegundoPlano(List<ObraAgrupada> obras) async {
    final semNota = obras.where((o) => o.notaImdb <= 0.0 && !o.isTvAoVivo).toList();
    if (semNota.isEmpty) return;

    // [BLINDADO - THROTTLE SYNC NOTAS 6H] Evita acordar o backend a cada abertura do app.
    try {
      final prefsSync = await SharedPreferences.getInstance();
      final agoraMs = DateTime.now().millisecondsSinceEpoch;
      final ultimoMs = prefsSync.getInt('cinemax_last_sync_notas_ms') ?? 0;
      if (agoraMs - ultimoMs >= 21600000) {
        await prefsSync.setInt('cinemax_last_sync_notas_ms', agoraMs);
        // sync notas via VPS
      }
    } catch (_) {}

    try {
          // [BLINDADO - CACHE TMDB VAZIA SEM REDE] Sem linhas na cache, nao ha o que enriquecer.
final key = await getAnonKey();
      final uri = Uri.parse(
        '$vpsDbUrl/notas_tmdb');
      final res = await http.get(uri
      ).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return;

      final rows = jsonDecode(utf8.decode(res.bodyBytes));
      if (rows is! List) return;

      final porId = <int, double>{};
      final porTitulo = <String, double>{};
      for (final r in rows) {
        if (r is! Map) continue;
        final n = _parseNotaImdb(r['nota_imdb'] ?? r['vote_average']);
        if (n <= 0) continue;
        final tid = (r['tmdb_id'] is num)
            ? (r['tmdb_id'] as num).toInt()
            : int.tryParse('${r['tmdb_id'] ?? ''}') ?? 0;
        if (tid > 0) porId[tid] = n;
        final tit = normalizarTexto((r['titulo'] ?? '').toString());
        if (tit.isNotEmpty) porTitulo[tit] = n;
      }

      bool atualizou = false;
      for (int i = 0; i < obras.length; i++) {
        final o = obras[i];
        if (o.notaImdb > 0) continue;
        double nota = 0.0;
        if ((o.tmdbId ?? 0) > 0 && porId.containsKey(o.tmdbId)) {
          nota = porId[o.tmdbId]!;
        } else {
          final k = normalizarTexto(o.titulo);
          if (porTitulo.containsKey(k)) nota = porTitulo[k]!;
        }
        if (nota > 0) {
          obras[i] = o.copyWith(notaImdb: nota);
          atualizou = true;
        }
      }
      if (atualizou) {
        catalogoAtualizadoNotifier.value++;
      }
    } catch (_) {}
  }

  // [BLINDADO - ESPELHO LEVE 3000] Carrega apenas 3000 obras principais + canais TV (busca completa continua na nuvem).
  static const String _prefCacheVitrine = 'cinemax_vitrine_cache_v3';

  static Future<void> _salvarCacheVitrineLocal(List<ObraAgrupada> obras) async {
    return; // Desativado: vitrine 100% na nuvem

    try {
      final prefs = await SharedPreferences.getInstance();
      // [BLINDADO - CACHE VITRINE COM TV E SPORTS] Inclui filmes/series + canais TV/Sports no boot instantaneo.
      final vodTop = obras.where((o) => !o.isTvAoVivo).take(80);
      final tvTop = obras.where((o) => o.isTvAoVivo).take(120);
      final amostra = [...vodTop, ...tvTop].map((o) => {
        'chave_grupo': o.chaveGrupo,
        'tmdb_id': o.tmdbId,
        'titulo': o.titulo,
        'categoria': o.categoria,
        'genero': o.genero,
        'sinopse': o.sinopse.length > 260 ? o.sinopse.substring(0, 260) : o.sinopse,
        'capa_url': o.capaUrl,
        'banner_url': o.bannerUrl,
        'ano': o.ano,
        'em_destaque': o.emDestaque,
        'ordem_destaque': o.ordemDestaque,
        'tags': o.tags,
        'nota_imdb': o.notaImdb,
        'total_fontes': o.totalFontes,
        'is_serie': o.isSerie,
      }).toList();
      // [BLINDADO - RAM PROVISORIA E IMG PROXY] sem dump vitrine no disco
      // await prefs.setString(_prefCacheVitrine, jsonEncode(amostra));
    } catch (_) {}
  }

  static Future<List<ObraAgrupada>> _lerCacheVitrineLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefCacheVitrine);
      if (raw == null || raw.isEmpty) return [];
      final dec = jsonDecode(raw);
      if (dec is! List) return [];
      final listaCache = dec.whereType<Map>().map((e) => _obraFromViewRow(Map<String, dynamic>.from(e))).toList();
      if (!listaCache.any((o) => o.isTvAoVivo)) return [];
      return listaCache;
    } catch (_) {
      return [];
    }
  }

  static Future<List<ObraAgrupada>> carregarCatalogoAgrupado({
    bool forcarRefresh = false,
    int limite = 240,
  }) async {
    // [BLINDADO - ESPELHO LEVE 3000]
    // [BLINDADO - SEM ORDER BY PESADO NA VIEW]
    if (!forcarRefresh && _memoriaRapida != null && _memoriaRapida!.isNotEmpty) {
      return List<ObraAgrupada>.from(_memoriaRapida!)..sort(compararRelevanciaCatalogo);
    }
    // [BLINDADO - BOOT INSTANTANEO CACHE VITRINE] Abre a vitrine em 0.2s e atualiza em segundo plano.
    if (!forcarRefresh && _memoriaRapida == null) {
      final cacheLocal = await _lerCacheVitrineLocal();
      if (cacheLocal.isNotEmpty) {
        _memoriaRapida = cacheLocal;
        Future.microtask(() async {
          try {
            final fresco = await carregarCatalogoAgrupado(forcarRefresh: true, limite: limite);
            if (fresco.isNotEmpty) catalogoAtualizadoNotifier.value++;
          } catch (_) {}
        });
        return cacheLocal;
      }
    }
    // [BLINDADO - FALLBACK COMPLETO 341K]
    // [BLINDADO - GARANTE CANAIS TV VIEW]
    // [BLINDADO - TV AO VIVO COMPLETO]
    // [BLINDADO - AGRUPAMENTO EM COMPUTE ISOLATE] 100% VPS.
    final resVps = await Future.wait([
      sincronizarTendenciasTmdb().then((_) => <ObraAgrupada>[]).catchError((_) => <ObraAgrupada>[]),
      UsuarioAcessoService.carregarCatalogoUsuarioVps('Filmes', limit: 60),
      UsuarioAcessoService.carregarCatalogoUsuarioVps('Séries', limit: 60),
      UsuarioAcessoService.carregarCatalogoUsuarioVps('TV ao Vivo', limit: 60),
      _buscarVpsAgrupado(limit: 120),
    ]);
    final agrupadoBruto = _dedupObras([...resVps[1], ...resVps[2], ...resVps[3], ...resVps[4]]);
    final agrupado = agrupadoBruto
        .where((o) => !ehConteudoAdulto(o.titulo, o.genero, o.categoria))
        .toList();
    _mesclarTendenciasEmBreve(agrupado);
    if (agrupado.isNotEmpty) {
      agrupado.sort(compararRelevanciaCatalogo);
      _memoriaRapida = agrupado;
      _salvarCacheVitrineLocal(agrupado);
      _enriquecerNotasEmSegundoPlano(agrupado);
    }
    return agrupado;
  }

  static Future<List<FonteMidia>> carregarFontesDaObra(ObraAgrupada obra) async {
    final rawRows = <Map<String, dynamic>>[];
    final tituloLimpo = obra.titulo
        .replaceAll(
          RegExp(
            r"[\|\-\[\(]?\s*((S|T)\s*\d{1,2}\s*[\|\-:\.\s]*E(P)?\s*\d{1,3}|TEMPORADA\s*\d{1,2}|EP(IS[OÓ]DIO)?\s*\d{1,3}).*$",
            caseSensitive: false,
          ),
          "",
        )
        .trim();

    Future<void> fetchVps(String q) async {
      try {
        final r = await http.get(Uri.parse("$vpsDbUrl/episodios?$q")).timeout(const Duration(seconds: 6));
        if (r.statusCode == 200) {
          final d = jsonDecode(utf8.decode(r.bodyBytes));
          if (d is List) for (final x in d) { if (x is Map) rawRows.add(Map<String, dynamic>.from(x)); }
        }
      } catch (_) {}
    }
    // [BLINDADO - FONTES CURINGA COMPLETO]
    // [BLINDADO - FONTES TV INDICE EQ]
    // [BLINDADO - BUSCA FONTES REAIS IGNORA EM BREVE]
    // [BLINDADO - BUSCA ORIGINAL VPS E LISTA M3U]
    final usrFut=UsuarioAcessoService.aguardarSeCarregando().then((_)=>UsuarioAcessoService.buscarFontesNaListaDoUsuario(obra));
    final vpsT=<Future<void>>[];
    if(obra.tmdbId!=null&&obra.tmdbId!>0)vpsT.add(fetchVps("tmdb_id=${obra.tmdbId}"));
    if(tituloLimpo.isNotEmpty){
      final tv=tituloLimpo.replaceAll(RegExp(r'\s*\(\d{4}\)$'),'').trim();
      final ev=Uri.encodeComponent(tv.isNotEmpty?tv:tituloLimpo);
      vpsT.addAll([fetchVps("serie_nome=$ev"),fetchVps("titulo=$ev")]);
    }
    final rp=await Future.wait([usrFut,Future.wait(vpsT)]);
    final usrPre=rp[0] as List<FonteMidia>;
    bool temLinkReal()=>rawRows.any((r)=>(r["url_stream"]??"").toString().trim().isNotEmpty);
    if(!temLinkReal()&&obra.tituloOriginal.trim().isNotEmpty&&obra.tituloOriginal.trim().toLowerCase()!=obra.titulo.trim().toLowerCase()){
      final eo=Uri.encodeComponent(obra.tituloOriginal.trim());
      await Future.wait([fetchVps("serie_nome=$eo"),fetchVps("titulo=$eo")]);
    }
    final seenIds = <String>{};
    final fontes = <FonteMidia>[];
    final rxSe = RegExp(
      r"(?:S|T)\s*(\d{1,2})\s*[\|\-:\.\s]*E(?:P)?\s*(\d{1,3})",
      caseSensitive: false,
    );
    final rxEpOnly = RegExp(
      r"(?:EP(?:IS[OÓ]DIO)?)\s*(\d{1,3})",
      caseSensitive: false,
    );

    final _catObra = obra.categoria.toLowerCase();
    final _ehFilmeCard = _catObra.contains("filme") && !_catObra.contains("sér") && !_catObra.contains("ser");
    String normTitFilme(String v) {
      var t = v.toLowerCase();
      t = t.replaceAll(RegExp(r'\(\d{4}\)|\[[^\]]*\]'), ' ');
      t = t.replaceAll('á','a').replaceAll('à','a').replaceAll('ã','a').replaceAll('â','a').replaceAll('é','e').replaceAll('ê','e').replaceAll('í','i').replaceAll('ó','o').replaceAll('ô','o').replaceAll('õ','o').replaceAll('ú','u').replaceAll('ç','c');
      return t.replaceAll(RegExp(r'[^a-z0-9]'), '');
    }
    for (final row in rawRows) {
      final id = (row["id"] ?? "").toString();
      if (id.isNotEmpty && !seenIds.add(id)) continue;
      final url = (row["url_stream"] ?? "").toString().trim();
      // [BLINDADO - FONTES GLOBAIS E LISTAS ISOLADAS] Banco central entrega apenas VPS/CDN/Torrent; listas vem do usuario.
      if (url.isEmpty || !ehLinkValido(url)) continue;

      final rowTitle = (row["titulo"] ?? "").toString();
      if (_ehFilmeCard) {
        final nr = normTitFilme(rowTitle);
        final nt = normTitFilme(tituloLimpo);
        final no = normTitFilme(obra.tituloOriginal);
        final okT = nt.isNotEmpty && (nr == nt || (nt.length >= 5 && nr.startsWith(nt)) || (nr.length >= 5 && nt.startsWith(nr)));
        final okO = no.isNotEmpty && (nr == no || (no.length >= 5 && nr.startsWith(no)) || (nr.length >= 5 && no.startsWith(nr)));
        if (nr.isNotEmpty && !okT && !okO) continue;
      }

      int? temp = row["temporada"] is num
          ? (row["temporada"] as num).toInt()
          : int.tryParse((row["temporada"] ?? "").toString());
      int? ep = row["episodio"] is num
          ? (row["episodio"] as num).toInt()
          : int.tryParse((row["episodio"] ?? "").toString());

      if (temp == null || ep == null) {
        final mSe = rxSe.firstMatch(rowTitle);
        if (mSe != null) {
          temp ??= int.tryParse(mSe.group(1) ?? "");
          ep ??= int.tryParse(mSe.group(2) ?? "");
        } else if (ep == null) {
          final mEp = rxEpOnly.firstMatch(rowTitle);
          if (mEp != null) {
            temp ??= 1;
            ep = int.tryParse(mEp.group(1) ?? "");
          }
        }
      }

      if (!obra.isSerie && !obra.isTvAoVivo) { final rCat = (row["categoria"] ?? "").toString().toLowerCase(); final rUrl = url.toLowerCase(); if ((temp != null && temp > 0) || (ep != null && ep > 0) || rCat.contains("serie") || rCat.contains("série") || rUrl.contains("/series/")) continue; }
      final normalizado = Map<String, dynamic>.from(row);
      if (temp != null) normalizado["temporada"] = temp;
      if (ep != null) normalizado["episodio"] = ep;
      fontes.add(FonteMidia.fromJson(normalizado));
    }

    final seenUrls = fontes.map((f) => f.urlStream).toSet();
    // [BLINDADO - PRESERVA FONTES PESSOAIS CANAIS AO VIVO]
    for (final f in obra.fontes) {
      if ((f.id.startsWith('u_') || f.id.startsWith('usr_') || obra.chaveGrupo.startsWith('usr_tv_')) && seenUrls.add(f.urlStream)) fontes.add(f);
    }
    for (final fu in usrPre) {
      if (!obra.isSerie && !obra.isTvAoVivo && ((fu.temporada ?? 0) > 0 || (fu.episodio ?? 0) > 0 || fu.urlStream.toLowerCase().contains("/series/"))) continue;
      if (seenUrls.add(fu.urlStream)) fontes.add(fu);
    }
    if (fontes.isEmpty && obra.isTvAoVivo) {
      final fb = UsuarioAcessoService.buscarCanalEsportivoNaLista(obra.titulo.replaceAll(RegExp(r'^.*?\|\s*'), ''));
      if (fb != null) {
        for (final f in fb.fontes) { if (seenUrls.add(f.urlStream)) fontes.add(f); }
      }
    }
    // [BLINDADO - PRIORIDADE M3U/TS SOBRE MAGNET] Prioriza links M3U/.ts da lista antes de magnet/torrent.
    int prioFonte(FonteMidia f) {
      final u = f.urlStream.trim().toLowerCase();
      final ehMag = u.startsWith('magnet:') || u.contains('.torrent') || u.contains('torrserver');
      if (!ehMag && (f.id.startsWith('usr_') || f.id.startsWith('u_'))) return 0;
      if (!ehMag) return 1;
      return 2;
    }
    // [BLINDADO - MAGNET APENAS RESERVA]
    fontes.sort((a, b) {
      final ma=(a.urlStream.toLowerCase().startsWith('magnet:')||a.urlStream.toLowerCase().endsWith('.torrent'))?1:0, mb=(b.urlStream.toLowerCase().startsWith('magnet:')||b.urlStream.toLowerCase().endsWith('.torrent'))?1:0;
      if(ma!=mb)return ma.compareTo(mb);
      final ta = a.temporada ?? 1;
      final tb = b.temporada ?? 1;
      if (ta != tb) return ta.compareTo(tb);
      final ea = a.episodio ?? 0;
      final eb = b.episodio ?? 0;
      if (ea != eb) return ea.compareTo(eb);
      final pa = prioFonte(a).compareTo(prioFonte(b));
      if (pa != 0) return pa;
      return a.titulo.compareTo(b.titulo);
    });
    return fontes;
  }
  static Future<void> registrarVisualizacao(String id) async { // [BLINDADO - SUPABASE SOMENTE LEITURA]
    try {
      final key = await getAnonKey();
      await http.post(
        Uri.parse('$vpsDbUrl/midia/incrementar'),
        headers: {
          'apikey': key,
          'Authorization': 'Bearer $key',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'media_id': id}),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // [BLINDADO - TMDB CAPA VIA RENDER] Recupera poster/banner via backend Render ou TMDB quando faltar capa.
  static Future<ObraAgrupada> enriquecerComTmdb(ObraAgrupada obra) async {
    if (obra.diretor.isNotEmpty &&
        obra.elenco.isNotEmpty &&
        obra.pais.isNotEmpty &&
        obra.capaUrl.isNotEmpty) {
      return obra;
    }
    final cacheKey = obra.chaveGrupo.trim().isNotEmpty
        ? obra.chaveGrupo.trim()
        : 'tmdb_${obra.isSerie ? 's' : 'm'}_${obra.tmdbId ?? normalizarTexto(obra.titulo)}';
    if (_cacheCreditosTmdb.containsKey(cacheKey)) {
      final c = _cacheCreditosTmdb[cacheKey]!;
      return obra.copyWith(
        tituloOriginal: c['tituloOriginal'],
        pais: c['pais'],
        diretor: c['diretor'],
        elenco: c['elenco'],
        sinopse: c['sinopse'],
        notaImdb: c['nota'],
        ano: (c['ano'] ?? '').toString(),
        // [BLINDADO - CACHE TMDB COM CAPA] Preserva capa e banner recuperados na 2a abertura.
        capaUrl: (c['capaUrl'] ?? '').toString().isNotEmpty ? c['capaUrl'].toString() : null,
        bannerUrl: (c['bannerUrl'] ?? '').toString().isNotEmpty ? c['bannerUrl'].toString() : null,
      );
    }

    try {
      final tipo = obra.isSerie ? 'tv' : 'movie';
      int? idTmdb = obra.tmdbId;

      // [BLINDADO - TMDB SEARCH PROXY RENDER] Busca tmdbId pelo backend Render quando tmdbApiKey nao estiver no APK.
      if (idTmdb == null) {
        final searchUri = tmdbApiKey.isNotEmpty
            ? Uri.parse('https://api.themoviedb.org/3/search/$tipo?api_key=$tmdbApiKey&language=pt-BR&query=${Uri.encodeQueryComponent(obra.titulo)}')
            : Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/search/$tipo?query=${Uri.encodeQueryComponent(obra.titulo)}');
        final sResp =
            await http.get(searchUri).timeout(const Duration(seconds: 6));
        if (sResp.statusCode == 200) {
          final results =
              (jsonDecode(utf8.decode(sResp.bodyBytes))['results'] as List?) ??
                  [];
          if (results.isNotEmpty) {
            idTmdb = results.first['id'] as int?;
          }
        }
      }

      // [BLINDADO - TMDB POSTER EXTRACT] Usa backend Render se tmdbApiKey estiver vazia no APK.
      if (idTmdb != null) {
        final detUri = tmdbApiKey.isNotEmpty
            ? Uri.parse('https://api.themoviedb.org/3/$tipo/$idTmdb?api_key=$tmdbApiKey&language=pt-BR&append_to_response=credits')
            : Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/details/$tipo/$idTmdb');
        final dResp =
            await http.get(detUri).timeout(const Duration(seconds: 7));
        if (dResp.statusCode == 200) {
          final data = jsonDecode(utf8.decode(dResp.bodyBytes));
          final dtLanc = (data['release_date'] ?? data['first_air_date'] ?? '').toString();
          final anoTmdb = dtLanc.length >= 4 ? dtLanc.substring(0, 4) : '';
          final orig =
              (data['original_title'] ?? data['original_name'] ?? '').toString();
          final countries = (data['production_countries'] as List?) ?? [];
          final paisNome = countries.isNotEmpty
              ? (countries.first['name'] ?? '').toString()
              : '';
          final credits = data['credits'] as Map<String, dynamic>? ?? {};
          final cast = (credits['cast'] as List?) ?? [];
          final crew = (credits['crew'] as List?) ?? [];

          final diretores = crew
              .where((c) => (c['job'] ?? '') == 'Director')
              .map((c) => (c['name'] ?? '').toString())
              .where((n) => n.isNotEmpty)
              .take(2)
              .join(', ');
          final criadores = ((data['created_by'] as List?) ?? [])
              .map((c) => (c['name'] ?? '').toString())
              .where((n) => n.isNotEmpty)
              .take(2)
              .join(', ');
          final elencoStr = cast
              .map((c) => (c['name'] ?? '').toString())
              .where((n) => n.isNotEmpty)
              .take(5)
              .join(', ');
          final sinopseTmdb = (data['overview'] ?? '').toString();
          final vote = (data['vote_average'] is num)
              ? (data['vote_average'] as num).toDouble()
              : 0.0;

          // [BLINDADO - TMDB POSTER COPY] Extrai poster_path e backdrop_path oficiais do TMDB.
          final posterP = (data['poster_path'] ?? '').toString();
          final backP = (data['backdrop_path'] ?? '').toString();
          final capaTmdb = posterP.isNotEmpty ? 'https://image.tmdb.org/t/p/w342$posterP' : '';
          final bannerTmdb = backP.isNotEmpty ? 'https://image.tmdb.org/t/p/w780$backP' : '';
          final info = {
            'tituloOriginal': orig,
            'pais': paisNome,
            'diretor': diretores.isNotEmpty ? diretores : criadores,
            'elenco': elencoStr,
            'sinopse': sinopseTmdb,
            'capaUrl': capaTmdb,
            'bannerUrl': bannerTmdb,
            'ano': anoTmdb,
            'nota': double.parse(vote.toStringAsFixed(1)),
          };
          if (_cacheCreditosTmdb.length > 80) {
            _cacheCreditosTmdb.remove(_cacheCreditosTmdb.keys.first);
          }
          _cacheCreditosTmdb[cacheKey] = info;
          return obra.copyWith(
            tituloOriginal: orig,
            pais: paisNome,
            diretor: info['diretor'] as String,
            elenco: elencoStr,
            sinopse: sinopseTmdb,
            capaUrl: capaTmdb,
            bannerUrl: bannerTmdb,
            ano: anoTmdb,
            notaImdb: info['nota'] as double,
          );
        }
      }
    } catch (_) {}
    return obra;
  }

  static Future<List<ObraAgrupada>> buscarComElencoEDiretores(
      String query, List<ObraAgrupada> catalogo) async {
    final qNorm = normalizarTexto(query.trim());
    if (qNorm.isEmpty) return [];

    final Map<String, ObraAgrupada> resultados = {};
    try {
      // [BLINDADO - BUSCA NA VIEW MATERIALIZADA]
      final resps = await Future.wait([_buscarVpsAgrupado(q: query.trim(), limit: 60), UsuarioAcessoService.buscarObrasNuvemUsuario(query.trim())]);
      for (final uo in resps[1]) resultados[uo.chaveGrupo] = uo;
      for (final vo in resps[0]) resultados[vo.chaveGrupo] = vo;
    } catch (_) {}

    for (final o in catalogo) {
      final tit = normalizarTexto(o.titulo);
      final orig = normalizarTexto(o.tituloOriginal);
      final dir = normalizarTexto(o.diretor);
      final el = normalizarTexto(o.elenco);
      final gen = normalizarTexto(o.genero);
      if (tit.contains(qNorm) ||
          orig.contains(qNorm) ||
          dir.contains(qNorm) ||
          el.contains(qNorm) ||
          gen.contains(qNorm)) {
        resultados[o.chaveGrupo] = o;
      }
    }

    if (qNorm.length >= 3 && tmdbApiKey.isNotEmpty) {
      try {
        final pUri = Uri.parse(
            'https://api.themoviedb.org/3/search/person?api_key=$tmdbApiKey&language=pt-BR&query=${Uri.encodeQueryComponent(query.trim())}');
        final resp = await http.get(pUri).timeout(const Duration(seconds: 5));
        if (resp.statusCode == 200) {
          final pessoas =
              (jsonDecode(utf8.decode(resp.bodyBytes))['results'] as List?) ??
                  [];
          final Set<int> idsRelacionados = {};
          final Set<String> titulosRelacionados = {};

          for (final p in pessoas.take(2)) {
            final known = (p['known_for'] as List?) ?? [];
            for (final k in known) {
              if (k['id'] is int) idsRelacionados.add(k['id']);
              final t1 = normalizarTexto((k['title'] ?? '').toString());
              final t2 = normalizarTexto((k['name'] ?? '').toString());
              if (t1.isNotEmpty) titulosRelacionados.add(t1);
              if (t2.isNotEmpty) titulosRelacionados.add(t2);
            }
          }

          for (final o in catalogo) {
            if ((o.tmdbId != null && idsRelacionados.contains(o.tmdbId)) ||
                titulosRelacionados.contains(normalizarTexto(o.titulo))) {
              resultados[o.chaveGrupo] = o;
            }
          }
        }
      } catch (_) {}
    }

    // [BLINDADO - DEDUP TITULO BUSCA MERGE] Evita card duplicado (ex: usr_vod_castle + tmdb_s_1419) e mescla fontes M3U na obra com capa.
    final unicos = <String, ObraAgrupada>{};
    for (final o in resultados.values) {
      final tLimpo = normalizarTexto(o.titulo.replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '').replaceAll(RegExp(r'\s+'), ' ').trim());
      final k = '${tLimpo}_${o.isTvAoVivo ? "tv" : (o.isSerie ? "s" : "m")}'; // [BLINDADO - DEDUP BUSCA SEM ANO E TAGS]
      if (!unicos.containsKey(k)) {
        unicos[k] = o;
      } else {
        final ant = unicos[k]!;
        final antTemMeta = ant.capaUrl.trim().isNotEmpty || (ant.tmdbId ?? 0) > 0;
        final novoTemMeta = o.capaUrl.trim().isNotEmpty || (o.tmdbId ?? 0) > 0;
        final base = (!antTemMeta && novoTemMeta) ? o : ant;
        final extra = identical(base, o) ? ant : o;
        final seenU = base.fontes.map((f) => f.urlStream).toSet();
        final mergedFontes = <FonteMidia>[...base.fontes, ...extra.fontes.where((f) => seenU.add(f.urlStream))];
        unicos[k] = base.copyWith(fontes: mergedFontes);
      }
    }
    // [BLINDADO - CAPA BUSCA AUTOMATICA] Preenche capa TMDB quando resultado de busca vier sem poster.
    final listaFinal = unicos.values.toList();
    final semCapa = <int>[];
    for (int i = 0; i < listaFinal.length && semCapa.length < 24; i++) {
      if (!listaFinal[i].isTvAoVivo && listaFinal[i].capaUrl.trim().isEmpty) semCapa.add(i);
    }
    if (semCapa.isNotEmpty) {
      try {
        final enr = await Future.wait(semCapa.map((i) => enriquecerComTmdb(listaFinal[i])));
        for (int j = 0; j < semCapa.length; j++) {
          listaFinal[semCapa[j]] = enr[j];
        }
      } catch (_) {}
    }
    return listaFinal;
  }

  static Future<List<ObraAgrupada>> carregarTop100Ranking({
    required String fonte,
    required String categoria,
    required List<ObraAgrupada> catalogoLocal,
  }) async {
    final isTv = categoria == 'Séries' || categoria == 'Anime';
    final endpoint = isTv ? 'tv' : 'movie';
    final sort = fonte == 'imdb'
        ? 'vote_average.desc&vote_count.gte=${isTv ? 400 : 1200}'
        : 'popularity.desc';

    String extraGenre = '';
    if (categoria == 'Kids') extraGenre = '&with_genres=10751,16';
    if (categoria == 'Anime') {
      extraGenre = '&with_genres=16&with_original_language=ja';
    }

    final Map<String, ObraAgrupada> mapaLocalPorTitulo = {};
    final Map<int, ObraAgrupada> mapaLocalPorId = {};
    for (final o in catalogoLocal) {
      mapaLocalPorTitulo[normalizarTexto(o.titulo)] = o;
      if (o.tmdbId != null) mapaLocalPorId[o.tmdbId!] = o;
    }

    final List<ObraAgrupada> ranking = [];
    if (tmdbApiKey.isNotEmpty) {
      try {
        final futures = List.generate(5, (idx) {
          final page = idx + 1;
          final uri = Uri.parse(
              'https://api.themoviedb.org/3/discover/$endpoint?api_key=$tmdbApiKey&language=pt-BR&sort_by=$sort$extraGenre&page=$page');
          return http.get(uri).timeout(const Duration(seconds: 8));
        });

        final responses = await Future.wait(futures);
        for (final resp in responses) {
          if (resp.statusCode != 200) continue;
          final results =
              (jsonDecode(utf8.decode(resp.bodyBytes))['results'] as List?) ??
                  [];
          for (final item in results) {
            if (ranking.length >= 100) break;
            final int? id = item['id'] is int ? item['id'] : null;
            final titulo =
                (item['title'] ?? item['name'] ?? 'Sem Título').toString();
            final normTit = normalizarTexto(titulo);

            if (id != null && mapaLocalPorId.containsKey(id)) {
              ranking.add(mapaLocalPorId[id]!);
              continue;
            }
            if (mapaLocalPorTitulo.containsKey(normTit)) {
              ranking.add(mapaLocalPorTitulo[normTit]!);
              continue;
            }

            final poster = (item['poster_path'] ?? '').toString();
            final backdrop = (item['backdrop_path'] ?? '').toString();
            final dataLanc =
                (item['release_date'] ?? item['first_air_date'] ?? '')
                    .toString();
            final ano = dataLanc.length >= 4 ? dataLanc.substring(0, 4) : '';
            final nota = (item['vote_average'] is num)
                ? double.parse((item['vote_average'] as num).toStringAsFixed(1))
                : 0.0;

            ranking.add(ObraAgrupada(
              chaveGrupo: 'rank_${fonte}_${categoria}_${id ?? ranking.length}',
              tmdbId: id,
              titulo: titulo,
              tituloOriginal:
                  (item['original_title'] ?? item['original_name'] ?? '')
                      .toString(),
              categoria: categoria,
              genero: categoria,
              sinopse: (item['overview'] ?? '').toString(),
              capaUrl: poster.isNotEmpty
                  ? 'https://image.tmdb.org/t/p/w500$poster'
                  : '',
              bannerUrl: backdrop.isNotEmpty
                  ? 'https://image.tmdb.org/t/p/w780$backdrop'
                  : '',
              ano: ano,
              emDestaque: false,
              ordemDestaque: ranking.length + 1,
              notaImdb: nota,
              fontes: const [],
            ));
          }
        }
      } catch (_) {}
    }

    if (ranking.isEmpty) {
      final fallback = catalogoLocal.where((o) {
        if (categoria == 'Filmes') return !o.isSerie;
        if (categoria == 'Séries') return o.isSerie;
        return normalizarTexto('${o.categoria} ${o.genero}')
            .contains(normalizarTexto(categoria));
      }).toList()
        ..sort((a, b) => b.notaImdb.compareTo(a.notaImdb));
      return fallback.take(100).toList();
    }

    return ranking;
  }

  static Future<void> reportarLinkQuebrado({
    required String fonteId,
    required String urlStream,
    required String titulo,
    required String erro,
  }) async {
    try {
      final bodyRep = jsonEncode({'fonte_id': fonteId, 'url_stream': urlStream, 'titulo': titulo, 'erro': erro});
      final hdrRep = {'Content-Type': 'application/json'};
      var okVps = false;
      try {
        final rv = await http.post(Uri.parse('$vpsDbUrl/catalog/reportar-quebrado'), headers: hdrRep, body: bodyRep).timeout(const Duration(seconds: 6));
        okVps = rv.statusCode < 500;
      } catch (_) {}
      
    } catch (_) {}
  }

}
