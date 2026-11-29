import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/midia_model.dart';
import '../services/live_sports_service.dart';
import '../services/supabase_service.dart';
import '../services/catalog_audit_service.dart';
import '../services/max_assistant_service.dart';
import '../services/app_updater_service.dart';
import '../widgets/cinema_widgets.dart';
import '../widgets/max_assistant_overlay.dart';
import '../widgets/perfis_usuario_screen.dart';
import 'player_screen.dart';
import 'tv_aux_screens.dart';

class TvHomeScreen extends StatefulWidget {
  final List<ObraAgrupada> catalogo;
  final Future<void> Function() onRefresh;
  final void Function(ObraAgrupada) onAbrirObra;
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
    'Início',
    'Filmes',
    'Séries',
    'Sports',
    'TV',
    'Kids',
    'Animes',
    'Max',
    'Procurar',
    'Favoritos',
  ];

  final PageController _bannerPageController = PageController();
  Timer? _autoSlideTimer;
  int _bannerAtual = 0;
  String _abaSelecionada = 'Início';

  List<JogoAoVivoInfo> _jogosAoVivo = [];
  bool _carregandoJogos = true;
  Map<String, Map<String, dynamic>> _progressoMap = {};

  List<ObraAgrupada> _cache6Filmes = const [];
  List<ObraAgrupada> _cache5Series = const [];
  List<ObraAgrupada> _cacheFilmes = const [];
  List<ObraAgrupada> _cacheSeries = const [];
  List<ObraAgrupada> _cacheKids = const [];
  List<ObraAgrupada> _cacheAnimes = const [];
  List<ObraAgrupada> _cacheCanaisSports = const [];
  List<ObraAgrupada> _cacheCanaisTv = const [];
  List<ObraAgrupada> _cacheTop10 = const [];

  @override
  void initState() {
    super.initState();
    _reconstruirIndiceCatalogo();
    _carregarProgresso();
    _carregarJogosEsporte();
    _iniciarCarrosselAutomatico();
    widget.abaExternaNotifier?.addListener(_onAbaExterna);
    MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: 'INÍCIO');
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) AppUpdaterService.verificarAtualizacao(context, silencioso: true);
    });
  }

  @override
  void didUpdateWidget(covariant TvHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.catalogo, widget.catalogo)) {
      _reconstruirIndiceCatalogo();
    }
  }

  void _onAbaExterna() {
    final idx = widget.abaExternaNotifier?.value;
    if (idx != null && idx >= 0 && idx < _abasSuperiores.length) {
      _navegarParaAba(_abasSuperiores[idx]);
    }
  }

  bool _ehCanalTv(ObraAgrupada o) {
    final c = SupabaseService.normalizarTexto(o.categoria);
    final g = SupabaseService.normalizarTexto(o.genero);
    final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
    if (c.contains('tv') || c.contains('canal') || c.contains('live') || c.contains('esporte') || c.contains('sport')) {
      return true;
    }
    if (g.contains('tv ao vivo') || t.contains('tv') || t.contains('livestream')) return true;
    if (o.fontes.isNotEmpty) {
      final u = o.fontes.first.urlStream.toLowerCase();
      if (u.contains('/live/') || u.endsWith('.ts')) return true;
    }
    return false;
  }

  bool _ehAnime(ObraAgrupada o) {
    final c = SupabaseService.normalizarTexto(o.categoria);
    final g = SupabaseService.normalizarTexto(o.genero);
    final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
    if (c.contains('anime') || g.contains('anime') || t.contains('anime')) return true;
    return CatalogAuditService.ehAnime(
      titulo: o.titulo,
      generos: o.genero.split(','),
      tags: o.tags,
      paisOrigem: o.pais,
      sinopse: o.sinopse,
    );
  }

  List<ObraAgrupada> _dedup(Iterable<ObraAgrupada> src) {
    final v = <String>{};
    return src.where((o) {
      if (o.capaUrl.isEmpty && o.bannerUrl.isEmpty) return false;
      final k = SupabaseService.normalizarTexto(o.titulo).replaceAll(RegExp(r'[^a-z0-9]'), '');
      return k.isNotEmpty && v.add(k);
    }).toList();
  }

  List<ObraAgrupada> _agruparCanaisIdenticos(Iterable<ObraAgrupada> lista) {
    final Map<String, ObraAgrupada> porNomeExato = {};
    for (final item in lista) {
      final chaveExata = item.titulo.trim().toLowerCase();
      if (!porNomeExato.containsKey(chaveExata)) {
        porNomeExato[chaveExata] = ObraAgrupada(
          chaveGrupo: item.chaveGrupo,
          titulo: item.titulo,
          tituloOriginal: item.tituloOriginal,
          categoria: item.categoria,
          capaUrl: item.capaUrl,
          bannerUrl: item.bannerUrl,
          sinopse: item.sinopse,
          genero: item.genero,
          ano: item.ano,
          notaImdb: item.notaImdb,
          tmdbId: item.tmdbId,
          pais: item.pais,
          emDestaque: item.emDestaque,
          ordemDestaque: item.ordemDestaque,
          aberturaSegundos: item.aberturaSegundos,
          tags: List<String>.from(item.tags),
          fontes: List<FonteMidia>.from(item.fontes),
        );
      } else {
        final existente = porNomeExato[chaveExata]!;
        final urlsExistentes = existente.fontes.map((f) => f.urlStream.trim()).toSet();
        for (final f in item.fontes) {
          if (f.urlStream.trim().isNotEmpty && urlsExistentes.add(f.urlStream.trim())) {
            existente.fontes.add(f);
          }
        }
      }
    }
    return porNomeExato.values.toList();
  }

  void _reconstruirIndiceCatalogo() {
    _cacheFilmes = _dedup(widget.catalogo.where((o) {
      final t = o.categoria.toLowerCase();
      return t.contains('filme') && !o.isSerie && !_ehCanalTv(o);
    }));

    _cacheSeries = _dedup(widget.catalogo.where((o) => o.isSerie && !_ehAnime(o)));

    _cacheKids = _dedup(widget.catalogo.where((o) {
      if (_ehAnime(o) || _ehCanalTv(o)) return false;
      final c = SupabaseService.normalizarTexto(o.categoria);
      final g = SupabaseService.normalizarTexto(o.genero);
      final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
      return c.contains('infantil') || c.contains('kids') || g.contains('infantil') || g.contains('animacao') || t.contains('kids');
    }));

    _cacheAnimes = _dedup(widget.catalogo.where(_ehAnime));

    final filmesOrd = List<ObraAgrupada>.from(_cacheFilmes)
      ..sort((a, b) {
        final aAlta = SupabaseService.estaEmAltaTmdbImdb(a) ? 1 : 0;
        final bAlta = SupabaseService.estaEmAltaTmdbImdb(b) ? 1 : 0;
        if (aAlta != bAlta) return bAlta.compareTo(aAlta);
        final cmpAno = b.anoInt.compareTo(a.anoInt);
        if (cmpAno != 0) return cmpAno;
        final aBan = a.bannerUrl.isNotEmpty ? 1 : 0;
        final bBan = b.bannerUrl.isNotEmpty ? 1 : 0;
        if (aBan != bBan) return bBan.compareTo(aBan);
        return b.notaImdb.compareTo(a.notaImdb);
      });
    _cache6Filmes = filmesOrd.take(6).toList();

    final seriesOrd = List<ObraAgrupada>.from(_cacheSeries)
      ..sort((a, b) {
        final aAlta = SupabaseService.estaEmAltaTmdbImdb(a) ? 1 : 0;
        final bAlta = SupabaseService.estaEmAltaTmdbImdb(b) ? 1 : 0;
        if (aAlta != bAlta) return bAlta.compareTo(aAlta);
        final cmpAno = b.anoInt.compareTo(a.anoInt);
        if (cmpAno != 0) return cmpAno;
        return b.notaImdb.compareTo(a.notaImdb);
      });
    _cache5Series = seriesOrd.take(5).toList();

    _cacheCanaisSports = _agruparCanaisIdenticos(
      widget.catalogo.where((o) {
        final tudo = SupabaseService.normalizarTexto('${o.titulo} ${o.categoria} ${o.genero} ${o.tags.join(" ")}');
        return tudo.contains('sport') ||
            tudo.contains('esporte') ||
            tudo.contains('espn') ||
            tudo.contains('premiere') ||
            tudo.contains('combate') ||
            tudo.contains('dazn') ||
            tudo.contains('caze') ||
            tudo.contains('futebol');
      }),
    );

    _cacheCanaisTv = _agruparCanaisIdenticos(widget.catalogo.where(_ehCanalTv));

    final pop = List<ObraAgrupada>.from(widget.catalogo.where((o) => !_ehCanalTv(o)))
      ..sort((a, b) => b.scorePopularidade.compareTo(a.scorePopularidade));
    _cacheTop10 = pop.take(10).toList();
  }

  Future<void> _carregarProgresso() async {
    final p = await SupabaseService.carregarProgressoAssistido();
    if (mounted) setState(() => _progressoMap = p);
  }

  void _iniciarCarrosselAutomatico() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || _cache6Filmes.isEmpty || !_bannerPageController.hasClients) return;
      final proximo = (_bannerAtual + 1) % _cache6Filmes.length;
      _bannerPageController.animateToPage(
        proximo,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  Future<void> _carregarJogosEsporte() async {
    try {
      final jogos = await LiveSportsService.instance.buscarJogosPrincipais();
      if (mounted) {
        setState(() {
          _jogosAoVivo = jogos;
          _carregandoJogos = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _carregandoJogos = false);
    }
  }

  @override
  void dispose() {
    widget.abaExternaNotifier?.removeListener(_onAbaExterna);
    _autoSlideTimer?.cancel();
    _bannerPageController.dispose();
    super.dispose();
  }

  List<ObraAgrupada> _obterCanaisPorTermos(List<String> termos) {
    return _agruparCanaisIdenticos(
      widget.catalogo.where((o) {
        final tudo = SupabaseService.normalizarTexto('${o.titulo} ${o.genero} ${o.categoria} ${o.tags.join(" ")}');
        return termos.any((t) => t.trim().isNotEmpty && tudo.contains(SupabaseService.normalizarTexto(t)));
      }),
    );
  }

  Future<void> _abrirCanalEsportivoParaJogo(JogoAoVivoInfo jogo) async {
    final emis = jogo.emissora.split(RegExp(r'[/,|]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final canaisSports = _obterCanaisPorTermos([...emis, 'espn', 'premiere', 'sportv', 'caze', 'tnt sports']);
    if (canaisSports.isNotEmpty) {
      var alvo = canaisSports.first;
      if (alvo.fontes.isEmpty) {
        final fontes = await SupabaseService.carregarFontesDaObra(alvo);
        if (fontes.isNotEmpty) alvo = alvo.copyWith(fontes: fontes);
      }
      if (alvo.fontes.isNotEmpty && mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CinemaPlayerScreen(obra: alvo, fonteInicial: alvo.fontes.first),
          ),
        );
        return;
      }
    }
    _navegarParaAba('Sports');
  }

  void _abrirBusca() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => TvBuscaScreen(catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra)))
        .then((_) => _carregarProgresso());
  }

  void _abrirFiltro([String tipo = 'Filmes']) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => TvFiltroScreen(
              tituloPagina: 'Filtro Avançado',
              catalogoCompleto: widget.catalogo,
              tipoInicial: tipo,
              onAbrirObra: widget.onAbrirObra,
              onNavegarAba: _navegarParaAba,
              onAlternarModoMobile: widget.onAlternarModoMobile,
            ),
          ),
        )
        .then((_) => _carregarProgresso());
  }

  void _abrirHistoricoFavoritos() {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => TvHistoricoFavoritosScreen(
              catalogoCompleto: widget.catalogo,
              onAbrirObra: widget.onAbrirObra,
              onAlternarModoMobile: widget.onAlternarModoMobile,
            ),
          ),
        )
        .then((_) => _carregarProgresso());
  }

  void _abrirSubpagina(String titulo, List<ObraAgrupada> itens, List<String> subfiltros, [String? inicial]) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => TvSubcategoriaScreen(
              titulo: titulo,
              itens: itens,
              subfiltros: subfiltros,
              filtroInicial: inicial,
              onAbrirObra: widget.onAbrirObra,
              onAbrirBusca: _abrirBusca,
              onAbrirFiltro: () => _abrirFiltro(titulo),
            ),
          ),
        )
        .then((_) => _carregarProgresso());
  }

  void _abrirTop100(String fonte, String categoria) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TvTop100RankingScreen(
          fonte: fonte,
          categoriaInicial: categoria,
          catalogo: widget.catalogo,
          onAbrirObra: widget.onAbrirObra,
          onAlternarModoMobile: widget.onAlternarModoMobile,
        ),
      ),
    );
  }

  void _navegarParaAba(String aba) {
    setState(() => _abaSelecionada = aba);
    final lower = aba.toLowerCase();
    MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: aba.toUpperCase());

    if (lower == 'início' || lower == 'inicio') return;
    if (lower == 'max') {
      MaxAssistantModal.abrir(context);
      setState(() => _abaSelecionada = 'Início');
      return;
    }
    if (lower == 'procurar') {
      _abrirBusca();
      setState(() => _abaSelecionada = 'Início');
      return;
    }
    if (lower == 'favoritos') {
      _abrirHistoricoFavoritos();
      setState(() => _abaSelecionada = 'Início');
      return;
    }
    if (lower == 'sports') {
      _abrirSubpagina('Sports', _cacheCanaisSports.isNotEmpty ? _cacheCanaisSports : _cacheCanaisTv, const ['Todos']);
      setState(() => _abaSelecionada = 'Início');
      return;
    }
    if (lower == 'tv') {
      _abrirSubpagina('Canais de TV', _cacheCanaisTv, const ['Todos']);
      setState(() => _abaSelecionada = 'Início');
      return;
    }

    String filtroTipo = 'Filmes';
    List<ObraAgrupada> base = _cacheFilmes;
    List<String> subfiltros = const ['Todos', 'Ação', 'Suspense', 'Mistério', 'Drama', 'Comédia', 'Crime', 'Ficção científica', 'Terror'];

    if (lower == 'séries' || lower == 'series') {
      filtroTipo = 'Séries';
      base = _cacheSeries;
      subfiltros = const ['Todos', 'Ação', 'Drama', 'Crime', 'Suspense', 'Mistério', 'Ficção científica', 'Netflix', 'Disney', 'Globoplay'];
    } else if (lower == 'kids') {
      filtroTipo = 'Kids';
      base = _cacheKids;
      subfiltros = const ['Todos', 'Animação', 'Aventura', 'Comédia', 'Disney'];
    } else if (lower == 'animes') {
      filtroTipo = 'Anime';
      base = _cacheAnimes;
      subfiltros = const ['Todos', 'Ação', 'Aventura', 'Fantasia', 'Shonen'];
    }

    _abrirSubpagina(filtroTipo, base, subfiltros);
    setState(() => _abaSelecionada = 'Início');
  }

  void _abrirPlataforma(String nomePlataforma, {bool isCanalAoVivo = false}) {
    if (isCanalAoVivo) {
      final termos = nomePlataforma.toLowerCase().contains('espn')
          ? ['espn']
          : ['premiere', 'sportv', 'tnt sports', 'caze'];
      final canais = _obterCanaisPorTermos(termos);
      _abrirSubpagina(nomePlataforma, canais.isNotEmpty ? canais : _cacheCanaisSports, const ['Todos']);
      return;
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => TvFiltroScreen(
              tituloPagina: nomePlataforma,
              catalogoCompleto: widget.catalogo,
              filtroPlataforma: nomePlataforma,
              onAbrirObra: widget.onAbrirObra,
              onNavegarAba: _navegarParaAba,
              onAlternarModoMobile: widget.onAlternarModoMobile,
            ),
          ),
        )
        .then((_) => _carregarProgresso());
  }

  @override
  Widget build(BuildContext context) {
    final todosContinuar = widget.catalogo.where((o) => _progressoMap.containsKey(o.chaveGrupo)).toList();
    final continuarVod = todosContinuar.where((o) => !_ehCanalTv(o)).toList();
    final continuarTv = _agruparCanaisIdenticos(todosContinuar.where(_ehCanalTv));

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      body: SafeArea(
        child: Column(
          children: [
            _buildBarraSuperior(),
            Expanded(
              child: ListView(
                cacheExtent: 360,
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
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
                              Expanded(flex: 66, child: _buildCarrossel6Filmes(_cache6Filmes)),
                              const SizedBox(height: 10),
                              Expanded(flex: 34, child: _buildLinha5Series(_cache5Series)),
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
                  const SizedBox(height: 22),
                  if (continuarVod.isNotEmpty)
                    _buildPrateleira(
                      titulo: 'Continuar Assistindo',
                      itens: continuarVod,
                      mostrarProgresso: true,
                    ),
                  if (continuarTv.isNotEmpty)
                    _buildPrateleira(
                      titulo: 'Continuar Assistindo TV',
                      itens: continuarTv,
                      mostrarProgresso: false,
                    ),
                  if (_cacheTop10.isNotEmpty)
                    _buildPrateleira(
                      titulo: 'Top 10 em Alta',
                      itens: _cacheTop10,
                      numerado: true,
                    ),
                  if (_cacheFilmes.isNotEmpty)
                    _buildPrateleira(
                      titulo: 'Filmes Recentes',
                      itens: _cacheFilmes.take(15).toList(),
                      onVerTodos: () => _navegarParaAba('Filmes'),
                    ),
                  if (_cacheSeries.isNotEmpty)
                    _buildPrateleira(
                      titulo: 'Séries em Destaque',
                      itens: _cacheSeries.take(15).toList(),
                      onVerTodos: () => _navegarParaAba('Séries'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBarraSuperior() {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: Color(0xFF0D111A),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: Row(
        children: [
          const CinemaLogoWidget(height: 30, width: 104),
          const SizedBox(width: 14),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _abasSuperiores.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final aba = _abasSuperiores[index];
                final selecionada = aba == _abaSelecionada;
                return Center(
                  child: CinemaFocusBox(
                    autofocus: index == 0,
                    onTap: () => _navegarParaAba(aba),
                    borderRadius: 20,
                    scaleOnFocus: 1.06,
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
                          fontWeight: selecionada ? FontWeight.w800 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          PerfilChipTopButton(
            onTap: () => PerfisSelectionOverlay.abrir(
              context,
              onPerfilSelecionado: () {
                if (mounted) {
                  _carregarProgresso();
                  setState(() {});
                }
              },
            ),
          ),
          const SizedBox(width: 6),
          TopIconeComTooltip(
            icon: Icons.playlist_add_rounded,
            label: 'Pedidos',
            onPressed: () => PedidosScreenModal.abrir(context),
          ),
          const SizedBox(width: 6),
          TopIconeComTooltip(
            icon: Icons.filter_alt_outlined,
            label: 'Filtro Avançado',
            onPressed: () => _abrirFiltro('Filmes'),
          ),
          const SizedBox(width: 6),
          TopIconeComTooltip(
            icon: Icons.emoji_events_outlined,
            label: 'Top 100 IMDb',
            onPressed: () => _abrirTop100('imdb', 'Filmes'),
          ),
          const SizedBox(width: 6),
          TopIconeComTooltip(
            icon: Icons.system_update,
            label: 'Atualizar App',
            onPressed: () => AppUpdaterService.verificarAtualizacao(context, silencioso: false),
          ),
          const SizedBox(width: 6),
          TopIconeComTooltip(
            icon: Icons.smartphone,
            label: 'Modo Celular',
            onPressed: widget.onAlternarModoMobile,
          ),
        ],
      ),
    );
  }

  Widget _buildCarrossel6Filmes(List<ObraAgrupada> filmes) {
    if (filmes.isEmpty) {
      return Container(
        decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(14)),
        child: const Center(child: Text('Carregando lançamentos em alta...', style: TextStyle(color: Colors.white60))),
      );
    }
    final idxSeguro = _bannerAtual.clamp(0, filmes.length - 1);
    final filme = filmes[idxSeguro];
    final temBannerHorizontal = filme.bannerUrl.trim().isNotEmpty;
    final imgUrl = temBannerHorizontal ? filme.bannerUrl : filme.capaUrl;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, ev) {
        if (ev is KeyDownEvent && filmes.length > 1) {
          if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
            setState(() => _bannerAtual = (idxSeguro + 1) % filmes.length);
            return KeyEventResult.handled;
          }
          if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
            setState(() => _bannerAtual = (idxSeguro - 1 + filmes.length) % filmes.length);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: CinemaFocusBox(
        onTap: () => widget.onAbrirObra(filme),
        borderRadius: 14,
        scaleOnFocus: 1.015,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF121722),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 42,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      color: const Color(0xFF111621),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)),
                            child: Text(
                              'EM ALTA • ${filme.anoInt > 0 ? filme.ano : "2026"}',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            filme.titulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '★ ${filme.notaImdb.toStringAsFixed(1)} IMDb  •  ${filme.genero}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            filme.sinopse.isNotEmpty ? filme.sinopse : 'Lançamento disponível no catálogo CineMAX.',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow_rounded, size: 18, color: Colors.black),
                                SizedBox(width: 4),
                                Text('Assistir Agora', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12)),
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
                          CachedNetworkImage(
                            key: ValueKey('hero_${filme.chaveGrupo}_$idxSeguro'),
                            imageUrl: imgUrl,
                            fit: temBannerHorizontal ? BoxFit.cover : BoxFit.contain,
                            alignment: const Alignment(0.0, -0.2),
                            memCacheWidth: 800,
                            fadeInDuration: Duration.zero,
                          ),
                        Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [Color(0xFF111621), Colors.transparent],
                              stops: [0.0, 0.24],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                right: 14,
                bottom: 10,
                child: Row(
                  children: List.generate(filmes.length, (i) {
                    final ativo = i == idxSeguro;
                    return GestureDetector(
                      onTap: () => setState(() => _bannerAtual = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: ativo ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: ativo ? const Color(0xFFF5B82E) : Colors.white38,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLinha5Series(List<ObraAgrupada> series) {
    return Row(
      children: List.generate(5, (index) {
        if (index >= series.length) {
          return Expanded(
            child: Container(
              margin: EdgeInsets.only(right: index < 4 ? 8 : 0),
              decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10)),
            ),
          );
        }
        final serie = series[index];
        final thumb = serie.bannerUrl.isNotEmpty ? serie.bannerUrl : serie.capaUrl;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index < 4 ? 8 : 0),
            child: CinemaFocusBox(
              onTap: () => widget.onAbrirObra(serie),
              borderRadius: 10,
              scaleOnFocus: 1.04,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF141923),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (thumb.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: thumb,
                        fit: BoxFit.cover,
                        alignment: const Alignment(0.0, -0.2),
                        memCacheWidth: 320,
                        fadeInDuration: Duration.zero,
                      ),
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
                      left: 6,
                      right: 6,
                      bottom: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            serie.titulo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Série • ${serie.anoInt > 0 ? serie.ano : "2026"}',
                            style: const TextStyle(color: Colors.white70, fontSize: 9.5),
                          ),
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
      return Container(
        decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(14)),
        child: const Center(child: CircularProgressIndicator(color: Color(0xFFF5B82E))),
      );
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
    return CinemaFocusBox(
      onTap: () => jogo != null ? _abrirCanalEsportivoParaJogo(jogo) : _navegarParaAba('Sports'),
      borderRadius: 14,
      scaleOnFocus: 1.03,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1B2436), Color(0xFF101520)],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
        ),
        child: jogo == null
            ? const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.sports_soccer, color: Color(0xFFF5B82E), size: 28),
                    SizedBox(height: 6),
                    Text('Canais Sports Ao Vivo', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: jogo.aoVivo ? const Color(0xFFE50914) : Colors.blueGrey.shade800,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          jogo.aoVivo ? '● LIVE' : jogo.statusTexto,
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          jogo.campeonato,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildEscudoTime(jogo.timeCasa, jogo.escudoCasa, grande ? 36 : 24),
                      Text(
                        jogo.aoVivo ? '${jogo.placarCasa} x ${jogo.placarFora}' : 'VS',
                        style: TextStyle(color: Colors.white, fontSize: grande ? 19 : 13, fontWeight: FontWeight.w900),
                      ),
                      _buildEscudoTime(jogo.timeFora, jogo.escudoFora, grande ? 36 : 24),
                    ],
                  ),
                  Text(
                    'Assistir em ${jogo.emissora}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 10.5, fontWeight: FontWeight.w700),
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
          if (logoUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: logoUrl,
              width: size,
              height: size,
              fit: BoxFit.contain,
              errorWidget: (_, __, ___) => Icon(Icons.shield, color: Colors.white54, size: size),
            )
          else
            Icon(Icons.shield, color: Colors.white54, size: size),
          const SizedBox(height: 4),
          Text(
            nome,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
          ),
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
      height: 54,
      child: Row(
        children: List.generate(plataformas.length, (i) {
          final p = plataformas[i];
          final nome = p['nome'] as String;
          final cor = p['cor'] as Color;
          final aoVivo = p['aoVivo'] as bool;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i < plataformas.length - 1 ? 10 : 0),
              child: CinemaFocusBox(
                onTap: () => _abrirPlataforma(nome, isCanalAoVivo: aoVivo),
                borderRadius: 12,
                scaleOnFocus: 1.04,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF141923),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cor.withOpacity(0.6), width: 1.4),
                  ),
                  child: Center(
                    child: Text(
                      nome,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildPrateleira({
    required String titulo,
    required List<ObraAgrupada> itens,
    bool numerado = false,
    bool mostrarProgresso = false,
    VoidCallback? onVerTodos,
  }) {
    if (itens.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo,
                  style: const TextStyle(color: Colors.white, fontSize: 17.5, fontWeight: FontWeight.w800),
                ),
              ),
              if (onVerTodos != null)
                CinemaFocusBox(
                  onTap: onVerTodos,
                  borderRadius: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161B26),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFF5B82E).withOpacity(0.55)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Ver todos', style: TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w800, fontSize: 12.5)),
                        SizedBox(width: 4),
                        Icon(Icons.arrow_forward_ios_rounded, color: Color(0xFFF5B82E), size: 12),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FocusTraversalGroup(
            child: SizedBox(
              height: 248,
              child: ListView.separated(
                clipBehavior: Clip.none,
                scrollDirection: Axis.horizontal,
                itemCount: itens.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (_, idx) {
                  final obra = itens[idx];
                  final prog = mostrarProgresso
                      ? (_progressoMap[obra.chaveGrupo]?['progresso'] as double?)
                      : null;
                  return TvPosterCard(
                    obra: obra,
                    rankNumero: numerado ? idx + 1 : null,
                    progresso: prog,
                    onTap: () => widget.onAbrirObra(obra),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
