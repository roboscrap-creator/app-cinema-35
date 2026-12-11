import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/midia_model.dart' show ObraAgrupada;

class JogoAoVivoInfo {
  final String id;
  final String campeonato;
  final String timeCasa;
  final String escudoCasa;
  final String placarCasa;
  final String timeFora;
  final String escudoFora;
  final String placarFora;
  final String statusTexto;
  final bool aoVivo;
  final String emissora;
  final int prioridade;
  final DateTime? dataHora;
  final String canalExato;

  const JogoAoVivoInfo({
    required this.id,
    required this.campeonato,
    required this.timeCasa,
    required this.escudoCasa,
    required this.placarCasa,
    required this.timeFora,
    required this.escudoFora,
    required this.placarFora,
    required this.statusTexto,
    required this.aoVivo,
    required this.emissora,
    required this.prioridade,
    this.dataHora,
    this.canalExato = '',
  });

  String get tituloPartida => '$timeCasa x $timeFora';
}

class LiveSportsService {
  static bool ehCanalEsportivoAoVivo(ObraAgrupada o) {
    final tit = o.titulo.toLowerCase();
    final cat = o.categoria.toLowerCase();
    final gen = o.genero.toLowerCase();
    if (gen.contains('document') || cat.contains('filme') || cat.contains('série') || cat.contains('serie')) {
      return false;
    }
    final palavrasCanal = [
      'espn', 'sportv', 'premiere', 'combate', 'caze', 'cazétv',
      'band sports', 'bandsports', 'fox sports', 'tnt sports',
      'nosso futebol', 'paramount', 'dazn', 'ufc', 'nba', 'tv ao vivo'
    ];
    return cat.contains('tv') ||
        cat.contains('ao vivo') ||
        palavrasCanal.any((p) => tit.contains(p));
  }

  List<JogoAoVivoInfo> _fallbackGradeDoDia(DateTime agora) {
    final amanha = agora.add(const Duration(days: 1));
    return [
      JogoAoVivoInfo(
        id: 'fb_br_1',
        campeonato: 'Brasileirão Série A',
        timeCasa: 'Flamengo',
        escudoCasa: 'https://a.espncdn.com/i/teamlogos/soccer/500/819.png',
        placarCasa: '0',
        timeFora: 'Palmeiras',
        escudoFora: 'https://a.espncdn.com/i/teamlogos/soccer/500/2029.png',
        placarFora: '0',
        statusTexto: 'HOJE • 21:30',
        aoVivo: false,
        emissora: 'Premiere / Globo',
        prioridade: 95,
        dataHora: DateTime(agora.year, agora.month, agora.day, 21, 30),
      ),
      JogoAoVivoInfo(
        id: 'fb_br_2',
        campeonato: 'Libertadores',
        timeCasa: 'São Paulo',
        escudoCasa: 'https://a.espncdn.com/i/teamlogos/soccer/500/2026.png',
        placarCasa: '0',
        timeFora: 'River Plate',
        escudoFora: 'https://a.espncdn.com/i/teamlogos/soccer/500/16.png',
        placarFora: '0',
        statusTexto: 'HOJE • 21:30',
        aoVivo: false,
        emissora: 'ESPN / Disney+',
        prioridade: 92,
        dataHora: DateTime(agora.year, agora.month, agora.day, 21, 30),
      ),
      JogoAoVivoInfo(
        id: 'fb_eu_1',
        campeonato: 'Champions League',
        timeCasa: 'Real Madrid',
        escudoCasa: 'https://a.espncdn.com/i/teamlogos/soccer/500/86.png',
        placarCasa: '0',
        timeFora: 'Manchester City',
        escudoFora: 'https://a.espncdn.com/i/teamlogos/soccer/500/382.png',
        placarFora: '0',
        statusTexto: 'AMANHÃ • 17:00',
        aoVivo: false,
        emissora: 'TNT / Max',
        prioridade: 90,
        dataHora: DateTime(amanha.year, amanha.month, amanha.day, 17, 0),
      ),
    ];
  }


  LiveSportsService._();
  static final LiveSportsService instance = LiveSportsService._();

  static const _ligas = [
    {'slug': 'bra.1', 'nome': 'Brasileirão Série A', 'prio': 100},
    {'slug': 'conmebol.libertadores', 'nome': 'Libertadores', 'prio': 98},
    {'slug': 'bra.copa_do_brasil', 'nome': 'Copa do Brasil', 'prio': 96},
    {'slug': 'uefa.champions', 'nome': 'Champions League', 'prio': 95},
    {'slug': 'conmebol.sudamericana', 'nome': 'Sul-Americana', 'prio': 90},
    {'slug': 'eng.1', 'nome': 'Premier League', 'prio': 88},
    {'slug': 'esp.1', 'nome': 'La Liga', 'prio': 85},
    {'slug': 'ita.1', 'nome': 'Serie A Itália', 'prio': 82},
    {'slug': 'ger.1', 'nome': 'Bundesliga', 'prio': 81},
    {'slug': 'bra.2', 'nome': 'Brasileirão Série B', 'prio': 80},
    {'slug': 'fra.1', 'nome': 'Ligue 1', 'prio': 79},
    {'slug': 'por.1', 'nome': 'Liga Portugal', 'prio': 78},
    {'slug': 'arg.1', 'nome': 'Campeonato Argentino', 'prio': 77},
    {'slug': 'nba', 'esporte': 'basketball', 'nome': 'NBA', 'prio': 86},
  ];

  List<JogoAoVivoInfo> _cache = [];
  DateTime? _ultimoFetch;

  // [BLINDADO - JOGOS DO DIA FIXOS E SEM EXPIRADOS] Filtra jogos encerrados/passados e trava os 3 principais ate acabarem.
  static const String _prefJogosFixosKey = 'jogos_fixos_home_v1';

  bool _jogoExpirado(bool aoVivo, bool encerrado, DateTime? dt, DateTime agora) {
    if (encerrado) return true;
    if (aoVivo) return false;
    if (dt == null) return false;
    final hoje0 = DateTime(agora.year, agora.month, agora.day);
    final dt0 = DateTime(dt.year, dt.month, dt.day);
    if (dt0.isBefore(hoje0)) return true;
    if (agora.difference(dt).inMinutes > 135) return true;
    return false;
  }

  void _ordenarJogosDeterministico(List<JogoAoVivoInfo> lista, DateTime agora) {
    final hoje0 = DateTime(agora.year, agora.month, agora.day);
    int tier(JogoAoVivoInfo j) {
      if (j.aoVivo) return 0;
      if (j.dataHora == null) return 1;
      final d0 = DateTime(j.dataHora!.year, j.dataHora!.month, j.dataHora!.day);
      final diff = d0.difference(hoje0).inDays;
      if (diff <= 0) return 0;
      if (diff == 1) return 1;
      return 2;
    }
    lista.sort((a, b) {
      final ta = tier(a).compareTo(tier(b));
      if (ta != 0) return ta;
      if (a.aoVivo != b.aoVivo) return a.aoVivo ? -1 : 1;
      final p = b.prioridade.compareTo(a.prioridade);
      if (p != 0) return p;
      if (a.dataHora != null && b.dataHora != null) {
        final cdt = a.dataHora!.compareTo(b.dataHora!);
        if (cdt != 0) return cdt;
      }
      return a.id.compareTo(b.id);
    });
  }

  Future<List<JogoAoVivoInfo>> _aplicarTrava3JogosFixos(List<JogoAoVivoInfo> ativos, DateTime agora) async {
    if (ativos.isEmpty) return ativos;
    _ordenarJogosDeterministico(ativos, agora);
    final hojeKey = '${agora.year}-${agora.month.toString().padLeft(2, '0')}-${agora.day.toString().padLeft(2, '0')}';
    List<String> idsFixos = [];
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefJogosFixosKey);
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map && dec['data'] == hojeKey && dec['ids'] is List) {
          idsFixos = (dec['ids'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
        }
      }
    } catch (_) {}

    final porId = <String, JogoAoVivoInfo>{for (final j in ativos) j.id: j};
    final fixos = <JogoAoVivoInfo>[];
    final usados = <String>{};

    for (final id in idsFixos) {
      final j = porId[id];
      if (j != null && usados.add(j.id)) {
        fixos.add(j);
      }
      if (fixos.length >= 3) break;
    }

    for (final j in ativos) {
      if (fixos.length >= 3) break;
      if (usados.add(j.id)) {
        fixos.add(j);
      }
    }

    if (prefs != null) {
      try {
        await prefs.setString(
          _prefJogosFixosKey,
          jsonEncode({'data': hojeKey, 'ids': fixos.map((e) => e.id).toList()}),
        );
      } catch (_) {}
    }

    final out = <JogoAoVivoInfo>[...fixos];
    for (final j in ativos) {
      if (!usados.contains(j.id)) out.add(j);
    }
    return out;
  }

  String _fmtDataEspn(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

  Future<List<JogoAoVivoInfo>> buscarJogosPrincipais({bool forcar = false}) async {
    if (!forcar &&
        _cache.isNotEmpty &&
        _ultimoFetch != null &&
        DateTime.now().difference(_ultimoFetch!).inMinutes < 5) {

    return _cache;
    }

    final agora = DateTime.now();
    try {
      final rCloud = await http
          .get(Uri.parse('https://roboscrap-backend-l9t8.onrender.com/sports/jogos-do-dia'))
          .timeout(const Duration(seconds: 12));
      if (rCloud.statusCode == 200) {
        final dataCloud = jsonDecode(utf8.decode(rCloud.bodyBytes));
        final listaCloud = (dataCloud['jogos'] is List ? dataCloud['jogos'] : const []);
        final parsed = <JogoAoVivoInfo>[];
        for (final j in listaCloud) {
          if (j is! Map) continue;
          final aoVivo = j['aoVivo'] == true;
          final stRaw = '${j['statusTexto'] ?? j['status'] ?? ''}'.toLowerCase();
          final encerrado = j['encerrado'] == true || stRaw.contains('encerr') || stRaw == 'post' || stRaw == 'ft';
          final dt = DateTime.tryParse((j['date'] ?? '').toString())?.toLocal();
          if (_jogoExpirado(aoVivo, encerrado, dt, agora)) continue;
          String stTxt = (j['campeonato'] ?? '').toString();
          if (aoVivo) {
            final ck = (j['clock'] ?? '').toString();
            stTxt = ck.isNotEmpty ? 'AO VIVO • $ck' : 'AO VIVO';
          } else if (dt != null) {
            final hh = dt.hour.toString().padLeft(2, '0');
            final mm = dt.minute.toString().padLeft(2, '0');
            final diff = DateTime(dt.year, dt.month, dt.day).difference(DateTime(agora.year, agora.month, agora.day)).inDays;
            stTxt = diff == 0 ? 'HOJE • $hh:$mm' : (diff == 1 ? 'AMANHÃ • $hh:$mm' : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} • $hh:$mm');
          }
          parsed.add(JogoAoVivoInfo(
            id: (j['id'] ?? '').toString(),
            campeonato: (j['campeonato'] ?? 'Esportes').toString(),
            timeCasa: (j['timeCasa'] ?? 'Time A').toString(),
            escudoCasa: (j['escudoCasa'] ?? '').toString(),
            placarCasa: (j['placarCasa'] ?? '0').toString(),
            timeFora: (j['timeFora'] ?? 'Time B').toString(),
            escudoFora: (j['escudoFora'] ?? '').toString(),
            placarFora: (j['placarFora'] ?? '0').toString(),
            statusTexto: stTxt,
            aoVivo: aoVivo,
            emissora: (j['emissora'] ?? '').toString(),
            prioridade: (j['prioridade'] is num) ? (j['prioridade'] as num).toInt() : 80,
            dataHora: dt,
            canalExato: (j['canalExato'] ?? '').toString(),
          ));
        }
        if (parsed.isNotEmpty) {
          _cache = await _aplicarTrava3JogosFixos(parsed, agora);
          _ultimoFetch = DateTime.now();
          return _cache;
        }
      }
    } catch (_) {}

    final amanha = agora.add(const Duration(days: 1));
    final rangeDatas = '${_fmtDataEspn(agora)}-${_fmtDataEspn(amanha)}';

    final encontrados = <JogoAoVivoInfo>[];
    final idsVistos = <String>{};

    await Future.wait(_ligas.map((liga) async {
      final slug = liga['slug'] as String;
      final nomeLiga = liga['nome'] as String;
      final prioBase = liga['prio'] as int;
      try {
        final uri = Uri.parse(
          'https://site.api.espn.com/apis/site/v2/sports/${liga['esporte'] ?? 'soccer'}/$slug/scoreboard',
        );
        final res = await http.get(uri).timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) return;
        final data = jsonDecode(res.body);
        final events = (data['events'] is List ? data['events'] : const []);

        for (final ev in events) {
          if (ev is! Map) continue;
          final evId = (ev['id'] ?? '').toString();
          if (evId.isNotEmpty && idsVistos.contains(evId)) continue;

          final competitions = (ev['competitions'] is List ? ev['competitions'] : const []);
          if (competitions.isEmpty) continue;
          final comp = competitions.first as Map;
          final competitors = (comp['competitors'] is List ? comp['competitors'] : const []);
          if (competitors.length < 2) continue;

          Map? home;
          Map? away;
          for (final c in competitors) {
            if (c is Map) {
              if (c['homeAway'] == 'home') home = c;
              if (c['homeAway'] == 'away') away = c;
            }
          }
          home ??= competitors[0] as Map;
          away ??= competitors[1] as Map;

          final homeTeam = (home['team'] as Map?) ?? {};
          final awayTeam = (away['team'] as Map?) ?? {};

          final timeCasa = (homeTeam['shortDisplayName'] ?? homeTeam['displayName'] ?? 'Time A').toString();
          final timeFora = (awayTeam['shortDisplayName'] ?? awayTeam['displayName'] ?? 'Time B').toString();
          final escudoCasa = (homeTeam['logo'] ?? '').toString();
          final escudoFora = (awayTeam['logo'] ?? '').toString();
          final placarCasa = (home['score'] ?? '0').toString();
          final placarFora = (away['score'] ?? '0').toString();

          final status = (ev['status'] as Map?) ?? {};
          final statusType = (status['type'] as Map?) ?? {};
          final state = (statusType['state'] ?? 'pre').toString().toLowerCase();
          final aoVivo = state == 'in';
          final encerrado = state == 'post';

          final dateRaw = (ev['date'] ?? '').toString();
          final dt = DateTime.tryParse(dateRaw)?.toLocal();

          if (_jogoExpirado(aoVivo, encerrado, dt, agora)) {
            continue;
          }

          String statusTexto = (statusType['shortDetail'] ?? statusType['detail'] ?? '').toString();
          if (aoVivo) {
            final clock = (status['displayClock'] ?? '').toString();
            statusTexto = clock.isNotEmpty ? 'AO VIVO • $clock' : 'AO VIVO';
          } else if (encerrado) {
            statusTexto = 'ENCERRADO';
          } else if (dt != null) {
            final hh = dt.hour.toString().padLeft(2, '0');
            final mm = dt.minute.toString().padLeft(2, '0');
            final diffDias = DateTime(dt.year, dt.month, dt.day).difference(DateTime(agora.year, agora.month, agora.day)).inDays;
            if (diffDias == 0) {
              statusTexto = 'HOJE • $hh:$mm';
            } else if (diffDias == 1) {
              statusTexto = 'AMANHÃ • $hh:$mm';
            } else {
              final dd = dt.day.toString().padLeft(2, '0');
              final mo = dt.month.toString().padLeft(2, '0');
              statusTexto = '$dd/$mo • $hh:$mm';
            }
          }

          String emissora = '';
          final broadcasts = (comp['broadcasts'] is List ? comp['broadcasts'] : const []);
          if (broadcasts.isNotEmpty && broadcasts.first is Map) {
            final names = (broadcasts.first['names'] is List ? broadcasts.first['names'] : const []);
            if (names.isNotEmpty) emissora = names.first.toString();
          }

          if (evId.isNotEmpty) idsVistos.add(evId);
          final prioFinal = prioBase + (aoVivo ? 600 : (encerrado ? -300 : 180));

          encontrados.add(JogoAoVivoInfo(
            id: evId.isNotEmpty ? evId : '$timeCasa-$timeFora',
            campeonato: nomeLiga,
            timeCasa: timeCasa,
            escudoCasa: escudoCasa,
            placarCasa: placarCasa,
            timeFora: timeFora,
            escudoFora: escudoFora,
            placarFora: placarFora,
            statusTexto: statusTexto.isEmpty ? nomeLiga : statusTexto,
            aoVivo: aoVivo,
            emissora: emissora,
            prioridade: prioFinal,
            dataHora: dt,
          ));
        }
      } catch (_) {}
    }));

    encontrados.sort((a, b) {
      final p = b.prioridade.compareTo(a.prioridade);
      if (p != 0) return p;
      if (a.dataHora != null && b.dataHora != null) {
        return a.dataHora!.compareTo(b.dataHora!);
      }
      return 0;
    });

    if (encontrados.isNotEmpty) {
      _cache = await _aplicarTrava3JogosFixos(encontrados.take(24).toList(), agora);
      _ultimoFetch = DateTime.now();
    }
    _ultimoFetch = DateTime.now();
    return _cache;
  }

  String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[áàâã]'), 'a')
      .replaceAll(RegExp(r'[éèê]'), 'e')
      .replaceAll(RegExp(r'[íìî]'), 'i')
      .replaceAll(RegExp(r'[óòôõ]'), 'o')
      .replaceAll(RegExp(r'[úùû]'), 'u')
      .replaceAll('ç', 'c');

  ObraAgrupada? encontrarCanalParaJogo(
    JogoAoVivoInfo jogo,
    List<ObraAgrupada> canaisSports,
  ) {
    // [BLINDADO - JOGO SO COM CANAL EPG CONFIRMADO]
    if (canaisSports.isEmpty) return null;

    // [BLINDADO - MATCH CANAL SPORTS EXATO E EMISSORA]
    final candidatos = <String>[
      if (jogo.canalExato.trim().isNotEmpty) jogo.canalExato.trim(),
      ...jogo.emissora.split(RegExp(r'[/,|+]+')).map((e) => e.trim()).where((e) => e.length >= 2),
    ];
    String _limp(String v) => _norm(v).replaceAll(RegExp(r'^.*?\|'), '').replaceAll(RegExp(r'(fhd|uhd|hd|sd|4k|h265|hevc)'), '').replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final alvo in candidatos) {
      final ex = _limp(alvo);
      if (ex.length < 2) continue;
      for (final c in canaisSports) { if (_limp(c.titulo) == ex) return c; }
      for (final c in canaisSports) {
        final t = _limp(c.titulo);
        if (t.startsWith(ex)) {
          final r = t.substring(ex.length);
          if (r.isEmpty || !RegExp(r'^\d').hasMatch(r)) return c;
        }
      }
    }
    return null;
  }

  static final Map<String, List<Map<String, dynamic>>> _tabCache = {};
  static const List<List<String>> ligasTabela = [
    ['bra.1', 'Brasileirão'], ['conmebol.libertadores', 'Libertadores'], ['uefa.champions', 'Champions'],
    ['eng.1', 'Premier League'], ['esp.1', 'La Liga'], ['ita.1', 'Serie A'], ['ger.1', 'Bundesliga'], ['fra.1', 'Ligue 1'],
  ];

  Future<List<Map<String, dynamic>>> buscarTabelaLiga(String slug) async {
    if (_tabCache.containsKey(slug) && _tabCache[slug]!.isNotEmpty) return _tabCache[slug]!;
    try {
      final r = await http.get(Uri.parse('https://roboscrap-backend-l9t8.onrender.com/sports/tabelas?liga=$slug')).timeout(const Duration(seconds: 10));
      if (r.statusCode == 200) {
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final l = (j['linhas'] is List ? j['linhas'] : const []).cast<Map<String, dynamic>>();
        if (l.isNotEmpty) { _tabCache[slug] = l; return l; }
      }
    } catch (_) {}
    return const [];
  }

  static void abrirModalTabelas(BuildContext context) {
    String sel = 'bra.1';
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) => Dialog(
      backgroundColor: const Color(0xFF0E131D),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.white12)),
      child: SizedBox(width: 680, height: 520, child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
        Row(children: [
          const Icon(Icons.leaderboard_rounded, color: Color(0xFFF5B82E), size: 20),
          const SizedBox(width: 8),
          const Expanded(child: Text('Tabelas de Futebol', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))),
          IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white70)),
        ]),
        SizedBox(height: 36, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: ligasTabela.length, separatorBuilder: (_, __) => const SizedBox(width: 8), itemBuilder: (_, i) {
          final lg = ligasTabela[i]; final on = lg[0] == sel;
          return ChoiceChip(label: Text(lg[1], style: TextStyle(color: on ? Colors.black : Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)), selected: on, selectedColor: const Color(0xFFF5B82E), backgroundColor: const Color(0xFF1A2232), onSelected: (_) => setSt(() => sel = lg[0]));
        })),
        const SizedBox(height: 10),
        Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(
          future: instance.buscarTabelaLiga(sel),
          builder: (_, snap) {
            if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator(color: Color(0xFFF5B82E)));
            final rows = snap.data ?? const [];
            if (rows.isEmpty) return const Center(child: Text('Tabela indisponível no momento.', style: TextStyle(color: Colors.white54)));
            return ListView.separated(
              itemCount: rows.length + 1,
              separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
              itemBuilder: (_, idx) {
                if (idx == 0) return const Padding(padding: EdgeInsets.symmetric(vertical: 6, horizontal: 6), child: Row(children: [
                  SizedBox(width: 26, child: Text('#', style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.bold))),
                  Expanded(child: Text('Time', style: TextStyle(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.bold))),
                  SizedBox(width: 30, child: Text('P', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFF5B82E), fontSize: 11, fontWeight: FontWeight.bold))),
                  SizedBox(width: 26, child: Text('J', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11))),
                  SizedBox(width: 26, child: Text('V', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11))),
                  SizedBox(width: 26, child: Text('E', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11))),
                  SizedBox(width: 26, child: Text('D', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11))),
                  SizedBox(width: 32, child: Text('SG', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11))),
                ]));
                final r = rows[idx - 1]; final pos = r['pos'] ?? idx;
                return Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6), child: Row(children: [
                  SizedBox(width: 26, child: Text('$pos', style: TextStyle(color: pos <= 4 ? Colors.greenAccent : (sel == 'bra.1' && pos >= 17 ? Colors.redAccent : Colors.white70), fontSize: 12, fontWeight: FontWeight.bold))),
                  if ((r['escudo'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(right: 6), child: Image.network('${r['escudo']}', width: 18, height: 18, errorBuilder: (_, __, ___) => const SizedBox(width: 18))),
                  Expanded(child: Text('${r['time'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5))),
                  SizedBox(width: 30, child: Text('${r['pts'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 12.5, fontWeight: FontWeight.bold))),
                  SizedBox(width: 26, child: Text('${r['j'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  SizedBox(width: 26, child: Text('${r['v'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  SizedBox(width: 26, child: Text('${r['e'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  SizedBox(width: 26, child: Text('${r['d'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
                  SizedBox(width: 32, child: Text('${r['sg'] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
                ]));
              },
            );
          },
        ))
      ]))),
    )));
  }

  String nomeCanalExibicao(JogoAoVivoInfo jogo, List<ObraAgrupada> canaisSports) {
    final canal = encontrarCanalParaJogo(jogo, canaisSports);
    if (canal != null) return '${canal.titulo} (EPG ✓)';
    if (jogo.canalExato.trim().isNotEmpty) return '${jogo.canalExato.trim()} (EPG ✓)';
    if (jogo.emissora.trim().isNotEmpty) return '${jogo.emissora.trim()} (a confirmar)';
    return 'A confirmar no EPG';
  }
}
