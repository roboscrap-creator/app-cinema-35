import 'package:flutter/services.dart';
import '../services/vps_ram_service.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import '../models/midia_model.dart';
import '../services/supabase_service.dart';
import '../services/live_sports_service.dart';
import '../services/usuario_acesso_service.dart';
import '../widgets/max_assistant_overlay.dart';
import '../widgets/cinema_widgets.dart';

class TvFiltroScreen extends StatefulWidget {
  final String tituloPagina;
  final List<ObraAgrupada> catalogoCompleto;
  final String? filtroTipo;
  final String? filtroPlataforma;
  final String? filtroGeneroInicial;
  final bool isKids;
  final Function(ObraAgrupada) onAbrirObra;
  final Function(String)? onNavegarAba;
  final VoidCallback? onAlternarModoMobile;

  const TvFiltroScreen({
    super.key,
    this.tituloPagina = 'Explorar Catálogo',
    List<ObraAgrupada>? catalogoCompleto,
    List<ObraAgrupada>? catalogo,
    this.filtroTipo,
    this.filtroPlataforma,
    this.filtroGeneroInicial,
    this.isKids = false,
    required this.onAbrirObra,
    this.onNavegarAba,
    this.onAlternarModoMobile,
  }) : catalogoCompleto = catalogoCompleto ?? catalogo ?? const [];

  @override
  State<TvFiltroScreen> createState() => _TvFiltroScreenState();
}

// [BLINDADO - KEEP ALIVE SCROLL TV] Mantem posicao de rolagem ao trocar de aba.
class _TvFiltroScreenState extends State<TvFiltroScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  List<ObraAgrupada>? _catalogoPlataformaResolvido;
  bool _carregandoPlataforma = false;
  String _generoSelecionado = 'Todos';
  String _ordenacao = 'lancamentos';
  int _limiteExibido = 60;
  // [BLINDADO - SCROLL INFINITO NUVEM TVFILTRO]
  List<ObraAgrupada> _nuvemItens = [];
  int _janelaOffset = 0;
  int _proxOffset = 0;
  int _nuvemTotal = 0;
  bool _carregandoNuvem = false;
  bool _fimNuvem = false;
  int _nuvemToken = 0;
  Timer? _ramLoopTimer;

  bool get _usaPaginacaoNuvem {
    if (widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty) return false;
    final t = widget.tituloPagina.toLowerCase();
    return t.contains('filme') || t.contains('série') || t.contains('serie') || t.contains('anime') || t.contains('kid') || t.contains('infantil') || t == 'tv' || t.contains('sport');
  }

  // [BLINDADO - JANELA DESLIZANTE NUVEM E LIMPEZA RAM 15S]
  Future<void> _carregarMaisNuvem({bool reset = false, bool paraCima = false}) async {
    if (!_usaPaginacaoNuvem) return;
    if (!reset && _carregandoNuvem) return;
    if (!reset && !paraCima && _fimNuvem) return;
    if (!reset && paraCima && _janelaOffset <= 0) return;
    final token = ++_nuvemToken;
    if (mounted) setState(() { _carregandoNuvem = true; if (reset) { _nuvemItens = []; _janelaOffset = 0; _proxOffset = 0; _fimNuvem = false; } });
    final off = reset ? 0 : (paraCima ? (_janelaOffset - 60).clamp(0, _janelaOffset) : _proxOffset);
    Map<String, dynamic> res;
    try {
      res = await SupabaseService.carregarPaginaCatalogoNuvem(
        aba: widget.tituloPagina, genero: _generoSelecionado, ordenacao: _ordenacao, offset: off, limit: 60,
      );
    } catch (_) {
      if (mounted && token == _nuvemToken && _carregandoNuvem) {
        setState(() => _carregandoNuvem = false);
      }
      return;
    }
    if (!mounted || token != _nuvemToken) return;
    final novos = (res['itens'] as List<ObraAgrupada>? ?? <ObraAgrupada>[]);
    final tot = (res['total'] as int? ?? 0);
    setState(() {
      if (reset) {
        _nuvemItens = List<ObraAgrupada>.from(novos);
        _proxOffset = 60;
      } else if (paraCima) {
        final vistos = _nuvemItens.map((e) => '${e.tmdbId}_${e.titulo}').toSet();
        final pref = novos.where((it) => vistos.add('${it.tmdbId}_${it.titulo}')).toList();
        _nuvemItens.insertAll(0, pref);
        _janelaOffset = off; _fimNuvem = false;
        if (_nuvemItens.length > 120) _nuvemItens.removeRange(120, _nuvemItens.length);
      } else {
        final vistos = _nuvemItens.map((e) => '${e.tmdbId}_${e.titulo}').toSet();
        for (final it in novos) { if (vistos.add('${it.tmdbId}_${it.titulo}')) _nuvemItens.add(it); }
        _proxOffset += 60;
        while (_nuvemItens.length > 120) { _nuvemItens.removeRange(0, 60); _janelaOffset += 60; }
        // [BLINDADO - NUNCA TRAVA FIM NUVEM POR DEDUP]
        if (novos.isEmpty) _fimNuvem = true;
      }
      if (tot > 0) _nuvemTotal = tot;
      _carregandoNuvem = false;
    });
    _preCapas(novos);
  }
  void _preCapas(List<ObraAgrupada> l){ /* [BLINDADO - SEM PRECACHE LOCAL] */ }
  List<JogoAoVivoInfo> _jogosDoDia = [];
  List<ObraAgrupada> _baseCache = [];
  List<String> _generosCache = const ['Todos'];
  List<String> _ordemCustomTv = [];
  static const String _prefOrdemTv = 'cinemax_ordem_abas_tv_v1';
  final ScrollController _scrollController = ScrollController();

  static const List<String> _abasTopo = [
    'Início', 'Filmes', 'Séries', 'Jogos', 'Sports', 'TV', 'Kids', 'Animes', 'Procurar', 'Favoritos'
  ];

  @override
  void initState() {
    super.initState();
    if (widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty) {
      _carregandoPlataforma = true;
      SupabaseService.filtrarPorPlataformaOficial(
        widget.filtroPlataforma!,
        widget.catalogoCompleto,
      ).then((filtrados) {
        if (mounted) {
          setState(() {
            _catalogoPlataformaResolvido = filtrados;
            _carregandoPlataforma = false;
            _generosCache = _extrairGenerosDisponiveis(filtrados);
            _recalcularBase();
          });
        }
      }).catchError((_) {
        if (mounted) setState(() => _carregandoPlataforma = false);
      });
    }
    if (widget.filtroGeneroInicial != null && widget.filtroGeneroInicial!.isNotEmpty) {
      _generoSelecionado = widget.filtroGeneroInicial!;
    }
    _generosCache = _extrairGenerosDisponiveis(widget.catalogoCompleto);
    if (_isAbaTv) _carregarOrdemTv();
    _recalcularBase();
    SupabaseService.catalogoAtualizadoNotifier.addListener(_onNotasAtualizadas);
    if (widget.tituloPagina.toLowerCase().contains('sport')) {
      final eventosEsporte = widget.catalogoCompleto.where(SupabaseService.ehEventoEsportivo).toList();
      LiveSportsService.instance.buscarJogosPrincipais().then((lista) {
        if (mounted) setState(() => _jogosDoDia = lista);
      });
    }
    // [BLINDADO - SCROLL SEM DISPARO INFINITO] So aumenta limite se ainda houver itens para mostrar.
    if (_usaPaginacaoNuvem) {
      Future.microtask(() => _carregarMaisNuvem(reset: true));
    }
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.pixels >= pos.maxScrollExtent - 500) {
        if (_usaPaginacaoNuvem) _carregarMaisNuvem(reset: false);
        else if (_limiteExibido < _baseCache.length) setState(() => _limiteExibido += 60);
      } else if (pos.pixels <= 300 && _usaPaginacaoNuvem && _janelaOffset > 0) {
        _carregarMaisNuvem(paraCima: true);
      }
    });
  }

  void _recalcularBase() {
    _baseCache = _filtrarBase();
  }

  // [BLINDADO - FILTRO DIDUPDATEWIDGET] Atualiza Favoritos e Top 100 quando o Future conclui.
  @override
  void didUpdateWidget(covariant TvFiltroScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalogoCompleto != widget.catalogoCompleto) {
      _generosCache = _extrairGenerosDisponiveis(widget.catalogoCompleto);
      _recalcularBase();
    }
  }

  void _onNotasAtualizadas() {
    if (!mounted) return;
    setState(_recalcularBase);
  }

  @override
  void dispose() {
    SupabaseService.catalogoAtualizadoNotifier.removeListener(_onNotasAtualizadas);
    _ramLoopTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _carregarOrdemTv() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_prefOrdemTv) ?? [];
      if (saved.isNotEmpty && mounted) {
        setState(() {
          _ordemCustomTv = saved;
          _generosCache = _extrairGenerosDisponiveis(widget.catalogoCompleto);
        });
      }
    } catch (_) {}
  }

  Future<void> _abrirModalOrdenarTv() async {
    final listaEdit = _generosCache.where((g) => g != 'Todos').toList();
    if (listaEdit.isEmpty) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          void mover(int de, int para) {
            if (para < 0 || para >= listaEdit.length) return;
            setModal(() {
              final item = listaEdit.removeAt(de);
              listaEdit.insert(para, item);
            });
          }
          return AlertDialog(
            backgroundColor: const Color(0xFF141923),
            title: const Text('Ordenar categorias da TV', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 380,
              height: 360,
              child: ReorderableListView.builder(
                buildDefaultDragHandles: true,
                itemCount: listaEdit.length,
                onReorder: (oldIdx, newIdx) {
                  setModal(() {
                    if (newIdx > oldIdx) newIdx -= 1;
                    final item = listaEdit.removeAt(oldIdx);
                    listaEdit.insert(newIdx, item);
                  });
                },
                itemBuilder: (c, i) {
                  final nome = listaEdit[i];
                  return ListTile(
                    key: ValueKey('tv_cat_$nome'),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    title: Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_upward, color: Colors.amber, size: 18),
                          onPressed: i == 0 ? null : () => mover(i, i - 1),
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_downward, color: Colors.amber, size: 18),
                          onPressed: i == listaEdit.length - 1 ? null : () => mover(i, i + 1),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove(_prefOrdemTv);
                  if (mounted) {
                    setState(() {
                      _ordemCustomTv = [];
                      _generosCache = _extrairGenerosDisponiveis(widget.catalogoCompleto);
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Restaurar padrão', style: TextStyle(color: Colors.white60)),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar', style: TextStyle(color: Colors.white70)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE50914), foregroundColor: Colors.white),
                onPressed: () async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setStringList(_prefOrdemTv, listaEdit);
                  if (mounted) {
                    setState(() {
                      _ordemCustomTv = List<String>.from(listaEdit);
                      _generosCache = _extrairGenerosDisponiveis(widget.catalogoCompleto);
                    });
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Salvar ordem'),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _isAbaTv => widget.tituloPagina.trim().toLowerCase() == 'tv';

  int _prioridadeTvItem(ObraAgrupada o) {
    final txt = SupabaseService.normalizarTexto('${o.titulo} ${o.genero} ${o.categoria}');
    const termosFim = ['24h', '24hs', 'cinema tv', 'anime', 'desenho', 'novela', 'romance', 'filme', 'serie', 'document'];
    if (termosFim.any((t) => txt.contains(t))) return 3;
    const termosAbertos = ['globo', 'sbt', 'record', 'band', 'redetv', 'rede tv', 'cultura', 'tv aberta', 'abertos'];
    if (termosAbertos.any((t) => txt.contains(t))) return 0;
    const termosPpv = ['pay-per-view', 'pay per view', 'ppv', 'premiere', 'combate', 'sportv', 'espn', 'tnt', 'hbo', 'telecine', 'megapix', 'warner', 'axn', 'sony', 'star', 'discovery', 'history', 'natgeo', 'cnn', 'globonews', 'multishow', 'viva', 'gnt'];
    if (termosPpv.any((t) => txt.contains(t))) return 1;
    return 2;
  }

  int _prioridadeChipTv(String g) {
    final low = SupabaseService.normalizarTexto(g);
    if (low.contains('globo') || low.contains('abert')) return 0;
    if (low.contains('pay') || low.contains('ppv') || low.contains('premiere') || low.contains('esport') || low.contains('varied') || low.contains('notic')) return 1;
    if (low.contains('24h') || low.contains('cinema') || low.contains('anime') || low.contains('desenho') || low.contains('novela') || low.contains('filme') || low.contains('romance') || low.contains('serie')) return 3;
    return 2;
  }

  // [BLINDADO - CHIPS SEM DUPLICAR] Deduplica generos ignorando maiusculas/acentos e separa Filmes/Series.
  List<String> _extrairGenerosDisponiveis(List<ObraAgrupada> base) {
    // [BLINDADO - CACHE NORMALIZACAO GENEROS] Normaliza cada genero unico uma unica vez.
    // [BLINDADO - GENEROS ISOLADOS POR ABA] Separa categorias reais de TV, Sports, Animes e VOD sem misturar 24H.
    final titAba = widget.tituloPagina.trim().toLowerCase();
    final ehPlatCheck = widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty;
    if (!ehPlatCheck) {
      if (titAba == 'tv' || titAba.contains('tv ao vivo')) {
        final padraoTv = <String>[
          'Canais Abertos',
          'Esportes',
          'Filmes e Séries',
          'Notícias',
          'Infantil',
          'Documentários',
          'Variedades',
          '24H',
        ];
        if (_ordemCustomTv.isNotEmpty) {
          final ord = <String>[];
          for (final c in _ordemCustomTv) {
            if (padraoTv.contains(c) && !ord.contains(c)) ord.add(c);
          }
          for (final c in padraoTv) {
            if (!ord.contains(c)) ord.add(c);
          }
          return ['Todos', ...ord];
        }
        return ['Todos', ...padraoTv];
      }
      if (titAba.contains('sport')) {
        return const [
          'Todos',
          'Premiere',
          'SporTV',
          'ESPN',
          'Combate',
          'CazéTV',
          'HBO / Max',
          'TNT Sports',
          'Outros Esportes',
        ];
      }
      if (titAba.contains('anime')) {
        return const [
          'Todos',
          'Ação',
          'Aventura',
          'Fantasia',
          'Comédia',
          'Drama',
          'Ficção Científica',
          'Suspense',
          'Romance',
        ];
      }
    }
    final baseFiltrada = ehPlatCheck
        ? base
        : base.where((o) {
            if (titAba.contains('filme')) return !o.isSerie && !o.isTvAoVivo;
            if (titAba.contains('série') || titAba.contains('serie')) return o.isSerie && !o.isTvAoVivo;
            if (titAba.contains('kid') || titAba.contains('infantil')) return !o.isTvAoVivo;
            return true;
          }).toList();
    final Map<String, String> normCache = {};
    final contagem = <String, int>{};
    final rotuloPorChave = <String, String>{};
    final ehPlat = widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty;
    bool temFilmes = false;
    bool temSeries = false;

    for (final o in baseFiltrada) {
      final tLow = o.tipo.toLowerCase();
      if (tLow.contains('filme') && !o.isSerie) temFilmes = true;
      if (o.isSerie || tLow.contains('série') || tLow.contains('serie')) temSeries = true;
      for (final gRaw in o.generos) {
        final g = gRaw.trim();
        if (g.length <= 2) continue;
        final k = normCache.putIfAbsent(g, () => SupabaseService.normalizarTexto(g));
        if (k.isEmpty || k == 'todos' || k.contains('24h') || k.contains('novela') || k.contains('canais') || k.contains('tv ao vivo')) continue;
        if (ehPlat && (k == 'filmes' || k == 'filme' || k == 'series' || k == 'serie')) continue;
        // [BLINDADO - SUBABAS PLATAFORMA SEM MISTURA] Bloqueia nomes de plataformas e pastas M3U dentro das plataformas.
        if (ehPlat && (k.contains('netflix') || k.contains('hbo') || k.contains('prime') || k.contains('amazon') || k.contains('disney') || k.contains('star+') || k.contains('telecine') || k.contains('globoplay') || k.contains('paramount') || k.contains('apple') || k.contains('discovery') || k.contains('outros streams') || k.contains('em cartaz') || k.contains('legendad') || k.contains('dublad') || k.contains('pedidos') || k.contains('col.') || k.contains('lancamentos') || k.contains('dorama') || k.contains('turca') || k.contains('directv') || k == 'streaming' || k == 'pessoal')) continue;
        contagem[k] = (contagem[k] ?? 0) + 1;
        final atual = rotuloPorChave[k];
        if (atual == null || (atual == atual.toUpperCase() && g != g.toUpperCase())) {
          rotuloPorChave[k] = g;
        }
      }
    }

    final chaves = contagem.keys.toList()..sort((ka, kb) {
      final a = rotuloPorChave[ka] ?? ka;
      final b = rotuloPorChave[kb] ?? kb;
      if (_isAbaTv) {
        if (_ordemCustomTv.isNotEmpty) {
          final ia = _ordemCustomTv.indexOf(a);
          final ib = _ordemCustomTv.indexOf(b);
          if (ia != -1 && ib != -1) return ia.compareTo(ib);
          if (ia != -1) return -1;
          if (ib != -1) return 1;
        }
        final pa = _prioridadeChipTv(a);
        final pb = _prioridadeChipTv(b);
        if (pa != pb) return pa.compareTo(pb);
      }
      return (contagem[kb] ?? 0).compareTo(contagem[ka] ?? 0);
    });

    final ordenados = chaves.map((k) => rotuloPorChave[k] ?? k).toList();
    return [
      'Todos',
      if (ehPlat && temFilmes) 'Filmes',
      if (ehPlat && temSeries) 'Séries',
      ...ordenados,
    ];
  }

  List<ObraAgrupada> _filtrarBase() {
    // [BLINDADO - FILTRO PLATAFORMA FILMES] Chip Filmes/Series filtra pelo tipo real da obra e respeita ordenacao.
    if (widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty) {
      var listaPlat = List<ObraAgrupada>.from(_catalogoPlataformaResolvido ?? const []);
      if (_generoSelecionado != 'Todos') {
        final gNorm = SupabaseService.normalizarTexto(_generoSelecionado);
        if (gNorm == 'filmes' || gNorm == 'filme') {
          listaPlat = listaPlat.where((o) => o.tipo.toLowerCase().contains('filme') && !o.isSerie).toList();
        } else if (gNorm == 'series' || gNorm == 'serie') {
          listaPlat = listaPlat.where((o) => o.isSerie || o.tipo.toLowerCase().contains('série') || o.tipo.toLowerCase().contains('serie')).toList();
        } else {
          listaPlat = listaPlat.where((o) => SupabaseService.normalizarTexto(o.genero).contains(gNorm)).toList();
        }
      }
      listaPlat.sort((a, b) {
        if (_ordenacao == 'nota') {
          final cmpNota = b.notaImdb.compareTo(a.notaImdb);
          return cmpNota != 0 ? cmpNota : b.anoInt.compareTo(a.anoInt);
        } else if (_ordenacao == 'ano') {
          final cmpAno = b.anoInt.compareTo(a.anoInt);
          return cmpAno != 0 ? cmpAno : b.notaImdb.compareTo(a.notaImdb);
        } else if (_ordenacao == 'az') {
          return a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase());
        }
        return SupabaseService.compararRelevanciaCatalogo(a, b);
      });
      return listaPlat;
    }
    if (widget.tituloPagina.toLowerCase().contains('sport')) {
      return widget.catalogoCompleto.where((o) => o.isTvAoVivo && LiveSportsService.ehCanalEsportivoAoVivo(o)).toList();
    }

    var lista = widget.catalogoCompleto.where((o) {
      if (_isAbaTv) return o.isTvAoVivo;
      if (widget.isKids) {
        final g = o.genero.toLowerCase();
        final t = o.tipo.toLowerCase();
        return g.contains('infantil') || g.contains('kids') || g.contains('anima') || g.contains('família') || t.contains('kids');
      }
      if (widget.filtroTipo != null && widget.filtroTipo!.isNotEmpty) {
        final f = widget.filtroTipo!.toLowerCase();
        final t = o.tipo.toLowerCase();
        final g = o.genero.toLowerCase();
        if (f == 'anime') return t.contains('anime') || g.contains('anime');
        // [BLINDADO - REGRAS UNIFICADAS TV CELULAR] Mesma regra de Serie/Filme do Modo Celular.
        if (f == 'série' || f == 'serie') return SupabaseService.ehSerieCatalogo(o);
        if (f == 'filme') return SupabaseService.ehFilmeCatalogo(o);
      }
      if (widget.filtroPlataforma != null && widget.filtroPlataforma!.isNotEmpty) {
        final p = widget.filtroPlataforma!.toLowerCase();
        final tudo = '${o.titulo} ${o.genero} ${o.sinopse} ${o.tipo}'.toLowerCase();
        if (p == 'netflix') return tudo.contains('netflix');
        if (p == 'prime video') return tudo.contains('prime') || tudo.contains('amazon');
        if (p == 'hbo max') return tudo.contains('hbo') || tudo.contains('max');
        if (p == 'disney+') return tudo.contains('disney') || tudo.contains('pixar') || tudo.contains('marvel') || tudo.contains('star wars');
        if (p == 'telecine') return tudo.contains('telecine');
        return tudo.contains(p);
      }
      return true;
    }).toList();

    if (_generoSelecionado != 'Todos') {
      final gSel = _generoSelecionado.toLowerCase();
      lista = lista.where((o) => o.genero.toLowerCase().contains(gSel)).toList();
    }

    lista.sort((a, b) {
        if (_isAbaTv) {
          final pa = _prioridadeTvItem(a);
          final pb = _prioridadeTvItem(b);
          if (pa != pb) return pa.compareTo(pb);
        }
        if (_ordenacao == 'nota') {
          final cmpNota = b.notaImdb.compareTo(a.notaImdb);
          return cmpNota != 0 ? cmpNota : b.anoInt.compareTo(a.anoInt);
        } else if (_ordenacao == 'ano') {
          final cmpAno = b.anoInt.compareTo(a.anoInt);
          return cmpAno != 0 ? cmpAno : b.notaImdb.compareTo(a.notaImdb);
        } else if (_ordenacao == 'az') {
          return a.titulo.toLowerCase().compareTo(b.titulo.toLowerCase());
        }
        return SupabaseService.compararRelevanciaCatalogo(a, b);
      });
    return lista;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final baseTipo = _baseCache;
    final generos = _generosCache;
    final listaAtiva = _usaPaginacaoNuvem ? _nuvemItens : baseTipo; // [BLINDADO - NUVEM PURA SEM BASE LOCAL MISTURADA]
    final exibidos = _usaPaginacaoNuvem ? listaAtiva : listaAtiva.take(_limiteExibido).toList();
    final totalExibido = (_usaPaginacaoNuvem && _nuvemTotal > 0) ? _nuvemTotal : baseTipo.length;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${widget.tituloPagina} ($totalExibido)', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  ),
                  _buildSortChip('2026 → Antigos', 'lancamentos'),
                  const SizedBox(width: 8),
                  _buildSortChip('Melhor IMDb', 'nota'),
                  const SizedBox(width: 8),
                  _buildSortChip('A–Z', 'az'),
                ],
              ),
            ),
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  if (_isAbaTv)
                    Padding(
                      padding: const EdgeInsets.only(left: 24, right: 8),
                      child: OutlinedButton.icon(
                        onPressed: _abrirModalOrdenarTv,
                        icon: const Icon(Icons.swap_vert, size: 16, color: Colors.amber),
                        label: const Text('Ordenar', style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Colors.amber),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        ),
                      ),
                    ),
                  Expanded(
                    child: ListView.separated(
                      padding: EdgeInsets.fromLTRB(_isAbaTv ? 0 : 24, 0, 24, 0),
                scrollDirection: Axis.horizontal,
                itemCount: generos.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final gen = generos[index];
                  final ativo = gen == _generoSelecionado;
                  // [BLINDADO - FOCO CHIPS GENERO TV] Chips com borda dourada visivel no controle remoto.
                  return Center(
                    child: CinemaFocusBox(
                      borderRadius: 20,
                      // [BLINDADO - CHIP GENERO RECARREGA NUVEM] Recarrega a grade da nuvem ao trocar o chip de genero.
                      onTap: () {
                        if (_generoSelecionado == gen) return;
                        setState(() {
                          _generoSelecionado = gen;
                          _limiteExibido = 60;
                          _recalcularBase();
                        });
                        if (_usaPaginacaoNuvem) {
                          _carregarMaisNuvem(reset: true);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: ativo ? const Color(0xFFE50914) : const Color(0xFF161B26),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          gen,
                          style: TextStyle(color: ativo ? Colors.white : Colors.white70, fontSize: 12.5, fontWeight: ativo ? FontWeight.bold : FontWeight.w500),
                        ),
                      ),
                    ),
                  );
                },
              ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _carregandoPlataforma
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Color(0xFFE50914)),
                          SizedBox(height: 12),
                          Text('Carregando catálogo oficial...', style: TextStyle(color: Colors.white70, fontSize: 14)),
                        ],
                      ),
                    )
                  : CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        if (exibidos.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: Center(
                              child: _carregandoNuvem
                                  ? const Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(color: Color(0xFFF5B82E)), SizedBox(height: 12), Text('Carregando...', style: TextStyle(color: Colors.white70, fontSize: 15))]) // [BLINDADO - LOADING VISIVEL SUBABAS NUVEM]
                                  : const Text('Nenhum título encontrado neste filtro.', style: TextStyle(color: Colors.white60, fontSize: 16)),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                            sliver: SliverGrid(
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: MediaQuery.of(context).size.width > 700 ? 6 : 3,
                                childAspectRatio: 0.66,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final obra = exibidos[index];
                                  final subInfo = [
                                    if (obra.anoInt > 0) obra.ano,
                                    if (obra.notaImdb > 0) '★ ${obra.notaImdb.toStringAsFixed(1)}',
                                  ].join(' • ');
                                  // [BLINDADO - FOCO GRADE FILTRO TV] Todos os cards da grade com foco dourado visivel.
                                  return RepaintBoundary(
                                    child: CinemaFocusBox(
                                      autofocus: index == 0,
                                      onTap: () => widget.onAbrirObra(obra),
                                      borderRadius: 10,
                                      child: Container(
                                        decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                                        clipBehavior: Clip.antiAlias,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            CinemaPosterImage(obra: obra, memCacheWidth: 320, iconSize: 40),
                                            Positioned(
                                              left: 0, right: 0, bottom: 0,
                                              child: Container(
                                                padding: const EdgeInsets.all(8),
                                                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black, Colors.transparent])),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(obra.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                                    if (subInfo.isNotEmpty)
                                                      Text(subInfo, style: const TextStyle(color: Colors.amber, fontSize: 10)),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                                childCount: exibidos.length,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildFaixaJogosDoDia(List<ObraAgrupada> canaisSports) {
    if (!widget.tituloPagina.toLowerCase().contains('sport') || _jogosDoDia.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 4, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.sports_soccer, color: Color(0xFFE50914), size: 18),
              const SizedBox(width: 8),
              const Expanded(child: Text('Jogos & Esportes do Dia (Clique para Assistir Ao Vivo)', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold))),
              OutlinedButton.icon(onPressed: () => LiveSportsService.abrirModalTabelas(context), icon: const Icon(Icons.leaderboard_rounded, size: 16, color: Color(0xFFF5B82E)), label: const Text('Tabelas', style: TextStyle(color: Color(0xFFF5B82E), fontSize: 12, fontWeight: FontWeight.bold)), style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFFF5B82E)))),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 122,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _jogosDoDia.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, idx) {
                final jogo = _jogosDoDia[idx];
                // [BLINDADO - ABA SPORTS CRUZAMENTO LISTA PESSOAL]
                final canalM3u = UsuarioAcessoService.buscarCanalEsportivoNaLista(jogo.emissora);
                final canalCat = LiveSportsService.instance.encontrarCanalParaJogo(jogo, canaisSports);
                final canal = (canalCat != null && canalCat.fontes.isNotEmpty) ? canalCat : (canalM3u ?? canalCat);
                final nomeCanal = canal?.titulo ?? (jogo.emissora.isNotEmpty ? jogo.emissora : 'Canal Sports');
                return InkWell(
                  onTap: () {
                    if (canal != null) {
                      widget.onAbrirObra(canal);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Nenhum canal esportivo M3U encontrado para ${jogo.tituloPartida}.'),
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 260,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141923),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: jogo.aoVivo ? const Color(0xFFE50914) : Colors.white12,
                        width: jogo.aoVivo ? 1.5 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: jogo.aoVivo ? const Color(0xFFE50914) : Colors.white12,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                jogo.aoVivo ? '• LIVE' : jogo.statusTexto,
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                              ),
                            ),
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
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  if (jogo.escudoCasa.isNotEmpty)
                                    Image.network(VpsRamService.imgProxy(jogo.escudoCasa), width: 26, height: 26, cacheWidth: 64, errorBuilder: (_, __, ___) => const Icon(Icons.shield, color: Colors.white54, size: 22), gaplessPlayback: true),
                                  const SizedBox(height: 2),
                                  Text(jogo.timeCasa, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                jogo.aoVivo ? '${jogo.placarCasa} x ${jogo.placarFora}' : 'VS',
                                style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                children: [
                                  if (jogo.escudoFora.isNotEmpty)
                                    Image.network(VpsRamService.imgProxy(jogo.escudoFora), width: 26, height: 26, cacheWidth: 64, errorBuilder: (_, __, ___) => const Icon(Icons.shield, color: Colors.white54, size: 22), gaplessPlayback: true),
                                  const SizedBox(height: 2),
                                  Text(jogo.timeFora, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Assistir em: $nomeCanal',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // [BLINDADO - FOCO SORT CHIPS TV] Botoes de ordenacao com foco visivel no controle remoto.
  Widget _buildSortChip(String label, String value) {
    final ativo = _ordenacao == value;
    return CinemaFocusBox(
      onTap: () { setState(() { _ordenacao = value; _recalcularBase(); }); if (_usaPaginacaoNuvem) _carregarMaisNuvem(reset: true); },
      borderRadius: 20,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: ativo ? const Color(0xFFE50914) : const Color(0xFF161B26), borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      color: const Color(0xFF0D111A),
      child: Row(
        children: [
          // [BLINDADO - FOCO TOPBAR FILTRO TV] Seta voltar e abas do topo com CinemaFocusBox.
          CinemaFocusBox(
            borderRadius: 20,
            onTap: () => Navigator.of(context).pop(),
            child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.arrow_back, color: Colors.white)),
          ),
          const SizedBox(width: 6),
          const Text('CineMAX', style: TextStyle(color: Color(0xFFE50914), fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(width: 14),
          if (widget.onNavegarAba != null)
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _abasTopo.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, i) {
                  final aba = _abasTopo[i];
                  final ativa = aba.toLowerCase() == widget.tituloPagina.toLowerCase();
                  return Center(
                    child: CinemaFocusBox(
                      borderRadius: 20,
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.onNavegarAba!(aba);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                        decoration: BoxDecoration(
                          color: ativa ? const Color(0xFFE50914) : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(aba, style: TextStyle(color: Colors.white, fontWeight: ativa ? FontWeight.bold : FontWeight.w500)),
                      ),
                    ),
                  );
                },
              ),
            )
          else
            const Spacer(),
          const SizedBox(width: 8),
          MaxMicButton(onPressed: () => MaxAssistantModal.abrir(context)),
          if (widget.onAlternarModoMobile != null) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onAlternarModoMobile!();
              },
              icon: const Icon(Icons.smartphone, size: 16, color: Colors.white),
              label: const Text('Modo Celular', style: TextStyle(color: Colors.white, fontSize: 12)),
              style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.white24)),
            ),
          ],
        ],
      ),
    );
  }
}

class TvBuscaScreen extends StatefulWidget {
  final List<ObraAgrupada> catalogo;
  final Function(ObraAgrupada) onAbrirObra;

  const TvBuscaScreen({
    super.key,
    required this.catalogo,
    required this.onAbrirObra,
  });

  @override
  State<TvBuscaScreen> createState() => _TvBuscaScreenState();
}

class _TvBuscaScreenState extends State<TvBuscaScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _fnCampoBusca = FocusNode(debugLabel: 'busca_input');
  final FocusNode _fnPrimeiroCard = FocusNode(debugLabel: 'busca_card_0');
  List<ObraAgrupada> _resultados = [];
  // [BLINDADO - BUSCA DEBOUNCE TOKEN] Debounce 350ms e token anti-corrida na busca.
  Timer? _buscaDebounce;
  int _buscaToken = 0;

  @override
  void initState() {
    super.initState();
    _resultados = List<ObraAgrupada>.from(widget.catalogo);
    _fnCampoBusca.onKeyEvent = (_, e) {
      if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
      if (e.logicalKey == LogicalKeyboardKey.arrowDown && _resultados.isNotEmpty) {
        _fnCampoBusca.unfocus();
        _fnPrimeiroCard.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void dispose() {
    _buscaDebounce?.cancel();
    _fnCampoBusca.dispose();
    _fnPrimeiroCard.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  void _pesquisar(String termo) {
    _buscaDebounce?.cancel();
    final tok = ++_buscaToken;
    final q = termo.trim();
    if (q.isEmpty) {
      setState(() => _resultados = List<ObraAgrupada>.from(widget.catalogo));
      return;
    }
    _buscaDebounce = Timer(const Duration(milliseconds: 350), () async {
      final res = await SupabaseService.buscarComElencoEDiretores(q, widget.catalogo);
      if (mounted && tok == _buscaToken) setState(() => _resultados = res);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0D14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D111A),
        actions: [Center(child: Padding(padding: const EdgeInsets.only(right: 12), child: MaxMicButton(onPressed: () => MaxAssistantModal.abrir(context))))],
        title: TextField(
          controller: _ctrl,
          focusNode: _fnCampoBusca,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) {
            if (_resultados.isNotEmpty) {
              _fnCampoBusca.unfocus();
              _fnPrimeiroCard.requestFocus();
            }
          },
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Buscar filmes, séries, animes, atores ou diretores...',
            hintStyle: TextStyle(color: Colors.white38),
            border: InputBorder.none,
          ),
          onChanged: _pesquisar,
        ),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: MediaQuery.of(context).size.width > 700 ? 6 : 3,
          childAspectRatio: 0.66,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: _resultados.length,
        itemBuilder: (context, index) {
          final obra = _resultados[index];
          // [BLINDADO - FOCO BUSCA TV] Cards da busca com foco dourado visivel.
          return CinemaFocusBox(
            focusNode: index == 0 ? _fnPrimeiroCard : null,
            onTap: () => widget.onAbrirObra(obra),
            borderRadius: 10,
            child: Container(
              decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CinemaPosterImage(obra: obra, memCacheWidth: 320, iconSize: 38),
                  Positioned(
                    left: 0, right: 0, bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black, Colors.transparent])),
                      child: Text(obra.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class TvHistoricoFavoritosScreen extends StatelessWidget {
  final List<ObraAgrupada> catalogoCompleto;
  final Function(ObraAgrupada) onAbrirObra;
  final VoidCallback? onAlternarModoMobile;

  const TvHistoricoFavoritosScreen({
    super.key,
    List<ObraAgrupada>? catalogoCompleto,
    List<ObraAgrupada>? catalogo,
    required this.onAbrirObra,
    this.onAlternarModoMobile,
  }) : catalogoCompleto = catalogoCompleto ?? catalogo ?? const [];

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<dynamic>>(
      future: Future.wait([SupabaseService.carregarFavoritos(), SupabaseService.carregarObrasFavoritasLocais()]),
      builder: (context, snap) {
        final favs = (snap.data != null ? snap.data![0] as Set<String> : <String>{});
        final locais = (snap.data != null ? snap.data![1] as List<ObraAgrupada> : <ObraAgrupada>[]);
        final vistos = <String>{};
        final lista = <ObraAgrupada>[];
        for (final o in catalogoCompleto) {
          if ((favs.contains(o.chaveGrupo) || favs.contains(o.titulo)) && vistos.add(o.chaveGrupo)) lista.add(o);
        }
        for (final o in locais) {
          if ((favs.isEmpty || favs.contains(o.chaveGrupo) || favs.contains(o.titulo)) && vistos.add(o.chaveGrupo)) lista.add(o);
        }
        return TvFiltroScreen(
          tituloPagina: 'Favoritos',
          catalogoCompleto: lista,
          onAbrirObra: onAbrirObra,
          onAlternarModoMobile: onAlternarModoMobile,
        );
      },
    );
  }
}

class TvTop100RankingScreen extends StatefulWidget {
  final String fonte;
  final String? titulo;
  final List<ObraAgrupada> catalogo;
  final Function(ObraAgrupada) onAbrirObra;
  final VoidCallback? onAlternarModoMobile;
  const TvTop100RankingScreen({super.key, this.fonte = 'imdb', this.titulo, List<ObraAgrupada>? catalogo, List<ObraAgrupada>? itens, required this.onAbrirObra, this.onAlternarModoMobile}) : catalogo = catalogo ?? itens ?? const [];
  @override
  State<TvTop100RankingScreen> createState() => _TvTop100RankingScreenState();
}

class _TvTop100RankingScreenState extends State<TvTop100RankingScreen> {
  static const _abas = ['Filmes', 'Séries', 'Animes', 'Infantis'];
  int _aba = 0;
  static bool _ehCanalLixo(ObraAgrupada o) {
    if (o.isTvAoVivo) return true;
    final t = '${o.titulo} ${o.genero}'.toLowerCase();
    return RegExp(r'\b(sbt|record|globo|band|rede ?tv|play ?tv|tv ?brasil|telecine|premiere|sportv|espn|fox|axn|sony|universal|discovery|cartoon|fhd|uhd|h265)\b').hasMatch(t);
  }
  List<ObraAgrupada> _filtrarLocal(String cat) {
    final base = widget.catalogo.where((o) => !_ehCanalLixo(o)).where((o) {
      final g = '${o.genero} ${o.titulo}'.toLowerCase();
      final ehAnime = g.contains('anime');
      final ehKids = g.contains('kids') || g.contains('infantil') || g.contains('desenho') || g.contains('família') || g.contains('familia');
      if (cat == 'Animes') return ehAnime;
      if (cat == 'Infantis') return ehKids && !ehAnime;
      if (cat == 'Séries') return o.isSerie && !ehAnime && !ehKids;
      return !o.isSerie && !ehAnime && !ehKids;
    }).toList();
    base.sort((a, b) => b.notaImdb.compareTo(a.notaImdb));
    return base.take(100).toList();
  }
  @override
  Widget build(BuildContext context) {
    final cat = _abas[_aba];
    final tituloExibir = widget.titulo ?? (widget.fonte.toLowerCase() == 'tmdb' ? 'Top 100 TMDB' : 'Top 100 IMDb');
    final semTv = _filtrarLocal(cat);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E17),
      appBar: AppBar(backgroundColor: const Color(0xFF0A0E17), title: Text(tituloExibir, style: const TextStyle(fontWeight: FontWeight.w900))),
      body: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Wrap(spacing: 8, children: List.generate(_abas.length, (idx) => ChoiceChip(label: Text(_abas[idx]), selected: _aba == idx, selectedColor: const Color(0xFFF5B82E), labelStyle: TextStyle(color: _aba == idx ? Colors.black : Colors.white, fontWeight: FontWeight.w800), onSelected: (_) => setState(() => _aba = idx))))),
        Expanded(child: FutureBuilder<List<ObraAgrupada>>(
          key: ValueKey('${widget.fonte}_$cat'),
          future: SupabaseService.carregarTop100Ranking(fonte: widget.fonte, categoria: cat, catalogoLocal: semTv),
          builder: (context, snap) {
            final bruto = (snap.data != null && snap.data!.isNotEmpty) ? snap.data! : semTv;
            final lista = bruto.where((o) => !_ehCanalLixo(o)).toList()..sort((a, b) => b.notaImdb.compareTo(a.notaImdb));
            final top = lista.take(100).toList();
            if (snap.connectionState == ConnectionState.waiting && top.isEmpty) return const Center(child: CircularProgressIndicator());
            if (top.isEmpty) return const Center(child: Text('Nenhum título encontrado', style: TextStyle(color: Colors.white70)));
            return GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 155, childAspectRatio: 0.66, crossAxisSpacing: 10, mainAxisSpacing: 10),
              itemCount: top.length,
              itemBuilder: (_, idx) {
                final o = top[idx];
                final img = o.capaUrl.isNotEmpty ? o.capaUrl : o.bannerUrl;
                return GestureDetector(onTap: () => widget.onAbrirObra(o), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Stack(fit: StackFit.expand, children: [
                  if (img.isNotEmpty) Image.network(VpsRamService.imgProxy(img, w: 280), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF141923))) else Container(color: const Color(0xFF141923)),
                  Positioned(top: 6, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(6)), child: Text('#${idx + 1}', style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 11, fontWeight: FontWeight.w900)))),
                  Positioned(left: 0, right: 0, bottom: 0, child: Container(padding: const EdgeInsets.all(6), color: const Color(0xCC0A0E17), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(o.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)), Text('${o.ano} • ★ ${o.notaImdb.toStringAsFixed(1)}', style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 10.5, fontWeight: FontWeight.w700))]))),
                ])));
              },
            );
          },
        )),
      ]),
    );
  }
}
