import '../services/vps_ram_service.dart';
import '../services/tv_connect_service.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/max_novidade_banner.dart';
import 'package:flutter/services.dart';
import '../models/midia_model.dart';
import '../services/live_sports_service.dart';
import '../services/supabase_service.dart';
import '../services/app_updater_service.dart';
import '../services/usuario_acesso_service.dart';
import 'player_screen.dart';
import 'tv_aux_screens.dart';
import 'jogos_do_dia_screen.dart';
import '../widgets/max_assistant_overlay.dart';

int _tvUltimoScrollFocoMs = 0;

class TvHomeScreen extends StatefulWidget {
  final List<ObraAgrupada> catalogo;
  final Future<void> Function() onRefresh;
  final Function(ObraAgrupada) onAbrirObra;
  final VoidCallback onAlternarModoMobile;
  final ValueNotifier<int>? abaExternaNotifier;

  const TvHomeScreen({
    super.key,
    required this.catalogo,
    required this.onRefresh,
    required this.onAbrirObra,
    required this.onAlternarModoMobile,
    this.abaExternaNotifier,
  });

  @override
  State<TvHomeScreen> createState() => _TvHomeScreenState();
}

class _TvHomeScreenState extends State<TvHomeScreen> {
  static const List<String> _abasSuperiores = [
    'Início', 'Filmes', 'Séries', 'Jogos', 'Sports', 'TV', 'Kids', 'Animes', 'Procurar', 'Favoritos',
  ];

  final PageController _bannerPageController = PageController();
  Timer? _autoSlideTimer;
  int _bannerAtual = 0;
  // [BLINDADO - CARROSSEL PAUSA NO FOCO] Nao troca o banner enquanto o foco do controle esta nele.
  bool _bannerFocado = false;
  String _abaSelecionada = 'Início';
  List<JogoAoVivoInfo> _jogosAoVivo = [];
  bool _carregandoJogos = true;
  final Set<String> _lembretesJogos = {};
  List<ObraAgrupada> _filmes6Cache = [];
  List<ObraAgrupada> _series5Cache = [];
  // [BLINDADO - MAPA RAPIDO CANAIS SPORTS] Indice O(1) de canais esportivos montado fora do clique.
  List<ObraAgrupada> _canaisSportsIndiceLista = [];
  Map<String, ObraAgrupada> _indiceCanaisSports = {};
  List<ObraAgrupada> _canaisSportsCache = []; // [BLINDADO - CACHE SPORTS HOME TV]
  List<Map<String, dynamic>> _continuarAssistindo = [];

  @override
  void initState() {
    super.initState();
    MaxNovidadeBanner.agendar(context);
    _recalcularDestaques();
    SupabaseService.catalogoAtualizadoNotifier.addListener(_onNotasAtualizadas);
    // [BLINDADO - ESCUTA CINEMAX CONNECT TV] Recebe comandos e buscas enviados pelo celular.
    TvConnectService.iniciarEscutaTv((acao, pl) async {
      if (!mounted) return;
      if (acao == 'abrir_obra') {
        final tid = int.tryParse('${pl['tmdb_id'] ?? ''}') ?? 0;
        final tit = (pl['titulo'] ?? '').toString().trim().toLowerCase();
        ObraAgrupada? achada;
        for (final o in widget.catalogo) {
          if (tid > 0 && o.tmdbId == tid) { achada = o; break; }
          if (tit.isNotEmpty && o.titulo.toLowerCase() == tit) { achada = o; break; }
        }
        if (achada == null && tit.isNotEmpty) {
          final res = await SupabaseService.buscarComElencoEDiretores(tit, widget.catalogo);
          if (res.isNotEmpty) achada = res.first;
        }
        if (achada != null && mounted) widget.onAbrirObra(achada);
      } else if (acao == 'buscar') {
        final q = (pl['texto'] ?? '').toString().trim();
        if (q.isNotEmpty && mounted) {
          final res = await SupabaseService.buscarComElencoEDiretores(q, widget.catalogo);
          if (!mounted) return;
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TvFiltroScreen(
              tituloPagina: 'Busca: $q',
              catalogoCompleto: res.isNotEmpty ? res : widget.catalogo,
              onAbrirObra: widget.onAbrirObra,
              onNavegarAba: _navegarParaAba,
              onAlternarModoMobile: widget.onAlternarModoMobile,
            ),
          ));
        }
      }
    });
    _carregarJogosEsporte();
    _carregarContinuarAssistindo();
    _iniciarCarrosselAutomatico();
    widget.abaExternaNotifier?.addListener(_onAbaExterna);
  }

  void _recalcularDestaques() {
    _filmes6Cache = _obter6FilmesDestaque();
    _series5Cache = _obter5SeriesDestaque();
    _canaisSportsIndiceLista = widget.catalogo.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
    _indiceCanaisSports = {
      for (final c in _canaisSportsIndiceLista) c.titulo.toLowerCase().trim(): c,
    };
    // [BLINDADO - POPULA CACHE SPORTS] Evita varrer 25k itens dentro do build() a cada 6 segundos.
    _canaisSportsCache = widget.catalogo.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
  }

  void _onNotasAtualizadas() {
    if (!mounted) return;
    setState(_recalcularDestaques);
  }

  @override
  void didUpdateWidget(covariant TvHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalogo != widget.catalogo) {
      _recalcularDestaques();
      _carregarContinuarAssistindo();
    }
  }

  void _onAbaExterna() {
    final idx = widget.abaExternaNotifier?.value;
    if (idx != null && idx >= 0 && idx < _abasSuperiores.length) {
      _navegarParaAba(_abasSuperiores[idx]);
    }
  }

  void _iniciarCarrosselAutomatico() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      final filmes = _filmes6Cache;
      if (!mounted || _bannerFocado || filmes.isEmpty || !_bannerPageController.hasClients) return;
      final proximo = (_bannerAtual + 1) % filmes.length;
      _bannerPageController.animateToPage(proximo, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  Future<void> _carregarJogosEsporte() async {
    try {
      final jogos = await LiveSportsService.instance.buscarJogosPrincipais();
      if (mounted) setState(() { _jogosAoVivo = jogos; _carregandoJogos = false; });
    } catch (_) {
      if (mounted) setState(() => _carregandoJogos = false);
    }
  }

  Future<void> _carregarContinuarAssistindo() async {
    try {
      final progs = await SupabaseService.carregarProgressoAssistido();
      if (!mounted || progs.isEmpty) {
        if (mounted && _continuarAssistindo.isNotEmpty) {
          setState(() => _continuarAssistindo = []);
        }
        return;
      }
      final mapa = <String, ObraAgrupada>{
        for (final o in widget.catalogo) o.chaveGrupo: o,
      };
      final mapaNorm = <String, ObraAgrupada>{
        for (final o in widget.catalogo)
          SupabaseService.normalizarTexto(o.titulo).replaceAll(RegExp(r'[^a-z0-9]'), ''): o,
      };
      final entradas = progs.entries.where((e) {
        final p = (e.value['progresso'] as num?)?.toDouble() ?? 0.0;
        return p >= 0.01 && p < 0.96;
      }).toList()
        ..sort((a, b) {
          final da = (a.value['atualizado_em'] ?? '').toString();
          final db = (b.value['atualizado_em'] ?? '').toString();
          return db.compareTo(da);
        });

      final lista = <Map<String, dynamic>>[];
      final vistos = <String>{};
      for (final e in entradas.take(15)) {
        final chave = e.key;
        final info = e.value;
        final prog = (info['progresso'] as num?)?.toDouble() ?? 0.0;
        ObraAgrupada? obra = mapa[chave];
        if (obra == null) {
          final limpa = chave
              .replaceFirst(RegExp(r'^(tit_s_|tit_f_|serie_|filme_)'), '')
              .replaceAll('_', ' ')
              .trim();
          final norm = SupabaseService.normalizarTexto(limpa).replaceAll(RegExp(r'[^a-z0-9]'), '');
          if (norm.isNotEmpty) obra = mapaNorm[norm];
          if (obra == null && limpa.length >= 2) {
            try {
              final achadas = await SupabaseService.buscarComElencoEDiretores(limpa, widget.catalogo);
              if (achadas.isNotEmpty) obra = achadas.first;
            } catch (_) {}
          }
        }
        if (obra == null || !vistos.add(obra.chaveGrupo)) continue;
        lista.add({
          'obra': obra,
          'progresso': prog.clamp(0.0, 1.0),
          'etiqueta': (info['etiqueta'] ?? '').toString().trim(),
        });
      }
      if (mounted) {
        setState(() => _continuarAssistindo = lista);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    TvConnectService.pararEscutaTv();
    SupabaseService.catalogoAtualizadoNotifier.removeListener(_onNotasAtualizadas);
    widget.abaExternaNotifier?.removeListener(_onAbaExterna);
    _autoSlideTimer?.cancel();
    _bannerPageController.dispose();
    super.dispose();
  }

  List<ObraAgrupada> _obter6FilmesDestaque() {
    final candidatos = widget.catalogo.where((o) {
      final t = o.tipo.toLowerCase();
      final g = o.genero.toLowerCase();
      final temImagem = o.bannerUrl.trim().isNotEmpty || o.capaUrl.trim().isNotEmpty;
      final ehDocSemNota = g.contains('document') && o.notaImdb <= 0.0;
      return temImagem && !ehDocSemNota && !SupabaseService.ehEventoEsportivo(o) && t.contains('filme') && !t.contains('tv') && !o.isSerie;
    }).toList();

    // [BLINDADO - BANNER TV SO LANCAMENTOS RECENTES] Filtra filmes antigos (ex: 2023) fora do banner rotativo quando houver lancamentos 2025/2026.
    final anoMinBanner = DateTime.now().year - 1;
    final recentes = candidatos.where((o) => o.anoInt >= anoMinBanner).toList();
    if (recentes.length >= 4) {
      candidatos
        ..clear()
        ..addAll(recentes);
    }
    candidatos.sort(SupabaseService.compararRelevanciaCatalogo);

    final unicos = <ObraAgrupada>[];
    final idsVistos = <int>{};
    final titulosVistos = <String>{};

    for (final f in candidatos) {
      final normTit = SupabaseService.normalizarTexto(f.titulo)
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (f.tmdbId != null && f.tmdbId! > 0 && !idsVistos.add(f.tmdbId!)) {
        continue;
      }
      if (normTit.isNotEmpty && !titulosVistos.add(normTit)) {
        continue;
      }
      unicos.add(f);
      if (unicos.length >= 6) break;
    }
    return unicos;
  }

  List<ObraAgrupada> _obter5SeriesDestaque() {
    final candidatos = widget.catalogo.where((o) {
      final t = o.tipo.toLowerCase();
      final g = o.genero.toLowerCase();
      final temImagem = o.bannerUrl.trim().isNotEmpty || o.capaUrl.trim().isNotEmpty;
      final ehDocSemNota = g.contains('document') && o.notaImdb <= 0.0;
      return temImagem &&
          !ehDocSemNota &&
          (o.isSerie || t.contains('série') || t.contains('serie')) &&
          !t.contains('anime');
    }).toList();

    candidatos.sort(SupabaseService.compararRelevanciaCatalogo);

    final unicos = <ObraAgrupada>[];
    final idsVistos = <int>{};
    final titulosVistos = <String>{};

    for (final s in candidatos) {
      final normTit = SupabaseService.normalizarTexto(s.titulo)
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (s.tmdbId != null && s.tmdbId! > 0 && !idsVistos.add(s.tmdbId!)) {
        continue;
      }
      if (normTit.isNotEmpty && !titulosVistos.add(normTit)) {
        continue;
      }
      unicos.add(s);
      if (unicos.length >= 5) break;
    }
    return unicos;
  }

  List<ObraAgrupada> _obterCanaisPorTermos(List<String> termos) {
    return widget.catalogo.where((o) {
      if (!o.isTvAoVivo) return false;
      final tudo = '${o.titulo} ${o.genero} ${o.tipo}'.toLowerCase();
      return termos.any((t) => tudo.contains(t.toLowerCase()));
    }).toList();
  }

  ObraAgrupada? _resolverCanalAoVivoParaJogo(JogoAoVivoInfo jogo) {
    final canalEx = jogo.canalExato.toLowerCase().trim();
    final emissoraNorm = jogo.emissora.toLowerCase().trim();
    final comStream = widget.catalogo.where((o) => o.isTvAoVivo || o.totalFontes > 0 || o.fontes.isNotEmpty).toList();
    if (canalEx.isNotEmpty) {
      for (final obra in comStream) {
        if (obra.titulo.toLowerCase().contains(canalEx)) return obra;
      }
    }
    if (emissoraNorm.isEmpty) return null;
    final aliases = [emissoraNorm];
    if (emissoraNorm.contains('disney')) aliases.addAll(['disney+', 'disney']);
    if (emissoraNorm.contains('caze') || emissoraNorm.contains('cazé') || emissoraNorm.contains('youtube')) aliases.addAll(['caze', 'cazé']);
    if (emissoraNorm.contains('max') || emissoraNorm.contains('hbo')) aliases.addAll(['hbo max', 'max sports', 'max']);
    if (emissoraNorm.contains('paramount')) aliases.addAll(['paramount']);
    if (emissoraNorm.contains('prime')) aliases.addAll(['prime video']);
    if (emissoraNorm.contains('sportv')) aliases.addAll(['sportv']);
    if (emissoraNorm.contains('premiere')) aliases.addAll(['premiere']);
    if (emissoraNorm.contains('espn')) aliases.addAll(['espn']);
    // [BLINDADO - SEM CRASH FONTES VAZIAS] Checa isNotEmpty antes de acessar fontes.first.
    for (final termo in aliases) {
      for (final obra in comStream) {
        final tit = obra.titulo.toLowerCase();
        final cat = '${obra.tipo} ${obra.genero}'.toLowerCase();
        if ((tit.contains(termo) || cat.contains(termo)) &&
            (cat.contains('tv') || cat.contains('ao vivo') || cat.contains('cana') || cat.contains('sport') || cat.contains('esporte') || cat.contains('disney') || cat.contains('caze') || cat.contains('max'))) {
          return obra;
        }
      }
    }
    return null;
  }

  Future<void> _abrirCanalEsportivoParaJogo(JogoAoVivoInfo jogo) async {
    final cj = await UsuarioAcessoService.buscarJogoPorTimesNaLista(jogo.timeCasa, jogo.timeFora);
    if (!mounted) return;
    if (cj != null) { widget.onAbrirObra(cj); return; }
    final canaisSports = _canaisSportsIndiceLista.isNotEmpty
        ? _canaisSportsIndiceLista
        : widget.catalogo.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
    final emLow = jogo.emissora.toLowerCase().trim();
    // [BLINDADO - SPORTS CRUZAMENTO LISTA PESSOAL E CATALOGO]
    final canalM3u = jogo.canalExato.trim().isNotEmpty ? UsuarioAcessoService.buscarCanalEsportivoNaLista(jogo.canalExato) : null;
    final canalCat = (emLow.isNotEmpty ? _indiceCanaisSports[emLow] : null) ?? LiveSportsService.instance.encontrarCanalParaJogo(jogo, canaisSports);
    final canal = (canalCat != null && canalCat.fontes.isNotEmpty) ? canalCat : (canalM3u ?? canalCat);
    if (canal != null) {
      widget.onAbrirObra(canal);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Canal ao vivo para ${jogo.timeCasa} x ${jogo.timeFora} (${jogo.emissora}) ainda não está na lista M3U.'),
        backgroundColor: const Color(0xFFE50914),
      ),
    );
  }

  void _navegarParaAba(String aba) {
    setState(() => _abaSelecionada = aba);
    final lower = aba.toLowerCase();
    if (lower == 'início' || lower == 'inicio') return;

    if (lower == 'jogos') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => JogosDoDiaScreen(catalogoCompleto: widget.catalogo, onAbrirObra: widget.onAbrirObra)));
      return;
    }
    if (lower == 'favoritos') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvHistoricoFavoritosScreen(catalogoCompleto: widget.catalogo, onAbrirObra: widget.onAbrirObra, onAlternarModoMobile: widget.onAlternarModoMobile)));
      return;
    }

    if (lower == 'sports' || lower == 'tv') {
      final canais = lower == 'sports'
          ? _obterCanaisPorTermos(['sport', 'espn', 'premiere', 'combate', 'dazn', 'caze', 'futebol'])
          : _obterCanaisPorTermos(['tv', 'ao vivo', 'aberta', 'globo', 'sbt', 'record', 'band', 'telecine', 'hbo']);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: aba, catalogoCompleto: canais.isNotEmpty ? canais : widget.catalogo, onAbrirObra: widget.onAbrirObra, onNavegarAba: _navegarParaAba, onAlternarModoMobile: widget.onAlternarModoMobile)));
      return;
    }

    if (lower == 'procurar') {
      // [BLINDADO - BUSCA NUVEM UNIFICADA TV] Usa TvBuscaScreen (busca completa na nuvem igual ao Celular).
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvBuscaScreen(catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra)));
      return;
    }

    String? filtroTipo;
    bool isKids = false;
    if (lower == 'filmes') filtroTipo = 'Filme';
    if (lower == 'séries' || lower == 'series') filtroTipo = 'Série';
    if (lower == 'animes') filtroTipo = 'Anime';
    if (lower == 'kids') isKids = true;

    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: aba, catalogoCompleto: widget.catalogo, filtroTipo: filtroTipo, isKids: isKids, onAbrirObra: widget.onAbrirObra, onNavegarAba: _navegarParaAba, onAlternarModoMobile: widget.onAlternarModoMobile)));
  }

  void _abrirPlataforma(String nomePlataforma, {bool isCanalAoVivo = false}) {
    if (isCanalAoVivo) {
      // [BLINDADO - PLATAFORMA ESPN NUVEM] Passa filtroPlataforma para buscar ESPN/Premiere/SporTV tambem da nuvem, VPS e lista M3U.
      final termos = nomePlataforma.toLowerCase().contains('espn') ? ['espn'] : ['premiere', 'sportv'];
      final canais = _obterCanaisPorTermos(termos);
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: nomePlataforma, catalogoCompleto: [...canais, ...widget.catalogo], filtroPlataforma: nomePlataforma, onAbrirObra: widget.onAbrirObra, onNavegarAba: _navegarParaAba, onAlternarModoMobile: widget.onAlternarModoMobile)));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: nomePlataforma, catalogoCompleto: widget.catalogo, filtroPlataforma: nomePlataforma, onAbrirObra: widget.onAbrirObra, onNavegarAba: _navegarParaAba, onAlternarModoMobile: widget.onAlternarModoMobile)));
  }

  void _abrirBuscaRapidaTv() {
    final ctrl = TextEditingController();
    final fnBuscaRapida = FocusNode(onKeyEvent: (n, e) {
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
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141923),
        title: const Text('Procurar no CineMAX', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          focusNode: fnBuscaRapida,
          textInputAction: TextInputAction.search,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Digite o nome do filme, série, anime ou canal...', hintStyle: TextStyle(color: Colors.white38)),
          onSubmitted: (termo) {
            Navigator.pop(ctx);
            final filtrados = widget.catalogo.where((o) => o.titulo.toLowerCase().contains(termo.trim().toLowerCase())).toList();
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: 'Busca: $termo', catalogoCompleto: filtrados, onAbrirObra: widget.onAbrirObra, onNavegarAba: _navegarParaAba, onAlternarModoMobile: widget.onAlternarModoMobile)));
          },
        ),
      ),
    ).whenComplete(() { fnBuscaRapida.dispose(); ctrl.dispose(); }); // [BLINDADO - DISPOSE BUSCA TV]
  }

  @override
  Widget build(BuildContext context) {
    final filmes6 = _filmes6Cache;
    final series5 = _series5Cache;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      body: SafeArea(
        child: Column(
          children: [
            _buildBarraSuperior(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 365,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 62,
                            child: Column(
                              children: [
                                Expanded(flex: 66, child: _buildCarrossel6Filmes(filmes6)),
                                const SizedBox(height: 10),
                                Expanded(flex: 34, child: _buildLinha5Series(series5)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(flex: 38, child: _buildColuna3JogosAoVivo()),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    _buildBarraPlataformasInferior(),
                    if (_continuarAssistindo.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      _buildFaixaContinuarAssistindo(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBarraSuperior() {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(color: Color(0xFF0D111A), border: Border(bottom: BorderSide(color: Colors.white10))),
      child: Row(
        children: [
          const Text('CineMAX', style: TextStyle(color: Color(0xFFE50914), fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
          const SizedBox(width: 16),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _abasSuperiores.length,
              separatorBuilder: (_, __) => const SizedBox(width: 4),
              itemBuilder: (context, index) {
                final aba = _abasSuperiores[index];
                final selecionada = aba == _abaSelecionada;
                return Center(
                  child: _TvFocusCard(
                    autofocus: index == 0,
                    borderRadius: 20,
                    focusScale: 1.06,
                    onTap: () => _navegarParaAba(aba),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: selecionada ? const Color(0xFFE50914) : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        aba,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: selecionada ? FontWeight.bold : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          MaxMicButton(onPressed: () => MaxAssistantModal.abrir(context)),
          const SizedBox(width: 10),
          // [BLINDADO - BOTAO ACESSO TV]
          ValueListenableBuilder<bool>(
            valueListenable: UsuarioAcessoService.statusNotifier,
            builder: (_, ativa, __) => _TvFocusCard(
              borderRadius: 20, focusScale: 1.05,
              onTap: () => UsuarioAcessoService.abrirModalAcesso(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(20), border: Border.all(color: ativa ? Colors.greenAccent : Colors.white24)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.vpn_key_rounded, size: 15, color: ativa ? Colors.greenAccent : const Color(0xFFF5B82E)), const SizedBox(width: 5), Text(ativa ? 'Ativada' : 'Acesso', style: TextStyle(color: ativa ? Colors.greenAccent : Colors.white, fontSize: 12, fontWeight: FontWeight.w700))]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // [BLINDADO - BOTAO ATUALIZAR APP] Botao manual de atualizacao OTA focavel no Modo TV.
          _TvFocusCard(
            borderRadius: 20,
            focusScale: 1.05,
            onTap: () => AppUpdaterService.verificarAtualizacao(context, silencioso: false),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF141923),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFF5B82E)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.system_update_alt_rounded, size: 15, color: Color(0xFFF5B82E)),
                  SizedBox(width: 5),
                  Text('Atualizar', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _TvFocusCard(
            borderRadius: 20,
            focusScale: 1.05,
            onTap: widget.onAlternarModoMobile,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF141923),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white24),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.smartphone, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text('Modo Celular', style: TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCarrossel6Filmes(List<ObraAgrupada> filmes) {
    if (filmes.isEmpty) {
      return Container(decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(14)), child: const Center(child: Text('Carregando lançamentos em alta...', style: TextStyle(color: Colors.white60))));
    }
    return Focus(
      canRequestFocus: false,
      onFocusChange: (f) => _bannerFocado = f,
      child: Container(
      decoration: BoxDecoration(color: const Color(0xFF121722), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          PageView.builder(
            controller: _bannerPageController,
            onPageChanged: (i) => setState(() => _bannerAtual = i),
            itemCount: filmes.length,
            itemBuilder: (context, index) {
              final filme = filmes[index];
              final temBannerHorizontal = filme.bannerUrl != null && filme.bannerUrl!.trim().isNotEmpty;
              final imgUrl = temBannerHorizontal ? filme.bannerUrl! : filme.capaUrl;
              return _TvFocusCard(
                borderRadius: 14,
                focusScale: 1.01,
                onTap: () => widget.onAbrirObra(filme),
                child: Row(
                  children: [
                    Expanded(
                      flex: 42,
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        color: const Color(0xFF111621),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                              child: Text('EM ALTA • ${filme.anoInt > 0 ? filme.ano : "2026"}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(height: 8),
                            Text(filme.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            Text('${filme.notaImdb > 0 ? "★ ${filme.notaImdb.toStringAsFixed(1)} IMDb  •  " : ""}${filme.genero}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Text(filme.sinopse.isNotEmpty ? filme.sinopse : 'Lançamento disponível no catálogo CineMAX.', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                            const Spacer(),
                            // [BLINDADO - SEM FOCO DUPLO BANNER] Evita prender foco do controle entre o card e o botao interno.
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.play_arrow, size: 18, color: Colors.black),
                                  SizedBox(width: 6),
                                  Text('Assistir Agora', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 58,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (imgUrl.isNotEmpty)
                            Image.network(VpsRamService.imgProxy(imgUrl, w: 420), fit: temBannerHorizontal ? BoxFit.cover : BoxFit.contain, alignment: const Alignment(0.0, -0.2), cacheWidth: 420, loadingBuilder: (_, child, progress) => progress == null ? child : (ColoredBox(color:const Color(0xFF141821))), errorBuilder: (_,__,___)=>ColoredBox(color:const Color(0xFF141821)), gaplessPlayback: true), // [BLINDADO - MEMCACHE LEVE BANNER]
                          Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Color(0xFF111621), Colors.transparent], stops: [0.0, 0.22]))),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          Positioned(
            right: 14, bottom: 10,
            child: Row(
              children: List.generate(filmes.length, (i) {
                final ativo = i == _bannerAtual;
                return AnimatedContainer(duration: const Duration(milliseconds: 250), margin: const EdgeInsets.symmetric(horizontal: 3), width: ativo ? 18 : 7, height: 7, decoration: BoxDecoration(color: ativo ? const Color(0xFFE50914) : Colors.white38, borderRadius: BorderRadius.circular(4)));
              }),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildLinha5Series(List<ObraAgrupada> series) {
    return Row(
      children: List.generate(5, (index) {
        if (index >= series.length) {
          return Expanded(child: Container(margin: EdgeInsets.only(right: index < 4 ? 8 : 0), decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10))));
        }
        final serie = series[index];
        final thumb = (serie.bannerUrl != null && serie.bannerUrl!.isNotEmpty) ? serie.bannerUrl! : serie.capaUrl;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index < 4 ? 8 : 0),
            child: _TvFocusCard(
              onTap: () => widget.onAbrirObra(serie),
              borderRadius: 10,
              child: Container(
                decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumb.isNotEmpty) Image.network(VpsRamService.imgProxy(thumb, w: 320), fit: BoxFit.cover, alignment: const Alignment(0.0, -0.2), cacheWidth: 320, gaplessPlayback: true),
                    Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent]))),
                    Positioned(
                      left: 6, right: 6, bottom: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(serie.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                          Text('Série • ${serie.anoInt > 0 ? serie.ano : "2026"}', style: const TextStyle(color: Colors.white70, fontSize: 9.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildColuna3JogosAoVivo() {
    if (_carregandoJogos) {
      return Container(decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(14)), child: const Center(child: CircularProgressIndicator(color: Color(0xFFE50914))));
    }
    final jogo1 = _jogosAoVivo.isNotEmpty ? _jogosAoVivo[0] : null;
    final jogo2 = _jogosAoVivo.length > 1 ? _jogosAoVivo[1] : null;
    final jogo3 = _jogosAoVivo.length > 2 ? _jogosAoVivo[2] : null;

    return Column(
      children: [
        Expanded(flex: 52, child: _buildCardJogoAoVivo(jogo1, grande: true)),
        const SizedBox(height: 10),
        Expanded(
          flex: 48,
          child: Row(
            children: [
              Expanded(child: _buildCardJogoAoVivo(jogo2, grande: false)),
              const SizedBox(width: 10),
              Expanded(child: _buildCardJogoAoVivo(jogo3, grande: false)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCardJogoAoVivo(JogoAoVivoInfo? jogo, {required bool grande}) {
    return _TvFocusCard(
      onTap: () => _abrirCanalEsportivoParaJogo(jogo ?? JogoAoVivoInfo(id: 'sports_live', campeonato: 'Esportes', timeCasa: 'Esportes', timeFora: 'Ao Vivo', escudoCasa: '', escudoFora: '', placarCasa: '', placarFora: '', aoVivo: true, statusTexto: 'LIVE', emissora: 'SporTV', prioridade: 10)),
      borderRadius: 14,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1B2436), Color(0xFF101520)]), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
        child: jogo == null
            ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.sports_soccer, color: Colors.white54, size: 28), SizedBox(height: 6), Text('Canais Sports Ao Vivo', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold))]))
            : Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: jogo.aoVivo ? const Color(0xFFE50914) : Colors.blueGrey.shade800, borderRadius: BorderRadius.circular(5)),
                        child: Text(jogo.aoVivo ? '● LIVE' : jogo.statusTexto, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                      ),
                      Flexible(child: Text(jogo.campeonato, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 10))),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildEscudoTime(jogo.timeCasa, jogo.escudoCasa, grande ? 38 : 26),
                      Text(jogo.aoVivo ? '${jogo.placarCasa} x ${jogo.placarFora}' : 'VS', style: TextStyle(color: Colors.white, fontSize: grande ? 20 : 14, fontWeight: FontWeight.w900)),
                      _buildEscudoTime(jogo.timeFora, jogo.escudoFora, grande ? 38 : 26),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          // [BLINDADO - USA CACHE SPORTS]
                          'Assistir em: ${LiveSportsService.instance.nomeCanalExibicao(jogo, _canaisSportsCache)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (!jogo.aoVivo)
                        GestureDetector(
                          onTap: () {
                            final ativo = _lembretesJogos.contains(jogo.id);
                            setState(() {
                              if (ativo) {
                                _lembretesJogos.remove(jogo.id);
                              } else {
                                _lembretesJogos.add(jogo.id);
                              }
                            });
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 2),
                                content: Text(ativo ? 'Lembrete removido.' : 'Lembrete ativado para ${jogo.tituloPartida} (${jogo.statusTexto})!'),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(
                              _lembretesJogos.contains(jogo.id) ? Icons.notifications_active : Icons.notifications_none,
                              color: _lembretesJogos.contains(jogo.id) ? const Color(0xFFF5B82E) : Colors.white70,
                              size: 16,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildEscudoTime(String nome, String logoUrl, double size) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (logoUrl.isNotEmpty) Image.network(VpsRamService.imgProxy(logoUrl), width: size, height: size, cacheWidth: 64, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(Icons.shield, color: Colors.white54, size: size), gaplessPlayback: true) else Icon(Icons.shield, color: Colors.white54, size: size),
          const SizedBox(height: 4),
          Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildBarraPlataformasInferior() {
    final plataformas = [
      {'nome': 'Netflix', 'cor': const Color(0xFFE50914), 'aoVivo': false},
      {'nome': 'Prime Video', 'cor': const Color(0xFF00A8E1), 'aoVivo': false},
      {'nome': 'HBO Max', 'cor': const Color(0xFF7B2CBF), 'aoVivo': false},
      {'nome': 'Disney+', 'cor': const Color(0xFF113CCF), 'aoVivo': false},
      {'nome': 'ESPN', 'cor': const Color(0xFFD00000), 'aoVivo': true},
      {'nome': 'Premiere / SporTV', 'cor': const Color(0xFF1B8A3D), 'aoVivo': true},
      {'nome': 'Telecine', 'cor': const Color(0xFFFF6D00), 'aoVivo': false},
    ];
    return SizedBox(
      height: 58,
      child: Row(
        children: List.generate(plataformas.length, (i) {
          final p = plataformas[i];
          final nome = p['nome'] as String;
          final cor = p['cor'] as Color;
          final aoVivo = p['aoVivo'] as bool;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < plataformas.length - 1 ? 10 : 0),
              child: _TvFocusCard(
                onTap: () => _abrirPlataforma(nome, isCanalAoVivo: aoVivo),
                borderRadius: 12,
                child: Container(
                  decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(12), border: Border.all(color: cor.withOpacity(0.55), width: 1.4)),
                  child: Center(child: Text(nome, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.4))),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildFaixaContinuarAssistindo() {
    final visiveis = _continuarAssistindo.take(6).toList();
    final temMais = _continuarAssistindo.length > 6;
    final todasObras = _continuarAssistindo.map((e) => e['obra'] as ObraAgrupada).take(15).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.play_circle_outline_rounded, color: Color(0xFFF5B82E), size: 20),
            const SizedBox(width: 8),
            const Text(
              'Continuar Assistindo',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const Spacer(),
            if (temMais)
              _TvFocusCard(
                borderRadius: 16,
                focusScale: 1.05,
                onTap: () {
                  Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => TvFiltroScreen(
                      tituloPagina: 'Continuar Assistindo',
                      catalogoCompleto: todasObras,
                      onAbrirObra: widget.onAbrirObra,
                      onNavegarAba: _navegarParaAba,
                      onAlternarModoMobile: widget.onAlternarModoMobile,
                    ),
                  ));
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141923),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFF5B82E).withOpacity(0.7)),
                  ),
                  child: Text(
                    'Ver mais (${_continuarAssistindo.length})',
                    style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              )
            else
              Text(
                '${_continuarAssistindo.length} em andamento',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: visiveis.length >= 5 ? 118 : 138,
          child: Row(
            children: List.generate(visiveis.length >= 4 ? visiveis.length : 4, (i) {
              if (i >= visiveis.length) return const Expanded(child: SizedBox());
              final item = visiveis[i];
              final obra = item['obra'] as ObraAgrupada;
              final prog = (item['progresso'] as double).clamp(0.0, 1.0);
              final etiq = (item['etiqueta'] as String);
              final img = obra.bannerUrl.trim().isNotEmpty ? obra.bannerUrl : obra.capaUrl;
              final sub = etiq.isNotEmpty
                  ? etiq
                  : '${(prog * 100).round()}% assistido';
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i < visiveis.length - 1 ? 10 : 0),
                  child: _TvFocusCard(
                    borderRadius: 12,
                    onTap: () {
                      widget.onAbrirObra(obra);
                      Future.delayed(const Duration(seconds: 2), () {
                        if (mounted) _carregarContinuarAssistindo();
                      });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF141923),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white12),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (img.trim().isNotEmpty)
                            Image.network(
                              VpsRamService.imgProxy(img, w: 280),
                              fit: BoxFit.cover,
                              alignment: const Alignment(0.0, -0.2),
                              cacheWidth: 280,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF141821)),
                            )
                          else
                            const ColoredBox(color: Color(0xFF141821)),
                          Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: [Colors.black87, Colors.transparent],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 9,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  obra.titulo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  sub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 9.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(
                              value: prog,
                              minHeight: 3.5,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFF5B82E)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _TvFocusCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double borderRadius;
  final bool autofocus;
  final double focusScale;

  const _TvFocusCard({
    required this.child,
    required this.onTap,
    this.borderRadius = 12,
    this.autofocus = false,
    this.focusScale = 1.03,
  });

  @override
  State<_TvFocusCard> createState() => _TvFocusCardState();
}

class _TvFocusCardState extends State<_TvFocusCard> {
  // [BLINDADO - TV FOCUS CARD LEVE]
  // [BLINDADO - DPAD FLUIDO 60FPS TV] Foco leve sem BoxShadow GPU + scroll nao-bloqueante.
  final ValueNotifier<bool> _focused = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _focused.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Focus(
        autofocus: widget.autofocus,
        onFocusChange: (hasFocus) {
          if (_focused.value != hasFocus) _focused.value = hasFocus;
          if (hasFocus && mounted) {
            // [BLINDADO - THROTTLE SCROLL FOCO TV] Evita empilhar animacoes ao segurar D-pad.
            final agoraMs = DateTime.now().millisecondsSinceEpoch;
            if (agoraMs - _tvUltimoScrollFocoMs >= 85) {
              _tvUltimoScrollFocoMs = agoraMs;
              Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
              duration: const Duration(milliseconds: 85),
              curve: Curves.easeOutCubic,
            );
            }
          }
        },
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                  event.logicalKey == LogicalKeyboardKey.space ||
                  event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: ValueListenableBuilder<bool>(
            valueListenable: _focused,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              child: widget.child,
            ),
            builder: (context, isFocused, child) {
              return AnimatedScale(
                scale: isFocused ? widget.focusScale : 1.0,
                duration: const Duration(milliseconds: 70),
                curve: Curves.easeOut,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    border: Border.all(
                      color: isFocused ? const Color(0xFFF5B82E) : Colors.transparent,
                      width: isFocused ? 3.0 : 0.0,
                    ),
                  ),
                  child: child,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
