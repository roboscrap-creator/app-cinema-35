import 'dart:convert';
import 'package:http/http.dart' as http;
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
          final dt = DateTime.tryParse((j['date'] ?? '').toString())?.toLocal();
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
          _cache = parsed;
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

          if (encerrado && dt != null && agora.difference(dt).inHours > 3) {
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
      _cache = encontrados.take(24).toList();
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
    if (canaisSports.isEmpty) return null;

    if (jogo.canalExato.isNotEmpty) {
      final ex = _norm(jogo.canalExato);
      for (final c in canaisSports) {
        if (_norm(c.titulo) == ex) return c;
      }
      for (final c in canaisSports) {
        if (_norm(c.titulo).contains(ex)) return c;
      }
    }

    final casa = _norm(jogo.timeCasa);
    final fora = _norm(jogo.timeFora);
    final em = _norm(jogo.emissora);
    final camp = _norm(jogo.campeonato);

    for (final c in canaisSports) {
      final t = _norm('${c.titulo} ${c.categoria} ${c.tags}');
      if ((casa.length >= 4 && t.contains(casa)) ||
          (fora.length >= 4 && t.contains(fora))) {
        return c;
      }
    }

    final termosEmissora = <String>[];
    if (em.contains('caze')) termosEmissora.addAll(['caze', 'cazetv']);
    if (em.contains('disney')) termosEmissora.addAll(['disney', 'espn']);
    if (em.contains('premiere')) termosEmissora.add('premiere');
    if (em.contains('sportv')) termosEmissora.add('sportv');
    if (em.contains('espn')) termosEmissora.add('espn');
    if (em.contains('globo')) termosEmissora.add('globo');
    if (em.contains('tnt')) termosEmissora.add('tnt');
    if (em.contains('max') || em.contains('hbo')) termosEmissora.addAll(['tnt', 'max', 'hbo']);
    if (em.contains('band')) termosEmissora.addAll(['band sports', 'bandsports', 'band']);
    if (em.contains('sbt')) termosEmissora.add('sbt');
    if (em.contains('record')) termosEmissora.add('record');
    if (em.contains('paramount')) termosEmissora.add('paramount');
    if (em.contains('youtube')) termosEmissora.addAll(['caze', 'espn']);

    for (final termo in termosEmissora) {
      for (final c in canaisSports) {
        final t = _norm('${c.titulo} ${c.categoria}');
        if (t.contains(termo)) return c;
      }
    }

    final preferencias = <String>[];
    if (camp.contains('brasileir') || camp.contains('copa do brasil')) {
      preferencias.addAll(['premiere', 'sportv', 'globo', 'caze', 'espn']);
    } else if (camp.contains('champions')) {
      preferencias.addAll(['tnt', 'max', 'sbt', 'espn']);
    } else if (camp.contains('italia') || camp.contains('espanh') || camp.contains('la liga') || camp.contains('serie a')) {
      preferencias.addAll(['disney', 'caze', 'espn']);
    } else {
      preferencias.addAll(['espn', 'disney', 'caze', 'sportv', 'tnt']);
    }

    for (final pref in preferencias) {
      for (final c in canaisSports) {
        final t = _norm('${c.titulo} ${c.categoria}');
        if (t.contains(pref)) return c;
      }
    }
    return canaisSports.first;
  }

  String nomeCanalExibicao(JogoAoVivoInfo jogo, List<ObraAgrupada> canaisSports) {
    final canal = encontrarCanalParaJogo(jogo, canaisSports);
    if (canal != null) return canal.titulo;
    if (jogo.canalExato.isNotEmpty) return jogo.canalExato;
    if (jogo.emissora.isNotEmpty) return jogo.emissora;
    return 'Canal Esportivo';
  }
}
