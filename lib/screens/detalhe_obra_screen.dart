import 'package:http/http.dart' as http;
import 'dart:convert';
import '../services/tv_connect_service.dart';
import '../services/vps_ram_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/midia_model.dart';
import '../services/supabase_service.dart';
import '../services/cdn_stream_service.dart';
import '../services/max_assistant_service.dart';
import '../widgets/cinema_widgets.dart';
import '../widgets/max_assistant_overlay.dart';
import 'player_screen.dart';

class DetalheObraScreen extends StatefulWidget {
  final ObraAgrupada obra;
  final List<ObraAgrupada> catalogoCompleto;

  const DetalheObraScreen({
    super.key,
    required this.obra,
    this.catalogoCompleto = const [],
  });

  @override
  State<DetalheObraScreen> createState() => _DetalheObraScreenState();
}

class _DetalheObraScreenState extends State<DetalheObraScreen> {
  late ObraAgrupada _obraAtual;
  bool _favorito = false;
  DateTime? _bloqueioVoltarAte; // [BLINDADO - GUARD VOLTAR PLAYER]
  double _progressoSalvo = 0.0;
  int _posicaoSalvaSegundos = 0;
  String _fonteSalvaId = '';
  String _etiquetaSalva = '';
  int _temporadaSelecionada = 1;
  String _audioSelecionado = '';
  String _resolucaoSelecionada = '';
  bool? _modoTvForcado;
  List<ObraAgrupada> _relacionadosCache = const []; // [BLINDADO - CACHE RELACIONADOS DETALHE]

  @override
  void initState() {
    super.initState();
    _obraAtual = widget.obra;
    MaxAssistantService.instance.definirObraEmVisualizacao(_obraAtual);
    if (_obraAtual.temporadasDisponiveis.isNotEmpty) {
      _temporadaSelecionada = _obraAtual.temporadasDisponiveis.first;
    }
    if (_obraAtual.audiosDisponiveis.isNotEmpty) {
      _audioSelecionado = _obraAtual.audiosDisponiveis.first;
    }
    if (_obraAtual.resolucoesDisponiveis.isNotEmpty) {
      _resolucaoSelecionada = _obraAtual.resolucoesDisponiveis.first;
    }
    _relacionadosCache = _calcularRelacionados(); // [BLINDADO - INIT CACHE RELACIONADOS]
    SharedPreferences.getInstance().then((p) { if (mounted) setState(() => _modoTvForcado = p.getBool('modo_tv_forcado')); });
    _carregarDetalhesExtras();
    final _bm=_escolherMelhorFonte();if(_bm!=null&&_ehMagnet(_bm))CdnStreamService.preAquecerMagnet(_bm.urlStream);
  }

  @override
  void dispose() {
    MaxAssistantService.instance.definirObraEmVisualizacao(null);
    super.dispose();
  }

  Future<void> _carregarDetalhesExtras() async {
    // [BLINDADO - VERIFICA LINKS REAIS ANTES DE EM BREVE] Sempre consulta catalogo_midia antes de marcar Em Breve.
    // [BLINDADO - BUSCA FONTES USR M3U E FILTRO MAGNET]
    if (_obraAtual.fontes.isEmpty || (_obraAtual.isSerie && _obraAtual.fontes.length <= 1) || !_obraAtual.fontes.any((f)=>f.id.startsWith('usr_') || f.id.startsWith('u_'))) {
      final fontesNuvem = await SupabaseService.carregarFontesDaObra(_obraAtual);
      final limpas=fontesNuvem;
      if (mounted && limpas.isNotEmpty) {
        setState(() {
          _obraAtual = _obraAtual.copyWith(fontes: limpas);
          if (_obraAtual.temporadasDisponiveis.isNotEmpty) _temporadaSelecionada = _obraAtual.temporadasDisponiveis.first;
          if (_obraAtual.audiosDisponiveis.isNotEmpty) _audioSelecionado = _obraAtual.audiosDisponiveis.first;
          if (_obraAtual.resolucoesDisponiveis.isNotEmpty) _resolucaoSelecionada = _obraAtual.resolucoesDisponiveis.first;
        });
        final _bm=_escolherMelhorFonte();if(_bm!=null&&_ehMagnet(_bm))CdnStreamService.preAquecerMagnet(_bm.urlStream);
      }
    }
    // [BLINDADO - DETALHES EM PARALELO] Busca favoritos e progresso simultaneamente.
    final resPar = await Future.wait([
      SupabaseService.carregarFavoritos(),
      SupabaseService.carregarProgressoAssistido(),
    ]);
    final favs = resPar[0] as Set<String>;
    final progMap = resPar[1] as Map<String, Map<String, dynamic>>;
    final infoProg = progMap[_obraAtual.chaveGrupo];
    final progVal = (infoProg?['progresso'] as num?)?.toDouble() ?? 0.0;
    final posSeg = (infoProg?['posicao_seg'] as num?)?.toInt() ?? 0;
    final fId = (infoProg?['fonte_id'] ?? '').toString();
    final etq = (infoProg?['etiqueta'] ?? '').toString();
    if (mounted) {
      setState(() {
        _favorito = favs.contains(_obraAtual.chaveGrupo);
        _progressoSalvo = progVal;
        _posicaoSalvaSegundos = posSeg;
        _fonteSalvaId = fId;
        _etiquetaSalva = etq;
        if (_obraAtual.isSerie && fId.isNotEmpty) {
          final achada = _obraAtual.fontes.where((f) => f.id == fId);
          if (achada.isNotEmpty && achada.first.temporada != null) {
            _temporadaSelecionada = achada.first.temporada!;
          }
        }
      });
    }
    final enriquecido = await SupabaseService.enriquecerComTmdb(_obraAtual);
    if (enriquecido.fontes.isEmpty || (enriquecido.isSerie && enriquecido.fontes.length <= 1) || !enriquecido.fontes.any((f)=>f.id.startsWith('usr_') || f.id.startsWith('u_'))) { final f2=await SupabaseService.carregarFontesDaObra(enriquecido); if(f2.isNotEmpty && mounted) { setState(()=>_obraAtual=enriquecido.copyWith(fontes:f2)); MaxAssistantService.instance.definirObraEmVisualizacao(_obraAtual); return; } }
    if (mounted) {
      setState(() => _obraAtual = enriquecido);
      MaxAssistantService.instance.definirObraEmVisualizacao(_obraAtual);
      final _bm=_escolherMelhorFonte();if(_bm!=null&&_ehMagnet(_bm))CdnStreamService.preAquecerMagnet(_bm.urlStream);
    }
  }

  Future<void> _alternarFavorito() async {
    final novo = await SupabaseService.alternarFavorito(_obraAtual.chaveGrupo, obra: _obraAtual);
    if (mounted) {
      setState(() => _favorito = novo);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(novo ? 'Adicionado aos Meus Favoritos!' : 'Removido dos Favoritos.'),
        ),
      );
    }
  }

  FonteMidia? get _fonteMagnetDisponivel {
    final l = <FonteMidia>[];
    for (final f in _obraAtual.fontes) {
      if (_ehMagnet(f) && f.urlStream.trim().isNotEmpty) {
        l.add(f);
      } else {
        final b = f.urlStreamBackup.trim();
        final bl = b.toLowerCase();
        if (bl.startsWith('magnet:') || bl.endsWith('.torrent')) {
          l.add(FonteMidia(
            id: f.id,
            titulo: f.titulo,
            categoria: f.categoria,
            urlStream: b,
            urlStreamBackup: f.urlStream,
            formato: f.formato,
            resolucao: f.resolucao,
            tipoAudio: f.tipoAudio,
            idiomasAudio: f.idiomasAudio,
            headers: f.headers,
            temporada: f.temporada,
            episodio: f.episodio,
          ));
        }
      }
    }
    if (l.isEmpty) return null;
    if (_audioSelecionado.isNotEmpty) {
      final a = l.where((f) => (f.tipoAudio == _audioSelecionado || f.idiomasAudio.contains(_audioSelecionado))).toList();
      if (a.isNotEmpty) return a.first;
    }
    return l.first;
  }


  static final Map<String, Map<int, String>> _cacheNomesEpTmdb = {};
  final Set<String> _buscandoNomesEpTmdb = {};

  void _agendarNomesEpTmdb(int temp) {
    final tid = _obraAtual.tmdbId ?? 0;
    if (!_obraAtual.isSerie || tid <= 0) return;
    final key = '${tid}_$temp';
    if (_cacheNomesEpTmdb.containsKey(key) || _buscandoNomesEpTmdb.contains(key)) return;
    final apiKey = SupabaseService.tmdbApiKey;
    _buscandoNomesEpTmdb.add(key);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final uri = apiKey.isNotEmpty
            ? Uri.parse('https://api.themoviedb.org/3/tv/$tid/season/$temp?api_key=$apiKey&language=pt-BR')
            : Uri.parse('${SupabaseService.vpsDbUrl}/tmdb/season/$tid/$temp');
        final r = await http.get(uri, headers: apiKey.isEmpty ? SupabaseService.vpsHeaders : null).timeout(const Duration(seconds: 8));
        if (r.statusCode == 200) {
          final j = jsonDecode(r.body);
          final eps = j is Map ? j['episodes'] : null;
          final mapa = <int, String>{};
          if (eps is List) {
            for (final e in eps) {
              if (e is Map) {
                final numEp = e['episode_number'];
                final nm = (e['name'] ?? '').toString().trim();
                if (numEp is int && nm.isNotEmpty) mapa[numEp] = nm;
              }
            }
          }
          _cacheNomesEpTmdb[key] = mapa;
          if (mounted && mapa.isNotEmpty) setState(() {});
        } else {
          _buscandoNomesEpTmdb.remove(key);
        }
      } catch (_) {
        _buscandoNomesEpTmdb.remove(key);
      }
    });
  }

  static bool _ehMagnet(FonteMidia f){final u=f.urlStream.trim().toLowerCase();return u.startsWith('magnet:')||u.endsWith('.torrent');}
  FonteMidia? _escolherMelhorFonte([int? epNumero]) {
    if (_obraAtual.fontes.isEmpty) return null;
    var candidatas = _obraAtual.fontes;
    if (_obraAtual.isSerie) {
      candidatas = candidatas.where((f) => (f.temporada ?? 1) == _temporadaSelecionada).toList();
      if (epNumero != null) {
        candidatas = candidatas.where((f) => f.episodio == epNumero).toList();
      }
    }
    if (candidatas.isEmpty) candidatas = _obraAtual.fontes;
    // [BLINDADO - MAGNET APENAS RESERVA]
    final diretas=candidatas.where((f)=>!_ehMagnet(f)).toList();
    if(diretas.isNotEmpty)candidatas=diretas;

    // [BLINDADO - PLAYER PRIORIZA M3U/TS SOBRE MAGNET] So usa magnet/torrent se nao existir M3U/.ts/HTTP na lista.
    bool ehMagnet(FonteMidia f) {
      final u = f.urlStream.trim().toLowerCase();
      return u.startsWith('magnet:') || u.contains('.torrent') || u.contains('torrserver');
    }
    final naoMagnet = candidatas.where((f) => !ehMagnet(f)).toList();
    if (naoMagnet.isNotEmpty) {
      naoMagnet.sort((a, b) {
        final ua = (a.id.startsWith('usr_') || a.id.startsWith('u_')) ? 0 : 1;
        final ub = (b.id.startsWith('usr_') || b.id.startsWith('u_')) ? 0 : 1;
        return ua.compareTo(ub);
      });
      candidatas = naoMagnet;
    }

    final matchExato = candidatas.where((f) =>
        (_audioSelecionado.isEmpty || f.tipoAudio.toLowerCase().contains(_audioSelecionado.toLowerCase())) &&
        (_resolucaoSelecionada.isEmpty || f.resolucao.toLowerCase().contains(_resolucaoSelecionada.toLowerCase())));
    if (matchExato.isNotEmpty) return matchExato.first;

    final matchAudio = candidatas.where((f) =>
        _audioSelecionado.isEmpty || f.tipoAudio.toLowerCase().contains(_audioSelecionado.toLowerCase()));
    if (matchAudio.isNotEmpty) return matchAudio.first;

    return candidatas.first;
  }

  Future<void> _reproduzir([FonteMidia? fonteEspecifica]) async {
    // [BLINDADO - REPRODUZIR TV SEMPRE] Carrega fontes da nuvem mesmo se totalFontes vier zerado em canais TV.
    if (fonteEspecifica == null && (_obraAtual.fontes.isEmpty || (_obraAtual.isSerie && _obraAtual.fontes.length <= 1) || !_obraAtual.fontes.any((f)=>f.id.startsWith('usr_') || f.id.startsWith('u_')))) {
      final fontesNuvem = await SupabaseService.carregarFontesDaObra(_obraAtual);
      if (mounted && fontesNuvem.isNotEmpty) {
        setState(() => _obraAtual = _obraAtual.copyWith(fontes: fontesNuvem));
      }
    }
    if (!mounted) return;
    FonteMidia? alvo = fonteEspecifica;
    if (alvo == null && _obraAtual.isSerie && _obraAtual.fontes.isNotEmpty) {
      if (_fonteSalvaId.isNotEmpty) {
        final porId = _obraAtual.fontes.where((f) => f.id == _fonteSalvaId);
        if (porId.isNotEmpty) alvo = porId.first;
      }
      if (alvo == null && _etiquetaSalva.isNotEmpty) {
        final porEtq = _obraAtual.fontes.where((f) => f.etiquetaEpisodio == _etiquetaSalva);
        if (porEtq.isNotEmpty) alvo = porEtq.first;
      }
    }
    alvo ??= _escolherMelhorFonte();
    if (alvo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Este título do Top 100 ainda está em breve no catálogo.')),
      );
      return;
    }
    final tempAtiva = alvo.temporada ?? _temporadaSelecionada;
    // [BLINDADO - EPISODIOS DEDUPLICADOS PLAYER] Remove duplicatas por episodio antes de abrir o player.
    final epsBrutos = (_obraAtual.isSerie ? _obraAtual.episodiosDaTemporada(tempAtiva) : <FonteMidia>[]).toList()..sort((a,b)=>(_ehMagnet(a)?1:0).compareTo(_ehMagnet(b)?1:0));
    final epsVistos = <int>{};
    final eps = <FonteMidia>[];
    for (final ep in epsBrutos) {
      final numEp = ep.episodio ?? -1;
      if (numEp <= 0 || epsVistos.add(numEp)) eps.add(ep);
    }
    eps.sort((a, b) => (a.episodio ?? 0).compareTo(b.episodio ?? 0));
    final mesmoEpSalvo = !_obraAtual.isSerie ||
        (fonteEspecifica == null && _fonteSalvaId.isNotEmpty) ||
        (_fonteSalvaId.isNotEmpty && alvo.id == _fonteSalvaId) ||
        (_etiquetaSalva.isNotEmpty && alvo.etiquetaEpisodio.isNotEmpty && alvo.etiquetaEpisodio == _etiquetaSalva);
    double progAbrir = mesmoEpSalvo ? _progressoSalvo : 0.0;
    int posAbrir = mesmoEpSalvo ? _posicaoSalvaSegundos : 0;
    if (posAbrir < 10 && !_obraAtual.isTvAoVivo) { // [BLINDADO - FALLBACK PROG LOCAL DETALHE]
      try {
        final sp = await SharedPreferences.getInstance();
        final _temEpNum = _obraAtual.isSerie && (alvo.episodio ?? 0) > 0;
        final _kEpSe = _temEpNum ? 'prog_seg_${_obraAtual.chaveGrupo}_S${alvo.temporada ?? 1}E${alvo.episodio}' : '';
        final pLoc = _obraAtual.isSerie
            ? (sp.getInt('prog_seg_${_obraAtual.chaveGrupo}_${alvo.id}') ?? (_temEpNum ? sp.getInt(_kEpSe) : null) ?? 0)
            : (sp.getInt('prog_seg_${_obraAtual.chaveGrupo}_${alvo.id}') ?? sp.getInt('prog_seg_${_obraAtual.chaveGrupo}') ?? 0);
        if (pLoc > posAbrir) { posAbrir = pLoc; if (progAbrir <= 0.0) progAbrir = 0.1; }
      } catch (_) {}
    }
    if (posAbrir >= 10 && progAbrir < 0.95 && !_obraAtual.isTvAoVivo) {
      final mm = (posAbrir ~/ 60).toString().padLeft(2,'0'), ss = (posAbrir % 60).toString().padLeft(2,'0');
      final esc = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF141923),
        title: const Text('Continuar assistindo?', style: TextStyle(color: Colors.white)),
        content: Text(_obraAtual.isSerie && alvo!.etiquetaEpisodio.isNotEmpty ? '${alvo!.etiquetaEpisodio} • Você parou em $mm:$ss.' : 'Você parou em $mm:$ss.', style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Começar do início', style: TextStyle(color: Colors.white70))),
          ElevatedButton(autofocus: true, style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF5B82E), foregroundColor: Colors.black), onPressed: () => Navigator.pop(c, true), child: Text('Continuar de $mm:$ss')),
        ],
      ));
      if (esc == null || !mounted) return;
      if (!esc) {
        progAbrir = 0.0;
        posAbrir = 0;
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.remove('prog_seg_${_obraAtual.chaveGrupo}_${alvo.id}');
          if (alvo.etiquetaEpisodio.isNotEmpty) await sp.remove('prog_seg_${_obraAtual.chaveGrupo}_${alvo.etiquetaEpisodio}');
          if (_obraAtual.isSerie && (alvo.episodio ?? 0) > 0) await sp.remove('prog_seg_${_obraAtual.chaveGrupo}_S${alvo.temporada ?? 1}E${alvo.episodio}');
          if (!_obraAtual.isSerie) await sp.remove('prog_seg_${_obraAtual.chaveGrupo}');
        } catch (_) {}
      }
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CinemaPlayerScreen(
          obra: _obraAtual,
          fonteInicial: alvo!,
          listaEpisodios: eps,
          progressoInicial: progAbrir,
          posicaoInicialSegundos: posAbrir,
        ),
      ),
    ).then((_) { _bloqueioVoltarAte = DateTime.now().add(const Duration(milliseconds: 550)); _atualizarApenasProgressoEFavorito(); }); // [BLINDADO - RETORNO LEVE PLAYER]
  }

  // [BLINDADO - METODO RELACIONADOS CACHE] Calcula relacionados 1 vez e atualiza so progresso/favorito ao voltar do player.
  Future<void> _atualizarApenasProgressoEFavorito() async {
    final res = await Future.wait([
      SupabaseService.carregarFavoritos(),
      SupabaseService.carregarProgressoAssistido(),
    ]);
    final favs = res[0] as Set<String>;
    final progMap = res[1] as Map<String, Map<String, dynamic>>;
    final infoProg = progMap[_obraAtual.chaveGrupo];
    if (!mounted) return;
    setState(() {
      _favorito = favs.contains(_obraAtual.chaveGrupo);
      _progressoSalvo = (infoProg?['progresso'] as num?)?.toDouble() ?? 0.0;
      _posicaoSalvaSegundos = (infoProg?['posicao_seg'] as num?)?.toInt() ?? 0;
      _fonteSalvaId = (infoProg?['fonte_id'] ?? '').toString();
      _etiquetaSalva = (infoProg?['etiqueta'] ?? '').toString();
    });
  }

  List<ObraAgrupada> _calcularRelacionados() {
    if (widget.catalogoCompleto.isEmpty) return const [];
    final genPrincipal = _obraAtual.genero.split(',').first.trim().toLowerCase();
    return widget.catalogoCompleto
        .where((o) =>
            o.chaveGrupo != _obraAtual.chaveGrupo &&
            (genPrincipal.isEmpty || o.genero.toLowerCase().contains(genPrincipal)))
        .take(12)
        .toList();
  }

  List<ObraAgrupada> get _relacionados => _relacionadosCache;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    final bgImg = _obraAtual.bannerUrl.isNotEmpty ? _obraAtual.bannerUrl : _obraAtual.capaUrl;
    final epsTemporada = _obraAtual.isSerie
        ? _obraAtual.episodiosDaTemporada(_temporadaSelecionada)
        : <FonteMidia>[];

    // Agrupa episódios únicos por número de episódio
    final Map<int, FonteMidia> epsUnicos = {};
    for (final f in (epsTemporada.toList()..sort((a,b)=>(_ehMagnet(a)?1:0).compareTo(_ehMagnet(b)?1:0)))) {
      final numEp = f.episodio ?? (epsUnicos.length + 1);
      epsUnicos.putIfAbsent(numEp, () => f);
    }
    // [BLINDADO - ORDEM EPISODIOS GLOBAL 1..N]
    final chavesEps = epsUnicos.keys.toList()..sort();
    final listaEps = chavesEps.map((k) => epsUnicos[k]!).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_bloqueioVoltarAte != null && DateTime.now().isBefore(_bloqueioVoltarAte!)) return;
        Navigator.of(context).pop();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFF0A0C10),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (bgImg.isNotEmpty)
            CachedNetworkImage(
              imageUrl: VpsRamService.imgProxy(bgImg),
              fit: BoxFit.cover,
              memCacheWidth: 360, maxWidthDiskCache: 360,
              fadeInDuration: Duration.zero,
              color: Colors.black.withOpacity(0.76),
              colorBlendMode: BlendMode.darken,
            ),
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Color(0xF00A0C10), Color(0xAA0A0C10), Color(0xDD0A0C10)],
              ),
            ),
          ),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(26, 12, 26, 36),
              children: [
                Row(
                  children: [
                    CinemaFocusBox(
                      borderRadius: 24,
                      onTap: () => Navigator.pop(context),
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.arrow_back, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _obraAtual.titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MaxMicButton(onPressed: () => MaxAssistantModal.abrir(context)),
                  ],
                ),
                const SizedBox(height: 16),
                if (isWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: _buildInfoPrincipal()),
                      const SizedBox(width: 24),
                      Expanded(flex: 4, child: _buildPreviewCard(bgImg)),
                    ],
                  )
                else ...[
                  _buildPreviewCard(bgImg),
                  const SizedBox(height: 18),
                  _buildInfoPrincipal(),
                ],
                if (_obraAtual.isSerie && _obraAtual.disponivelParaAssistir) ...[
                  const SizedBox(height: 26),
                  Row(
                    children: [
                      const Text('Temporadas:', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FocusTraversalGroup(
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: _obraAtual.temporadasDisponiveis.map((t) {
                              final ativo = t == _temporadaSelecionada;
                              return CinemaFocusBox(
                                borderRadius: 18,
                                onTap: () => setState(() => _temporadaSelecionada = t),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: ativo ? const Color(0xFFF5B82E) : const Color(0xFF1A202E),
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Text(
                                    'Temp. $t',
                                    style: TextStyle(color: ativo ? Colors.black : Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FocusTraversalGroup(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: List.generate(listaEps.length, (idx) {
                        final ep = listaEps[idx];
                        final tEp = ep.temporada ?? _temporadaSelecionada;
                        final nEp = ep.episodio ?? (idx + 1);
                        final label = ep.etiquetaEpisodio.isNotEmpty ? ep.etiquetaEpisodio : 'S$tEp - E$nEp';
                        String nomeEp = '';
                        for (final fx in _obraAtual.fontes) {
                          if ((fx.temporada ?? 1) == tEp && fx.episodio == nEp && fx.titulo.contains('—')) {
                            final pt = fx.titulo.split('—').last.trim();
                            if (pt.isNotEmpty) { nomeEp = pt; break; }
                          }
                        }
                        if (nomeEp.isEmpty && ep.titulo.contains('—')) {
                          nomeEp = ep.titulo.split('—').last.trim();
                        }
                        if (nomeEp.isEmpty && _obraAtual.isSerie) {
                          final _tKey = '${_obraAtual.tmdbId ?? 0}_$tEp';
                          final _tNome = _cacheNomesEpTmdb[_tKey]?[nEp];
                          if (_tNome != null && _tNome.isNotEmpty) {
                            nomeEp = _tNome;
                          } else {
                            _agendarNomesEpTmdb(tEp);
                          }
                        }
                        FonteMidia? torEp;
                        for (final f in _obraAtual.fontes) {
                          if ((f.temporada ?? 1) != tEp || f.episodio != nEp) continue;
                          if (_ehMagnet(f) && f.urlStream.trim().isNotEmpty) {
                            torEp = f;
                            break;
                          }
                          final _b = f.urlStreamBackup.trim();
                          final _bl = _b.toLowerCase();
                          if (_bl.startsWith('magnet:') || _bl.endsWith('.torrent')) {
                            torEp = FonteMidia(
                              id: f.id,
                              titulo: f.titulo,
                              categoria: f.categoria,
                              urlStream: _b,
                              urlStreamBackup: f.urlStream,
                              formato: f.formato,
                              resolucao: f.resolucao,
                              tipoAudio: f.tipoAudio,
                              idiomasAudio: f.idiomasAudio,
                              headers: f.headers,
                              temporada: f.temporada,
                              episodio: f.episodio,
                            );
                            break;
                          }
                        }
                        if (torEp == null) {
                          final packs = <FonteMidia>[];
                          final packHashes = <String>{};
                          final rxBtih = RegExp(r'btih:([a-fA-F0-9]{40})');
                          for (final f in _obraAtual.fontes) {
                            if (_ehMagnet(f) && (f.episodio == null || f.episodio! <= 0)) {
                              final mH = rxBtih.firstMatch(f.urlStream);
                              final hLow = (mH?.group(1) ?? f.urlStream).toLowerCase();
                              if (packHashes.add(hLow)) packs.add(f);
                            }
                          }
                          if (packs.isNotEmpty) {
                            final f = packs.first;
                            final baseMag = f.urlStream.split('#').first;
                            final alts = <String>[];
                            for (final p in packs.skip(1)) {
                              final mH = rxBtih.firstMatch(p.urlStream);
                              if (mH != null) alts.add(mH.group(1)!.toLowerCase());
                            }
                            final sufAlts = alts.isNotEmpty ? '|${alts.join(',')}' : '';
                            torEp = FonteMidia(
                              id: '${f.id}_S${tEp}E$nEp',
                              titulo: '${_obraAtual.titulo} T${tEp}E$nEp [Torrent]',
                              categoria: f.categoria,
                              urlStream: '$baseMag#ep=S${tEp}E$nEp$sufAlts',
                                urlStreamBackup: f.urlStreamBackup,
                                formato: f.formato,
                                resolucao: f.resolucao,
                                tipoAudio: f.tipoAudio,
                                idiomasAudio: f.idiomasAudio,
                                headers: f.headers,
                              temporada: tEp,
                              episodio: nEp,
                            );
                          }
                        }
                        final btnEp = CinemaFocusBox(
                          borderRadius: 8,
                          scaleOnFocus: 1.05,
                          onTap: () => _reproduzir(_escolherMelhorFonte(ep.episodio) ?? ep),
                          child: Container(
                            width: nomeEp.isNotEmpty ? (torEp == null ? 210 : 196) : (torEp == null ? 156 : 148),
                            height: 52,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF171C26),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: nomeEp.isEmpty
                                ? Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5))
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                                      const SizedBox(height: 2),
                                      Text(nomeEp, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500)),
                                    ],
                                  ),
                          ),
                        );
                        if (torEp == null) return btnEp;
                        final torAlvo = torEp;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            btnEp,
                            const SizedBox(width: 6),
                            CinemaFocusBox(
                              borderRadius: 8,
                              scaleOnFocus: 1.06,
                              onTap: () => _reproduzir(torAlvo),
                              child: Container(
                                height: 52,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2B210B),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFF5B82E)),
                                ),
                                child: const Text('Torrent', style: TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w800, fontSize: 12)),
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ],
                if (_relacionados.isNotEmpty) ...[
                  const SizedBox(height: 28),
                  const Text('Você também pode gostar', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  FocusTraversalGroup(
                    child: SizedBox(
                      height: 248,
                      child: ListView.separated(
                        clipBehavior: Clip.none,
                        scrollDirection: Axis.horizontal,
                        itemCount: _relacionados.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (_, idx) => TvPosterCard(
                          obra: _relacionados[idx],
                          onTap: () {
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (_) => DetalheObraScreen(
                                  obra: _relacionados[idx],
                                  catalogoCompleto: widget.catalogoCompleto,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildPreviewCard(String img) {
    return CinemaFocusBox(
      onTap: () => _reproduzir(),
      borderRadius: 14,
      scaleOnFocus: 1.035,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (img.isNotEmpty)
                CachedNetworkImage(imageUrl: VpsRamService.imgProxy(img), fit: BoxFit.cover, memCacheWidth: 360, maxWidthDiskCache: 360, fadeInDuration: Duration.zero)
              else
                Container(color: const Color(0xFF161A23)),
              Container(color: Colors.black38),
              Center(
                child: CircleAvatar(
                  radius: 30,
                  backgroundColor: const Color(0xFFF5B82E),
                  child: Icon(
                    _obraAtual.disponivelParaAssistir ? Icons.play_arrow_rounded : Icons.schedule,
                    color: Colors.black,
                    size: 36,
                  ),
                ),
              ),
              Positioned(
                bottom: 10,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    _obraAtual.disponivelParaAssistir ? 'Clique para reproduzir' : 'Em breve no catálogo',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoPrincipal() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (_obraAtual.notaImdb > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(5)),
                child: Text('IMDb ${_obraAtual.notaImdb.toStringAsFixed(1)}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 12)),
              ),
            if (_obraAtual.ano.isNotEmpty)
              Text(_obraAtual.ano, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
            if (_obraAtual.pais.isNotEmpty)
              Text('• ${_obraAtual.pais}', style: const TextStyle(color: Colors.white70)),
            if (_obraAtual.genero.isNotEmpty)
              Text('• ${_obraAtual.genero}', style: const TextStyle(color: Color(0xFFF5B82E))),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          (_obraAtual.sinopse.isNotEmpty && !_obraAtual.sinopse.trim().startsWith('Classificação:') && !_obraAtual.sinopse.trim().startsWith('Direção:') && !_obraAtual.sinopse.trim().startsWith('Elenco:')) ? _obraAtual.sinopse : 'Sinopse indisponível.',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
        ),
        if (_obraAtual.diretor.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Direção: ${_obraAtual.diretor}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
        ],
        if (_obraAtual.elenco.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text('Elenco: ${_obraAtual.elenco}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
        ],
        const SizedBox(height: 16),
        if (_obraAtual.disponivelParaAssistir) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ..._obraAtual.audiosDisponiveis.map(
                (a) => CinemaFocusBox(
                  borderRadius: 18,
                  onTap: () => setState(() => _audioSelecionado = a),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _audioSelecionado == a ? const Color(0xFFF5B82E) : Colors.white12,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(a, style: TextStyle(color: _audioSelecionado == a ? Colors.black : Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ),
              ),
              ..._obraAtual.resolucoesDisponiveis.map(
                (r) => CinemaFocusBox(
                  borderRadius: 18,
                  onTap: () => setState(() => _resolucaoSelecionada = r),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _resolucaoSelecionada == r ? Colors.white24 : Colors.white10,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(r, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            CinemaFocusBox(
              autofocus: true,
              borderRadius: 24,
              scaleOnFocus: 1.06,
              onTap: () => _reproduzir(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                decoration: BoxDecoration(
                  color: _obraAtual.disponivelParaAssistir ? const Color(0xFFF5B82E) : Colors.white24,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_obraAtual.disponivelParaAssistir ? Icons.play_arrow : Icons.schedule, color: _obraAtual.disponivelParaAssistir ? Colors.black : Colors.white70),
                    const SizedBox(width: 8),
                    Text(_obraAtual.disponivelParaAssistir ? (_obraAtual.isTvAoVivo ? 'ASSISTIR AO VIVO' : 'ASSISTIR AGORA') : 'EM BREVE', style: TextStyle(color: _obraAtual.disponivelParaAssistir ? Colors.black : Colors.white70, fontWeight: FontWeight.w900)),
                  ],
                ),
              ),
            ),
            if (_fonteMagnetDisponivel != null)
              CinemaFocusBox(
                borderRadius: 24,
                scaleOnFocus: 1.06,
                onTap: () => _reproduzir(_fonteMagnetDisponivel),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: Colors.deepPurple.shade700.withOpacity(0.85),
                    border: Border.all(color: Colors.purpleAccent.withOpacity(0.7)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.flash_on, color: Colors.white, size: 18),
                      SizedBox(width: 6),
                      Text('Torrent', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ),
            CinemaFocusBox(
              borderRadius: 24,
              scaleOnFocus: 1.06,
              onTap: _alternarFavorito,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: _favorito ? const Color(0xFFF5B82E) : Colors.white30),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_favorito ? Icons.favorite : Icons.favorite_border, color: _favorito ? const Color(0xFFF5B82E) : Colors.white),
                    const SizedBox(width: 8),
                    Text(_favorito ? 'Favoritado' : 'Favoritar', style: TextStyle(color: _favorito ? const Color(0xFFF5B82E) : Colors.white, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            // [BLINDADO - BOTAO ENVIAR PARA TV] [BLINDADO - OCULTAR CAST NO MODO TV]
            if (!(_modoTvForcado ?? (MediaQuery.of(context).size.shortestSide >= 650)))
            CinemaFocusBox(
              borderRadius: 24,
              scaleOnFocus: 1.06,
              onTap: () async {
                final ok = await TvConnectService.enviarComando(
                  acao: 'abrir_obra',
                  payload: {'titulo': _obraAtual.titulo, 'tmdb_id': _obraAtual.tmdbId},
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(ok ? 'Enviado "${_obraAtual.titulo}" para a TV!' : 'Configure o código da TV no ícone Conectar TV.'),
                      backgroundColor: ok ? Colors.green.shade700 : Colors.red.shade700,
                    ),
                  );
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.amber.withOpacity(0.7)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cast_connected, color: Color(0xFFF5B82E), size: 20),
                    SizedBox(width: 8),
                    Text('Enviar p/ TV', style: TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
