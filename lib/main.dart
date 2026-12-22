import 'services/vps_ram_service.dart';
import 'dart:async';
import 'services/tv_connect_service.dart';
import 'dart:ui';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/midia_model.dart';
import 'services/supabase_service.dart';
import 'services/catalog_audit_service.dart';
import 'widgets/cinema_widgets.dart';
import 'screens/tv_home_screen.dart';
import 'screens/jogos_do_dia_screen.dart';
import 'screens/tv_aux_screens.dart';
import 'screens/detalhe_obra_screen.dart';
import 'screens/player_screen.dart';
import 'services/app_updater_service.dart';
import 'services/usuario_acesso_service.dart';
import 'services/max_assistant_service.dart';
import 'services/max_memory_service.dart';
import 'services/live_sports_service.dart';
import 'widgets/max_assistant_overlay.dart';
import 'widgets/perfis_usuario_screen.dart';

class CinemaOrientation {
  static bool emPlayer = false;
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // [BLINDADO - DIRETRIZ_GLOBAL_ESPELHO] Cache minimo global (todos os aparelhos/usuarios)
  // [BLINDADO - GUARDA ERROS GLOBAL MAIN] Captura erros nao tratados e configura imageCache uma unica vez no boot.
  PaintingBinding.instance.imageCache.maximumSize = 30;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 12 * 1024 * 1024; // [BLINDADO - LIMPEZA RAM CACHE 15S] LRU nativo 25MB sem timer
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[CineMAX GlobalError] $error');
    return true;
  };
  MediaKit.ensureInitialized();
  runApp(const AppCinema());
}

class AppCinema extends StatelessWidget {
  const AppCinema({super.key});

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
        LogicalKeySet(LogicalKeyboardKey.enter): const ActivateIntent(),
        LogicalKeySet(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
        LogicalKeySet(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
      },
      child: MaterialApp(
        title: 'CineMax',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: const Color(0xFF0A0C10),
          primaryColor: const Color(0xFFF5B82E),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFF5B82E),
            secondary: Color(0xFFF5B82E),
            surface: Color(0xFF141822),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.transparent,
            elevation: 0,
            centerTitle: false,
          ),
        ),
        home: const CinemaBootstrapScreen(),
      ),
    );
  }
}

class CinemaBootstrapScreen extends StatefulWidget {
  const CinemaBootstrapScreen({super.key});

  @override
  State<CinemaBootstrapScreen> createState() => _CinemaBootstrapScreenState();
}

class _CinemaBootstrapScreenState extends State<CinemaBootstrapScreen> {
  final ValueNotifier<int> _abaNotifier = ValueNotifier<int>(0);
  List<ObraAgrupada> _catalogo = [];
  bool _carregando = true;
  bool _perfilSelecionado = false;
  bool? _modoTvForcado;
  String? _layoutPreferido;
  Timer? _ramCleanTimer;

  @override
  void initState() {
    super.initState();
    UsuarioAcessoService.inicializarEmSegundoPlano();
    _inicializar();
  }

  @override
  void dispose() {
    if (MaxAssistantService.instance.onExecutarAcao == _executarAcaoMax) {
      MaxAssistantService.instance.onExecutarAcao = null;
    }
    _ramCleanTimer?.cancel();
    _abaNotifier.dispose();
    super.dispose();
  }

  Future<void> _inicializar() async {
    bool? modoSalvo;
    List<ObraAgrupada> obras = _catalogo;
    try {
      await MaxMemoryService.instance.inicializar();
      await MaxAssistantService.instance.inicializar();
      final prefs = await SharedPreferences.getInstance();
      modoSalvo = prefs.getBool('modo_tv_forcado');
      _layoutPreferido = prefs.getString('layout_preferido');
      obras = await SupabaseService.carregarCatalogoAgrupado();
      MaxAssistantService.instance.atualizarCatalogo(obras);
      MaxAssistantService.instance.onExecutarAcao = _executarAcaoMax;
    } catch (_) {
    } finally {
      if (mounted) {
        if (modoSalvo == true || _layoutPreferido == 'tv_moderno' || _layoutPreferido == 'tv_classico') SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
        setState(() {
          _modoTvForcado = modoSalvo;
          _catalogo = obras;
          _carregando = false;
        });
      }
    }
  }

  void _onPerfilConfirmado() {
    if (!mounted) return;
    setState(() => _perfilSelecionado = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) AppUpdaterService.verificarAtualizacao(context, silencioso: true);
    });
  }

  void _irAba(int i, String n) { Navigator.of(context).popUntil((r) => r.isFirst); _abaNotifier.value = i; MaxAssistantService.instance.definirObraEmVisualizacao(null); MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: n); }

  // [BLINDADO - MAX EPISODIO EXATO] Abre temporada e episodio exatos quando pedidos por voz para a IA MAX.
  Future<void> _reproduzirObraDireto(ObraAgrupada obra, {int? temporada, int? episodio}) async {
    var alvo = obra;
    if (alvo.fontes.isEmpty) {
      final fontes = await SupabaseService.carregarFontesDaObra(alvo);
      if (fontes.isNotEmpty) alvo = alvo.copyWith(fontes: fontes);
    }
    if (!mounted) return;
    if (alvo.fontes.isNotEmpty) {
      FonteMidia fonteEscolhida = alvo.fontes.first;
      int tempAlvo = temporada ?? alvo.temporadasDisponiveis.first;
      if (alvo.isSerie && temporada != null && episodio != null) {
        final matchEp = alvo.fontes.where((f) => (f.temporada ?? 1) == temporada && f.episodio == episodio);
        if (matchEp.isNotEmpty) fonteEscolhida = matchEp.first;
      }
      Navigator.push(context, MaterialPageRoute(builder: (_) => CinemaPlayerScreen(
        obra: alvo,
        fonteInicial: fonteEscolhida,
        listaEpisodios: alvo.isSerie ? alvo.episodiosDaTemporada(tempAlvo) : const [],
      )));
    } else {
      _abrirObra(alvo);
    }
  }

  Future<void> _executarAcaoMax(MaxAcaoComando acao) async {
    if (!mounted) return;
    final listaAtual = _catalogoFiltradoPerfil;
    final usarTv = _layoutPreferido == 'tv_classico' ? true : (_layoutPreferido == 'tv_moderno' || _layoutPreferido == 'celular' ? false : (_modoTvForcado ?? (MediaQuery.of(context).size.shortestSide >= 650)));

    if (acao.tipo == 'abrir_tabelas') { LiveSportsService.abrirModalTabelas(context); return; }
    if (acao.tipo == 'ir_inicio') { _irAba(0, 'Início'); return; }
    if (acao.tipo == 'ir_filmes') { _irAba(1, 'Filmes'); return; }
    if (acao.tipo == 'ir_series') { _irAba(2, 'Séries'); return; }
    // [BLINDADO - MAX FILTRO SPORTS TV MOBILE] Filtra canais esportivos e TV ao vivo ao abrir via voz no celular.
    if (acao.tipo == 'ir_sports') {
      if (usarTv) {
        _irAba(3, 'Sports');
      } else {
        final canaisSp = listaAtual.where((o) => o.isTvAoVivo && '${o.titulo} ${o.genero}'.toLowerCase().contains(RegExp(r'sport|espn|premiere|combate|dazn|caze|futebol'))).toList();
        Navigator.push(context, MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: 'Sports', catalogoCompleto: canaisSp.isNotEmpty ? canaisSp : listaAtual, onAbrirObra: _abrirObra)));
      }
      return;
    }
    if (acao.tipo == 'ir_tv') {
      if (usarTv) {
        _irAba(4, 'TV');
      } else {
        final canaisTv = listaAtual.where((o) => o.isTvAoVivo).toList();
        Navigator.push(context, MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: 'TV', catalogoCompleto: canaisTv.isNotEmpty ? canaisTv : listaAtual, onAbrirObra: _abrirObra)));
      }
      return;
    }
    if (acao.tipo == 'ir_kids') { _irAba(usarTv ? 5 : 3, 'Kids'); return; }
    if (acao.tipo == 'ir_anime') { _irAba(usarTv ? 6 : 4, 'Animes'); return; }

    if (acao.tipo == 'filtrar_streaming' && (acao.plataforma ?? '').isNotEmpty) {
      final plat = acao.plataforma!;
      Navigator.push(context, MaterialPageRoute(builder: (_) => TvFiltroScreen(tituloPagina: plat, catalogoCompleto: listaAtual, filtroPlataforma: plat, onAbrirObra: _abrirObra)));
      return;
    }
    if (acao.tipo == 'reproduzir_atual') {
      final atual = MaxAssistantService.instance.obraEmVisualizacao;
      if (atual != null) { _reproduzirObraDireto(atual); return; }
    }
    // [BLINDADO - MAX ABRE OBRA NUVEM DIRETO] Usa obra resolvida ou busca na nuvem se nao estiver na RAM.
    if (acao.tipo == 'abrir_titulo' && (acao.titulo ?? '').isNotEmpty) {
      ObraAgrupada? alvo = acao.obra;
      final q = SupabaseService.normalizarTexto(acao.titulo!);
      if (alvo == null) {
        final exatos = listaAtual.where((o) {
          final t = SupabaseService.normalizarTexto(o.titulo);
          final orig = SupabaseService.normalizarTexto(o.tituloOriginal);
          return t == q || orig == q;
        }).toList();
        final match = exatos.isNotEmpty
            ? exatos
            : listaAtual.where((o) {
                final t = SupabaseService.normalizarTexto(o.titulo);
                final orig = SupabaseService.normalizarTexto(o.tituloOriginal);
                return (t.isNotEmpty && t.contains(q)) || (orig.isNotEmpty && orig.contains(q));
              }).toList();
        if (match.isNotEmpty) alvo = match.first;
      }
      if (alvo == null) {
        try {
          final nuvem = await SupabaseService.buscarComElencoEDiretores(acao.titulo!, listaAtual);
          if (nuvem.isNotEmpty) {
            alvo = nuvem.firstWhere(
              (o) => SupabaseService.normalizarTexto(o.titulo) == q,
              orElse: () => nuvem.first,
            );
          } else {
            final vps = await SupabaseService.buscarRapidoVps(acao.titulo!, limit: 15);
            if (vps.isNotEmpty) alvo = vps.first;
          }
        } catch (_) {}
      }
      if (!mounted) return;
      if (alvo != null) {
        // [BLINDADO - MAX REPASSA EPISODIO]
        if (acao.autoPlay) { _reproduzirObraDireto(alvo, temporada: acao.temporada, episodio: acao.episodio); } else { _abrirObra(alvo); }
        return;
      }
    }
    if (acao.tipo == 'abrir_favoritos') { Navigator.push(context, MaterialPageRoute(builder: (_) => TvHistoricoFavoritosScreen(catalogo: listaAtual, onAbrirObra: _abrirObra))); return; }
    if (acao.tipo == 'abrir_pedidos') { PedidosScreenModal.abrir(context); return; }
    if (acao.tipo == 'abrir_busca' || acao.tipo == 'buscar_termo') { Navigator.push(context, MaterialPageRoute(builder: (_) => TvBuscaScreen(catalogo: listaAtual, onAbrirObra: _abrirObra))); }
  }

  List<ObraAgrupada> get _catalogoFiltradoPerfil {
    if (!MaxMemoryService.instance.modoKidsAtivo) return _catalogo;
    return _catalogo.where((o) {
      final c = SupabaseService.normalizarTexto(o.categoria);
      final g = SupabaseService.normalizarTexto(o.genero);
      final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
      final ehAnime = c.contains('anime') || g.contains('anime') || t.contains('anime') ||
          CatalogAuditService.ehAnime(titulo: o.titulo, generos: o.genero.split(','), tags: o.tags, paisOrigem: o.pais, sinopse: o.sinopse);
      if (ehAnime) return false;
      return c.contains('kids') || c.contains('infantil') || g.contains('infantil') || g.contains('animacao') || g.contains('familia') || t.contains('kids');
    }).toList();
  }

  Future<void> _recarregarCatalogo() async {
    if (mounted) setState(() => _carregando = true);
    List<ObraAgrupada> obras = _catalogo;
    try {
      obras = await SupabaseService.carregarCatalogoAgrupado(forcarRefresh: true);
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() {
          _catalogo = obras;
          _carregando = false;
        });
        MaxAssistantService.instance.atualizarCatalogo(_catalogoFiltradoPerfil);
      }
    }
  }

  Future<void> _alternarModo(bool paraTv) => _definirLayout(paraTv ? 'tv_classico' : 'celular');

  Future<void> _definirLayout(String modo) async {
    final prefs = await SharedPreferences.getInstance();
    final ehTv = modo == 'tv_classico' || modo == 'tv_moderno';
    await prefs.setString('layout_preferido', modo);
    await prefs.setBool('modo_tv_forcado', modo == 'tv_classico');
    // [BLINDADO - ORIENTACAO MODO TV HORIZONTAL CELULAR LIVRE]
    await SystemChrome.setPreferredOrientations(ehTv ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : DeviceOrientation.values);
    if (mounted) setState(() { _layoutPreferido = modo; _modoTvForcado = (modo == 'tv_classico'); });
  }

  void _abrirObra(ObraAgrupada obra) {
    Navigator.push(
      context,
      MaterialPageRoute(
        // [BLINDADO - KIDS FILTRO DETALHE E MAX] Passa catalogo filtrado por perfil para Detalhe e relacionados.
        builder: (_) => DetalheObraScreen(
          obra: obra,
          catalogoCompleto: _catalogoFiltradoPerfil,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0C10),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CinemaLogoWidget(height: 64, width: 220),
              SizedBox(height: 24),
              CircularProgressIndicator(color: Color(0xFFF5B82E)),
            ],
          ),
        ),
      );
    }

    if (!_perfilSelecionado) {
      return PerfisSelectionOverlay(obrigatorio: true, onPerfilSelecionado: _onPerfilConfirmado);
    }
    final catalogoAtivo = _catalogoFiltradoPerfil;
    final size = MediaQuery.of(context).size;
    final isTvAuto = size.shortestSide >= 650;
    final modoEfetivo = _layoutPreferido ?? ((_modoTvForcado ?? isTvAuto) ? 'tv_classico' : 'celular');

    if (modoEfetivo == 'tv_classico') {
      return TvHomeScreen(catalogo: catalogoAtivo, onRefresh: _recarregarCatalogo, onAbrirObra: _abrirObra, onAlternarModoMobile: () => _definirLayout('celular'), abaExternaNotifier: _abaNotifier);
    }
    return MobileHomeScreen(catalogo: catalogoAtivo, onRefresh: _recarregarCatalogo, onAbrirObra: _abrirObra, onAlternarModoTv: () => _definirLayout('tv_classico'), onSelecionarModo: _definirLayout, modoTvModerno: modoEfetivo == 'tv_moderno', abaExternaNotifier: _abaNotifier);
  }
}

class MobileHomeScreen extends StatefulWidget {
  final List<ObraAgrupada> catalogo;
  final Future<void> Function() onRefresh;
  final void Function(ObraAgrupada) onAbrirObra;
  final VoidCallback onAlternarModoTv;
  final Future<void> Function(String)? onSelecionarModo;
  final bool modoTvModerno;
  final ValueNotifier<int>? abaExternaNotifier;

  const MobileHomeScreen({
    super.key,
    required this.catalogo,
    required this.onRefresh,
    required this.onAbrirObra,
    required this.onAlternarModoTv,
    this.onSelecionarModo,
    this.modoTvModerno = false,
    this.abaExternaNotifier,
  });

  @override
  State<MobileHomeScreen> createState() => _MobileHomeScreenState();
}

class _MobileHomeScreenState extends State<MobileHomeScreen> {
  int _abaIndex = 0;
  int _navIndex = 0;
  final PageController _bannerCtrl = PageController();
  Timer? _bannerTimer;
  int _bannerIdx = 0;
  int _bannerTotal = 0;
  bool _bannerFocado = false; // 0=Inicio, 1=TV ao Vivo, 2=Jogos
  List<dynamic> _jogosHoje = [];
  bool _carregandoJogos = true;
  String _catTvSelecionada = 'Todos';
  Map<String, Map<String, dynamic>> _progressoMap = {};
  List<ObraAgrupada> _continuarGlobal = [];
  List<ObraAgrupada> _animesNuvem = [];
  bool _carregandoAnimes = false;
  // [BLINDADO - ANIMES NUVEM MODO MODERNO]
  Future<void> _carregarAnimesNuvem() async {
    if (_carregandoAnimes || _animesNuvem.isNotEmpty) return;
    _carregandoAnimes = true;
    try {
      final res = await SupabaseService.carregarPaginaCatalogoNuvem(aba: 'Animes', genero: 'Todos', offset: 0, limit: 120);
      final novos = (res['itens'] as List<ObraAgrupada>? ?? <ObraAgrupada>[]);
      if (mounted) setState(() { _animesNuvem = novos; _carregandoAnimes = false; });
    } catch (_) { _carregandoAnimes = false; }
  }
  static const List<String> _abas = ['Início', 'Filmes', 'Séries', 'Kids', 'Anime'];

  void _onAbaExtM() { final i = widget.abaExternaNotifier?.value; if (i != null && i >= 0 && i < _abas.length && i != _abaIndex && mounted) { setState(() => _abaIndex = i); MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: _abas[i]); } }
  @override
  void initState() {
    super.initState();
    widget.abaExternaNotifier?.addListener(_onAbaExtM);
    MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: _abas[_abaIndex]);
    _carregarProgresso();
    _carregarJogos();
    _carregarAnimesNuvem();
    _bannerTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !_bannerCtrl.hasClients) setState(() => _bannerIdx = (_bannerIdx + 1) % 6);
      if (!mounted || _bannerFocado || _bannerTotal <= 1 || !_bannerCtrl.hasClients || _navIndex != 0) return;
      _bannerCtrl.animateToPage((_bannerIdx + 1) % _bannerTotal, duration: const Duration(milliseconds: 520), curve: Curves.easeInOut);
    });
  }
  @override
  void dispose() { _bannerTimer?.cancel(); _bannerCtrl.dispose(); widget.abaExternaNotifier?.removeListener(_onAbaExtM); super.dispose(); }

  Future<void> _carregarProgresso() async {
    final p = await SupabaseService.carregarProgressoAssistido();
    if (!mounted) return;
    setState(() => _progressoMap = p);
    if (p.isEmpty) {
      if (_continuarGlobal.isNotEmpty) setState(() => _continuarGlobal = []);
      return;
    }
    final mapa = <String, ObraAgrupada>{
      for (final o in widget.catalogo) o.chaveGrupo: o,
    };
    final mapaNorm = <String, ObraAgrupada>{
      for (final o in widget.catalogo)
        SupabaseService.normalizarTexto(o.titulo).replaceAll(RegExp(r'[^a-z0-9]'), ''): o,
    };
    final entradas = p.entries.where((e) {
      final v = (e.value['progresso'] as num?)?.toDouble() ?? 0.0;
      return v > 0.01 && v < 0.96;
    }).toList()
      ..sort((a, b) {
        final da = (a.value['atualizado_em'] ?? '').toString();
        final db = (b.value['atualizado_em'] ?? '').toString();
        return db.compareTo(da);
      });
    final lista = <ObraAgrupada>[];
    final vistos = <String>{};
    for (final e in entradas.take(15)) {
      final chave = e.key;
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
      lista.add(obra);
    }
    if (mounted) setState(() => _continuarGlobal = lista);
  }

  Future<void> _carregarJogos() async {
    try {
      final jogos = await LiveSportsService.instance.buscarJogosPrincipais();
      if (mounted) setState(() { _jogosHoje = jogos; _carregandoJogos = false; });
    } catch (_) {
      if (mounted) setState(() => _carregandoJogos = false);
    }
  }

  static final RegExp _rxLimpoMobile = RegExp(r'[^a-z0-9]');
  List<ObraAgrupada> _canaisSportsMobileCache = [];

  List<ObraAgrupada> get _listaAba {
    if (_abaIndex == 0) return widget.catalogo;
    // [BLINDADO - UNIFICACAO E LEVEZA CELULAR] Mesma regra de Filmes e Series do Modo TV.
    if (_abaIndex == 1) {
      return widget.catalogo.where(SupabaseService.ehFilmeCatalogo).toList();
    }
    if (_abaIndex == 2) {
      return widget.catalogo.where(SupabaseService.ehSerieCatalogo).toList();
    }
    bool ehAnimeObra(ObraAgrupada o) {
      final c = SupabaseService.normalizarTexto(o.categoria);
      final g = SupabaseService.normalizarTexto(o.genero);
      final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
      if (c.contains('anime') || g.contains('anime') || t.contains('anime')) return true;
      return false; // [BLINDADO - SEM HEURISTICA LOCAL ANIME]
    }
    if (_abaIndex == 3) {
      return widget.catalogo.where((o) {
        if (ehAnimeObra(o)) return false;
        final c = SupabaseService.normalizarTexto(o.categoria);
        final g = SupabaseService.normalizarTexto(o.genero);
        return c.contains('kids') || c.contains('infantil') || g.contains('infantil') || g.contains('familia');
      }).toList();
    }
    if (_animesNuvem.isNotEmpty) return _animesNuvem; // [BLINDADO - ANIME PURO VPS]
    return widget.catalogo.where((o) => SupabaseService.normalizarTexto(o.categoria).contains('anime')).toList();
  }

  List<ObraAgrupada> _porGenero(List<ObraAgrupada> base, String termo) {
    final q = SupabaseService.normalizarTexto(termo);
    return base.where((o) {
      final g = SupabaseService.normalizarTexto(o.genero);
      final t = o.tags.map((e) => SupabaseService.normalizarTexto(e)).toList();
      return g.contains(q) || t.any((x) => x.contains(q));
    }).take(25).toList();
  }

  @override
  Widget build(BuildContext context) {
    final base = _listaAba;
    final vm = <String>{}; final baseComCapa = base.where((o) { if (o.capaUrl.isEmpty && o.bannerUrl.isEmpty) return false; final k = SupabaseService.normalizarTexto(o.titulo).replaceAll(_rxLimpoMobile, ''); return k.isNotEmpty && vm.add(k); }).toList();
    final listaVitrine = baseComCapa.isNotEmpty ? baseComCapa : base;
    // [BLINDADO - RANKING VITRINE MOBILE] Banner rotativo e Top 10 seguem ranking oficial (Semana -> Mes -> Ano -> IMDb).
    final vitrineOrdenada = List<ObraAgrupada>.from(listaVitrine)
      ..sort(SupabaseService.compararRelevanciaCatalogo);
    // [BLINDADO - BANNER MOBILE SO LANCAMENTOS RECENTES] Paridade TV/Celular: banner rotativo prioriza apenas lancamentos 2025/2026.
    final anoMinMb = DateTime.now().year - 1;
    final destaquesRecentes = vitrineOrdenada.where((o) => o.anoInt >= anoMinMb).toList();
    final destaques = (destaquesRecentes.length >= 3 ? destaquesRecentes : vitrineOrdenada).take(6).toList();
    final continuar = _continuarGlobal;
    final top10 = vitrineOrdenada;
    final isTvModerno = widget.modoTvModerno || MediaQuery.of(context).size.width >= 780;
    _bannerTotal = destaques.length;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      appBar: AppBar(
        titleSpacing: 8,
        title: const CinemaLogoWidget(height: 30, width: 102),
        actions: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Buscar',
            icon: const Icon(Icons.search),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TvBuscaScreen(catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra))),
          ),
          // [BLINDADO - BOTAO ACESSO MOBILE]
          ValueListenableBuilder<bool>(valueListenable: UsuarioAcessoService.statusNotifier, builder: (_, ativa, __) => InkWell(onTap: () => UsuarioAcessoService.abrirModalAcesso(context), borderRadius: BorderRadius.circular(14), child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: ativa ? Colors.greenAccent : Colors.transparent)), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.vpn_key_rounded, size: 18, color: ativa ? Colors.greenAccent : const Color(0xFFF5B82E)), if (ativa) ...[const SizedBox(width: 4), const Text('Ativada', style: TextStyle(color: Colors.greenAccent, fontSize: 11, fontWeight: FontWeight.w700))]])))),
          // [BLINDADO - BOTAO ATUALIZAR APP] Botao manual de atualizacao OTA no Modo Celular.
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Atualizar App',
            icon: const Icon(Icons.system_update_alt_rounded, color: Color(0xFFF5B82E)),
            onPressed: () => AppUpdaterService.verificarAtualizacao(context, silencioso: false),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Alternar Modo (Celular / TV)',
            icon: Icon(widget.modoTvModerno ? Icons.stay_current_landscape_rounded : Icons.tv_rounded, color: const Color(0xFFF5B82E)),
            onPressed: _abrirSeletorModo,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            color: const Color(0xFF141822),
            onSelected: (v) {
              if (v == 'perfil') {
                PerfisSelectionOverlay.abrir(context, onPerfilSelecionado: () { if (mounted) setState(() {}); });
              } else if (v == 'pedidos') {
                PedidosScreenModal.abrir(context);
              } else if (v == 'filtro') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => TvFiltroScreen(catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra)));
              } else if (v == 'historico') {
                Navigator.push(context, MaterialPageRoute(builder: (_) => TvHistoricoFavoritosScreen(catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra)));
              } else if (v == 'atualizar') {
                AppUpdaterService.verificarAtualizacao(context, silencioso: false);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'perfil', child: ListTile(dense: true, leading: Icon(Icons.person, color: Color(0xFFF5B82E)), title: Text('Trocar Perfil'))),
              PopupMenuItem(value: 'pedidos', child: ListTile(dense: true, leading: Icon(Icons.playlist_add_rounded, color: Color(0xFFF5B82E)), title: Text('Pedidos'))),
              PopupMenuItem(value: 'filtro', child: ListTile(dense: true, leading: Icon(Icons.filter_alt_outlined, color: Colors.white), title: Text('Filtro Avançado'))),
              PopupMenuItem(value: 'historico', child: ListTile(dense: true, leading: Icon(Icons.history, color: Colors.white), title: Text('Favoritos e Histórico'))),
              PopupMenuItem(value: 'atualizar', child: ListTile(dense: true, leading: Icon(Icons.system_update_alt_rounded, color: Color(0xFFF5B82E)), title: Text('Atualizar App'))),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _buildBottomNavMobile(),
      body: _navIndex == 1
          ? _buildAbaTvAoVivoMobile()
          : _navIndex == 2
              ? _buildAbaJogosMobile()
              : Column(
        children: [
          SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: _abas.length + (isTvModerno ? 2 : 0),
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                if (isTvModerno && idx >= _abas.length) {
                  final ehImdb = idx == _abas.length;
                  return ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: ehImdb ? const Color(0xFFF5B82E) : const Color(0xFF181E2B), foregroundColor: ehImdb ? Colors.black : const Color(0xFFF5B82E), padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TvTop100RankingScreen(fonte: ehImdb ? 'imdb' : 'tmdb', catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra))),
                    icon: Icon(ehImdb ? Icons.emoji_events : Icons.star_rate_rounded, size: 16),
                    label: Text(ehImdb ? 'Top 100 IMDb' : 'Top 100 TMDB', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                  );
                }
                final ativo = idx == _abaIndex;
                return ChoiceChip(
                  label: Text(_abas[idx]),
                  selected: ativo,
                  selectedColor: const Color(0xFFF5B82E),
                  labelStyle: TextStyle(color: ativo ? Colors.black : Colors.white, fontWeight: FontWeight.w800),
                  onSelected: (_) { setState(() => _abaIndex = idx); MaxAssistantService.instance.definirContextoTela(tela: 'home', aba: _abas[idx]); },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              color: const Color(0xFFF5B82E),
              onRefresh: widget.onRefresh,
              child: ListView(
                padding: EdgeInsets.fromLTRB(isTvModerno ? 28 : 14, 6, isTvModerno ? 28 : 14, 24),
                children: [
                  _buildTopoHeroEStreamings(destaques, isTvModerno),
                // [BLINDADO - PARIDADE CATALOGO NUVEM MOBILE]
                  if (_abaIndex > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFE50914),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.explore, size: 18),
                          label: Text('Explorar catálogo completo de ${_abas[_abaIndex]} (Nuvem)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TvFiltroScreen(
                                tituloPagina: _abas[_abaIndex],
                                catalogoCompleto: widget.catalogo,
                                onAbrirObra: widget.onAbrirObra,
                                onNavegarAba: (_) {},
                                onAlternarModoMobile: widget.onAlternarModoTv,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_abaIndex == 0 && _jogosHoje.isNotEmpty) _buildFaixaJogosMobile(),
                  const SizedBox(height: 14),
                  if (_abaIndex == 0 && continuar.isNotEmpty)
                    _buildShelfMobile('Continuar Assistindo', continuar, mostrarProgresso: true),
                  if (_abaIndex == 0 && top10.isNotEmpty)
                    _buildShelfMobile('Top 10 em Alta', top10.take(10).toList(), numerado: true),
                  _buildShelfMobile('Adicionados Recentemente', listaVitrine.take(20).toList()),
                  _buildShelfMobile('Ação', _porGenero(listaVitrine, 'Ação')),
                  _buildShelfMobile('Suspense e Mistério', _porGenero(listaVitrine, 'Suspense')),
                  _buildShelfMobile('Drama', _porGenero(listaVitrine, 'Drama')),
                  _buildShelfMobile('Comédia', _porGenero(listaVitrine, 'Comédia')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavMobile() {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF0E1117),
        border: Border(top: BorderSide(color: Color(0xFF1F2633), width: 1)),
      ),
      child: BottomNavigationBar(
        currentIndex: _navIndex,
        backgroundColor: const Color(0xFF0E1117),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: const Color(0xFFF5B82E),
        unselectedItemColor: Colors.white60,
        selectedFontSize: 11,
        unselectedFontSize: 11,
        onTap: (idx) {
          if (idx == 3) {
            MaxAssistantModal.abrir(context);
            return;
          }
          setState(() => _navIndex = idx);
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Início'),
          BottomNavigationBarItem(icon: Icon(Icons.live_tv_rounded), label: 'TV ao Vivo'),
          BottomNavigationBarItem(icon: Icon(Icons.sports_soccer_rounded), label: 'Jogos'),
          BottomNavigationBarItem(icon: Icon(Icons.mic_rounded), label: 'Max'),
        ],
      ),
    );
  }

  void _abrirSeletorModo() {
    if (widget.onSelecionarModo == null) { widget.onAlternarModoTv(); return; }
    showModalBottomSheet<void>(
      context: context, backgroundColor: const Color(0xFF141822),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Escolha o modo de visualização', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            ListTile(leading: const Icon(Icons.smartphone_rounded, color: Color(0xFFF5B82E)), title: const Text('Modo Celular', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), subtitle: const Text('Layout vertical padrão para telefone', style: TextStyle(color: Colors.white60, fontSize: 12)), onTap: () { Navigator.pop(ctx); widget.onSelecionarModo!('celular'); }),
            ListTile(leading: const Icon(Icons.stay_current_landscape_rounded, color: Color(0xFFF5B82E)), title: const Text('Modo TV Moderno (Estilo Celular)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), subtitle: const Text('Este layout adaptado para TV 16:9 e controle remoto', style: TextStyle(color: Colors.white60, fontSize: 12)), onTap: () { Navigator.pop(ctx); widget.onSelecionarModo!('tv_moderno'); }),
            ListTile(leading: const Icon(Icons.tv_rounded, color: Color(0xFFF5B82E)), title: const Text('Modo TV Clássico', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), subtitle: const Text('Interface TV tradicional com grade lateral', style: TextStyle(color: Colors.white60, fontSize: 12)), onTap: () { Navigator.pop(ctx); widget.onSelecionarModo!('tv_classico'); }),
          ]),
        ),
      ),
    );
  }

  Widget _buildBannerRotativo(List<ObraAgrupada> destaques, {required bool isTvModerno}) {
    if (destaques.isEmpty) return const SizedBox.shrink();
    final pager = Focus(
      onFocusChange: (fc) => _bannerFocado = fc,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(fit: StackFit.expand, children: [
          PageView.builder(
            controller: _bannerCtrl, itemCount: destaques.length,
            onPageChanged: (i) { if (mounted) setState(() => _bannerIdx = i); },
            itemBuilder: (_, idx) {
              final o = destaques[idx]; final img = o.bannerUrl.isNotEmpty ? o.bannerUrl : o.capaUrl;
              return InkWell(
                focusColor: const Color(0x33F5B82E), onTap: () => widget.onAbrirObra(o),
                child: Stack(fit: StackFit.expand, children: [
                  if (img.isNotEmpty) CachedNetworkImage(imageUrl: VpsRamService.imgProxy(img, w: 420), fit: BoxFit.cover, filterQuality: FilterQuality.low, memCacheWidth: 420, maxWidthDiskCache: 420, placeholder: (_, __) => const ColoredBox(color: Color(0xFF141821)), fadeInDuration: Duration.zero, errorWidget: (_, __, ___) => const ColoredBox(color: Color(0xFF141821)))
                  else Container(color: const Color(0xFF161B26)),
                  Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]))),
                  Positioned(left: 16, right: 80, bottom: 14, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: isTvModerno ? 22 : 18, fontWeight: FontWeight.w900)),
                    Text('${o.ano} • ${o.genero}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white70, fontSize: isTvModerno ? 13 : 12)),
                  ])),
                ]),
              );
            },
          ),
          if (destaques.length > 1) Positioned(right: 12, bottom: 14, child: Row(mainAxisSize: MainAxisSize.min, children: List.generate(destaques.length, (i) => AnimatedContainer(duration: const Duration(milliseconds: 220), margin: const EdgeInsets.only(left: 5), width: i == _bannerIdx ? 16 : 6, height: 6, decoration: BoxDecoration(color: i == _bannerIdx ? const Color(0xFFF5B82E) : Colors.white38, borderRadius: BorderRadius.circular(4)))))),
        ]),
      ),
    );
    return isTvModerno ? AspectRatio(aspectRatio: 16 / 9, child: pager) : SizedBox(height: 190, child: pager);
  }

  Widget _buildBotoesTop100() => Row(children: [
    Expanded(child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF5B82E), foregroundColor: Colors.black), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TvTop100RankingScreen(fonte: 'imdb', catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra))), icon: const Icon(Icons.emoji_events, size: 18), label: const Text('Top 100 IMDb', style: TextStyle(fontWeight: FontWeight.w900)))),
    const SizedBox(width: 10),
    Expanded(child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF181E2B), foregroundColor: const Color(0xFFF5B82E)), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TvTop100RankingScreen(fonte: 'tmdb', catalogo: widget.catalogo, onAbrirObra: widget.onAbrirObra))), icon: const Icon(Icons.star_rate_rounded, size: 18), label: const Text('Top 100 TMDB', style: TextStyle(fontWeight: FontWeight.w900)))),
  ]);

  // [BLINDADO - LAYOUT TV MODERNO BANNER DUPLO]
  Widget _buildMiniBannerBadge(List<ObraAgrupada> lista, String badge, {int offset = 0}) {
    final itens = lista.isNotEmpty ? lista.take(6).toList() : <ObraAgrupada>[];
    if (itens.isEmpty) return const SizedBox.shrink();
    final idx = (_bannerIdx + offset) % itens.length;
    final o = itens[idx];
    final img = o.bannerUrl.isNotEmpty ? o.bannerUrl : o.capaUrl;
    return InkWell(
      focusColor: const Color(0x33F5B82E),
      borderRadius: BorderRadius.circular(14),
      onTap: () => widget.onAbrirObra(o),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: AspectRatio(
          aspectRatio: 16 / 6.8,
          child: Stack(fit: StackFit.expand, children: [
            if (img.isNotEmpty) CachedNetworkImage(imageUrl: VpsRamService.imgProxy(img, w: 420), fit: BoxFit.cover, memCacheWidth: 420, maxWidthDiskCache: 420, filterQuality: FilterQuality.low, errorWidget: (_, __, ___) => Container(color: const Color(0xFF141923))),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xAA000000)]))),
            Positioned(top: 10, right: 12, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xCC0D111A), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)), child: Text(badge, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.6)))),
            Positioned(left: 0, right: 0, bottom: 8, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(itens.length, (i) => AnimatedContainer(duration: const Duration(milliseconds: 220), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == idx ? 14 : 6, height: 6, decoration: BoxDecoration(color: i == idx ? Colors.white : Colors.white38, borderRadius: BorderRadius.circular(4)))))),
          ]),
        ),
      ),
    );
  }

  Widget _buildTopoHeroEStreamings(List<ObraAgrupada> destaques, bool isTvModerno) {
    if (!isTvModerno) return Column(children: [_buildBannerRotativo(destaques, isTvModerno: false), const SizedBox(height: 16), _buildBotoesTop100(), const SizedBox(height: 14), _buildCarrosselStreamingsMobile()]);
    final filmes = widget.catalogo.where((o) => !o.isSerie && !o.isTvAoVivo && (o.bannerUrl.isNotEmpty || o.capaUrl.isNotEmpty)).toList()..sort(SupabaseService.compararRelevanciaCatalogo);
    final series = widget.catalogo.where((o) => o.isSerie && (o.bannerUrl.isNotEmpty || o.capaUrl.isNotEmpty)).toList()..sort(SupabaseService.compararRelevanciaCatalogo);
    final comImg = destaques.where((o) => !o.isTvAoVivo && (o.bannerUrl.isNotEmpty || o.capaUrl.isNotEmpty)).toList();
    final labels = ['FILMES', 'FILMES', 'SÉRIES', 'KIDS', 'ANIME'];
    final esq = _abaIndex == 0 ? filmes : (comImg.isNotEmpty ? comImg : filmes);
    final dir = _abaIndex == 0 ? series : (comImg.length > 1 ? comImg : esq);
    final lblE = _abaIndex == 0 ? 'FILMES' : labels[_abaIndex.clamp(0, 4)];
    final lblD = _abaIndex == 0 ? 'SÉRIES' : labels[_abaIndex.clamp(0, 4)];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (esq.isNotEmpty && dir.isNotEmpty) Row(children: [
          Expanded(child: _buildMiniBannerBadge(esq, lblE)),
          const SizedBox(width: 14),
          Expanded(child: _buildMiniBannerBadge(dir, lblD, offset: _abaIndex == 0 ? 1 : 3)),
        ]) else _buildBannerRotativo(destaques, isTvModerno: true),
        const SizedBox(height: 12),
        _buildCarrosselStreamingsMobile(),
      ]),
    );
  }

  Widget _buildCarrosselStreamingsMobile({bool emWrap = false}) {
    final plataformas = [{'nome': 'Netflix', 'cor': const Color(0xFFE50914), 'aoVivo': false}, {'nome': 'Prime Video', 'cor': const Color(0xFF00A8E1), 'aoVivo': false}, {'nome': 'HBO Max', 'cor': const Color(0xFF7B2CBF), 'aoVivo': false}, {'nome': 'Disney+', 'cor': const Color(0xFF113CCF), 'aoVivo': false}, {'nome': 'Telecine', 'cor': const Color(0xFFFF6D00), 'aoVivo': false}, {'nome': 'ESPN', 'cor': const Color(0xFFD00000), 'aoVivo': true}, {'nome': 'Premiere / SporTV', 'cor': const Color(0xFF1B8A3D), 'aoVivo': true}];
    Widget chipPlat(Map<String, dynamic> p) {
      final nome = p['nome'] as String; final cor = p['cor'] as Color; final aoVivo = p['aoVivo'] as bool;
      return InkWell(focusColor: const Color(0x33F5B82E), onTap: () => _abrirPlataformaMobile(nome, aoVivo: aoVivo), borderRadius: BorderRadius.circular(10), child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), decoration: BoxDecoration(color: const Color(0xFF141923), borderRadius: BorderRadius.circular(10), border: Border.all(color: cor.withOpacity(0.6), width: 1.3)), child: Text(nome, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800))));
    }
    if (emWrap) return Wrap(spacing: 8, runSpacing: 8, children: plataformas.map(chipPlat).toList());
    return Padding(padding: const EdgeInsets.only(bottom: 14), child: SizedBox(height: 44, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: plataformas.length, separatorBuilder: (_, __) => const SizedBox(width: 8), itemBuilder: (_, i) => chipPlat(plataformas[i]))));
  }

  void _abrirPlataformaMobile(String nome, {bool aoVivo = false}) {
    if (true) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TvFiltroScreen(
            tituloPagina: nome,
            catalogoCompleto: widget.catalogo,
            filtroPlataforma: nome,
            onAbrirObra: widget.onAbrirObra,
          ),
        ),
      );
      return;
    }
    final termos = nome.toLowerCase().split('/').map((e) => SupabaseService.normalizarTexto(e.trim())).toList();
    final filtrados = widget.catalogo.where((o) {
      if (aoVivo && !o.isTvAoVivo) return false;
      final txt = SupabaseService.normalizarTexto('${o.titulo} ${o.categoria} ${o.genero} ${o.tags.join(' ')}');
      return termos.any((t) => t.isNotEmpty && txt.contains(t));
    }).toList();

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0A0C10),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0A0C10),
            title: Text(nome, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          body: filtrados.isEmpty
              ? const Center(child: Text('Nenhum título encontrado para esta plataforma.', style: TextStyle(color: Colors.white60)))
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    childAspectRatio: 0.62,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: filtrados.length,
                  itemBuilder: (_, idx) => TvPosterCard(
                    obra: filtrados[idx],
                    width: 110,
                    onTap: () => widget.onAbrirObra(filtrados[idx]),
                  ),
                ),
        ),
      ),
    );
  }

  List<ObraAgrupada> _getCanaisSportsMobile() {
    if (_canaisSportsMobileCache.isEmpty && widget.catalogo.isNotEmpty) {
      _canaisSportsMobileCache = widget.catalogo.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
    }
    return _canaisSportsMobileCache;
  }

  Future<void> _abrirJogoMobile(dynamic jogo) async {
    final canaisSports = _getCanaisSportsMobile();
    final cj = await UsuarioAcessoService.buscarJogoPorTimesNaLista('${jogo.timeCasa}', '${jogo.timeFora}');
    if (!mounted) return;
    final canal = cj ?? LiveSportsService.instance.encontrarCanalParaJogo(jogo, canaisSports) ?? UsuarioAcessoService.buscarCanalEsportivoNaLista(jogo.emissora);
    if (canal != null) {
      widget.onAbrirObra(canal);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Canal ao vivo não encontrado para este jogo. Abrindo TV ao Vivo...')),
      );
      setState(() => _navIndex = 1);
    }
  }

  Widget _buildCardJogoMobile(dynamic jogo, {double? width}) {
    final canaisSports = _getCanaisSportsMobile();
    final canalNome = LiveSportsService.instance.nomeCanalExibicao(jogo, canaisSports);
    return InkWell(
      onTap: () => _abrirJogoMobile(jogo),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF141923),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: jogo.aoVivo ? const Color(0xFFE50914) : const Color(0xFF262F40), width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: jogo.aoVivo ? const Color(0xFFE50914) : Colors.blueGrey.shade800,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    jogo.aoVivo ? '● LIVE' : '${jogo.statusTexto}',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${jogo.campeonato}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: Colors.white60, fontSize: 10),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [if (jogo.escudoCasa.toString().startsWith('http')) ...[CachedNetworkImage(imageUrl: VpsRamService.imgProxy(jogo.escudoCasa), width: 20, height: 20, memCacheWidth: 64, maxWidthDiskCache: 64, fit: BoxFit.contain, errorWidget: (_, __, ___) => const Icon(Icons.shield_outlined, size: 16, color: Colors.white54)), const SizedBox(width: 5)], Expanded(child: Text('${jogo.timeCasa}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)))]),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    jogo.aoVivo ? '${jogo.placarCasa} x ${jogo.placarFora}' : 'VS',
                    style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 13, fontWeight: FontWeight.w900),
                  ),
                ),
                Expanded(
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.end, children: [Expanded(child: Text('${jogo.timeFora}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700))), if (jogo.escudoFora.toString().startsWith('http')) ...[const SizedBox(width: 5), CachedNetworkImage(imageUrl: VpsRamService.imgProxy(jogo.escudoFora), width: 20, height: 20, memCacheWidth: 64, maxWidthDiskCache: 64, fit: BoxFit.contain, errorWidget: (_, __, ___) => const Icon(Icons.shield_outlined, size: 16, color: Colors.white54))]]),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Assistir em: $canalNome',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaixaJogosMobile() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(child: Text('Jogos de Hoje', style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800))),
              TextButton.icon(onPressed: () => LiveSportsService.abrirModalTabelas(context), icon: const Icon(Icons.leaderboard_rounded, size: 15, color: Color(0xFFF5B82E)), label: const Text('Tabelas', style: TextStyle(color: Color(0xFFF5B82E), fontSize: 12, fontWeight: FontWeight.bold))),
              TextButton(
                onPressed: () => setState(() => _navIndex = 2),
                child: const Text('Ver todos', style: TextStyle(color: Color(0xFFF5B82E), fontSize: 12)),
              ),
            ],
          ),
          SizedBox(
            height: 106,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _jogosHoje.length.clamp(0, 8),
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, idx) => _buildCardJogoMobile(_jogosHoje[idx], width: 250),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAbaTvAoVivoMobile() {
    final canais = widget.catalogo.where((o) => o.isTvAoVivo).toList();
    final cats = <String>{'Todos'};
    for (final c in canais) {
      if (c.genero.trim().isNotEmpty) cats.add(c.genero.split(',').first.trim());
    }
    final listaCats = cats.toList();
    final filtrados = _catTvSelecionada == 'Todos'
        ? canais
        : canais.where((c) => c.genero.toLowerCase().contains(_catTvSelecionada.toLowerCase())).toList();

    return Column(
      children: [
        SizedBox(
          height: 46,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            scrollDirection: Axis.horizontal,
            itemCount: listaCats.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final cat = listaCats[idx];
              final sel = cat == _catTvSelecionada;
              return ChoiceChip(
                label: Text(cat),
                selected: sel,
                selectedColor: const Color(0xFFF5B82E),
                backgroundColor: const Color(0xFF141923),
                labelStyle: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                onSelected: (_) => setState(() => _catTvSelecionada = cat),
              );
            },
          ),
        ),
        Expanded(
          child: filtrados.isEmpty
              ? const Center(child: Text('Nenhum canal ao vivo encontrado.', style: TextStyle(color: Colors.white60)))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtrados.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final canal = filtrados[idx];
                    return ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      tileColor: const Color(0xFF141923),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: canal.capaUrl.isNotEmpty
                            ? CachedNetworkImage(imageUrl: VpsRamService.imgProxy(canal.capaUrl), width: 48, height: 48, memCacheWidth: 120, placeholder:(_,__)=>ColoredBox(color:const Color(0xFF141821)),fadeInDuration: Duration.zero, fit: BoxFit.cover, errorWidget: (_, __, ___) => const Icon(Icons.live_tv, color: Color(0xFFF5B82E)))
                            : const Icon(Icons.live_tv, color: Color(0xFFF5B82E), size: 32),
                      ),
                      title: Text(canal.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      subtitle: Text(canal.genero.isNotEmpty ? canal.genero : 'TV Ao Vivo', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      trailing: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFF5B82E), size: 30),
                      onTap: () => widget.onAbrirObra(canal),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAbaJogosMobile() {
    return JogosDoDiaView(
      catalogoCompleto: widget.catalogo,
      onAbrirObra: widget.onAbrirObra,
      jogosIniciais: _jogosHoje.whereType<JogoAoVivoInfo>().toList(),
      onRefreshExterno: _carregarJogos,
    );
  }

  Widget _buildShelfMobile(
    String titulo,
    List<ObraAgrupada> itens, {
    bool numerado = false,
    bool mostrarProgresso = false,
  }) {
    if (itens.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          SizedBox(
            height: 235,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: itens.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, idx) {
                final obra = itens[idx];
                final prog = mostrarProgresso
                    ? (_progressoMap[obra.chaveGrupo]?['progresso'] as double?)
                    : null;
                return TvPosterCard(
                  obra: obra,
                  width: 132,
                  rankNumero: numerado ? idx + 1 : null,
                  progresso: prog,
                  onTap: () {
                    widget.onAbrirObra(obra);
                    Future.delayed(const Duration(seconds: 2), _carregarProgresso);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
