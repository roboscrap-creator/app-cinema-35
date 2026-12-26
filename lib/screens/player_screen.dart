// [BLINDADO - TRAVA 2X VOLTAR PLAYER]
// [BLINDADO - PLAYER VOD SEM FALSO AO VIVO PLAY]
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'player/player_relay.dart';
import '../services/vps_ram_service.dart';
import '../services/dlna_cast_service.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../main.dart';
import '../widgets/cinema_widgets.dart';
import '../widgets/max_assistant_overlay.dart';
import '../models/midia_model.dart';
import '../services/supabase_service.dart';
import '../services/torrserver_service.dart';
import '../services/cdn_stream_service.dart';
import '../services/usuario_acesso_service.dart';
import '../services/subtitle_service.dart';
import '../services/max_memory_service.dart';
import '../services/max_assistant_service.dart';
import '../services/catalog_audit_service.dart';

class CinemaPlayerScreen extends StatefulWidget {
  final ObraAgrupada obra;
  final FonteMidia fonteInicial;
  final List<FonteMidia> listaEpisodios;
  final double progressoInicial;
  final int posicaoInicialSegundos;

  const CinemaPlayerScreen({
    super.key,
    required this.obra,
    required this.fonteInicial,
    this.listaEpisodios = const [],
    this.progressoInicial = 0.0,
    this.posicaoInicialSegundos = 0,
  });

  @override
  State<CinemaPlayerScreen> createState() => _CinemaPlayerScreenState();
}

class _CinemaPlayerScreenState extends State<CinemaPlayerScreen> {
  static int _sessoesPlayerAtivas = 0;

  late final Player _player;
  bool? _modoTvForcado;
  ObraAgrupada? _obraAnteriorMax;
  late final VideoController _videoCtrl;
  late FonteMidia _fonteAtual;

  bool _controlesVisiveis = true;
  bool _tentouBackup = false;
  bool _carregandoStream = true;
  String _statusCarregamento = 'Preparando vídeo...';
  double? _progressoCarregamento;
  String? _erroPlayer;
  Timer? _hideTimer;
  Timer? _saveProgressTimer;

  Duration _posicao = Duration.zero;
  Duration _duracao = Duration.zero;
  final ValueNotifier<Duration> _posNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _durNotifier = ValueNotifier(Duration.zero);
  final List<StreamSubscription> _subs = [];
  // [BLINDADO - AVISO EXPIRACAO PLAYER]
  bool _avisoAcessoMostrado = false;
  void _aoMudarAcesso() {
    if (!mounted || _avisoAcessoMostrado) return;
    final motivo = UsuarioAcessoService.motivoNotifier.value;
    if (!UsuarioAcessoService.acessoValido && motivo.isNotEmpty) {
      _avisoAcessoMostrado = true;
      _mostrarOsd(Icons.lock_clock, 'Acesso expirado');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(motivo),
          backgroundColor: const Color(0xFFE50914),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Ativar',
            textColor: const Color(0xFFF5B82E),
            onPressed: () => UsuarioAcessoService.abrirModalAcesso(context),
          ),
        ),
      );
    }
  }
  bool _tocando = true;

  bool _legendaAtiva = true;
  double _tamanhoLegenda = 28.0;
  Color _corLegenda = Colors.white;
  String _legendaSelecionada = 'Nenhuma';
  String _legendaModoPref = ''; // 'embutida' | 'externa' | ''
  String _legendaIdiomaPref = '';
  String _legendaLabelPref = '';
  bool _legendaForcedPref = false;
  int _perfilImagem = 0; // 0=Padrão, 1=Nitidez, 2=Cinema, 3=Vívido, 4=Noite, 5=Personalizado
  double _imgSharpen = 0.0;
  double _imgBrightness = 0.0;
  double _imgContrast = 0.0;
  double _imgSaturation = 0.0;
  double _imgGamma = 0.0;
  double _imgHue = 0.0;
  bool _imgDeband = false;
  final FocusNode _fnImagem = FocusNode();

  int _retryAutoCount = 0;
  int _geracaoPlayback = 0;
  String _viaAtual = '';
  String _urlFinalAberta = '';
  bool _forcandoP2pNaSessao = false;
  bool _tentouDiretoSemRelay = false; // [BLINDADO - FLAG FALLBACK RELAY]
  Duration _ultimaPosicaoBoa = Duration.zero;
  int _segundosTravado = 0;
  int _recuperacoesSessao = 0;
  Timer? _watchdogTimer;
  // [BLINDADO - GUARDA ERRO PLAYER] Impede failovers concorrentes quando mpv dispara multiplos erros.
  bool _tratandoErroPlayer = false;
  Timer? _seekDebounceTimer;
  // [BLINDADO - TIMEOUT FALLBACK RELAY TV] Timer de 7s para cair no link direto se VPS Relay travar.
  Timer? _relayTimeoutTimer;
  bool _operacaoWatchdogEmAndamento = false;
  bool _retomadaAplicada = false;
  int _alvoRetomadaPendenteSeg = 0;
  bool _mostrarBotaoInicio = false;
  bool _arrastandoBarra = false;
  Duration _posicaoPreview = Duration.zero;
  Timer? _scrubHideTimer;
  bool _saindoPlayer = false;
  // [BLINDADO - ANTI SAIDA ACIDENTAL PLAYER 450MS]
  DateTime _bloqueioSairAte = DateTime.fromMillisecondsSinceEpoch(0);
  // [PLAYER PRO] Velocidade, proporção/zoom, atraso de legenda, brilho/volume e trava de tela
  double _velocidade = 1.0;
  static const List<double> _velocidadesDisponiveis = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
  int _modoAspecto = 0; // 0: Ajustar, 1: Preencher, 2: 16:9, 3: 4:3, 4: Zoom
  static const List<String> _nomesAspecto = ['Ajustar', 'Preencher', '16:9', '4:3', 'Zoom'];
  double _atrasoLegenda = 0.0;
  double _brilhoOverlay = 1.0;
  double _volumePlayer = 100.0;
  bool _telaTravada = false;
  double? _gestoInicialY;
  double? _gestoValorInicial;
  bool _gestoEhBrilho = false;
  final FocusNode _fnVelocidade = FocusNode(debugLabel: 'btn_velocidade');
  final FocusNode _fnAspecto = FocusNode(debugLabel: 'btn_aspecto');
  final FocusNode _fnTravar = FocusNode(debugLabel: 'btn_travar');
  final FocusNode _fnMaxPlayer = FocusNode(debugLabel: 'btn_max_player');
  // [PLAYER PRO] Storyboard / Sprite Sheet real (VPS /dev/shm)
  String _spriteUrl = '';
  int _spriteStepSeg = 10;
  int _spriteCols = 10;
  int _spriteRows = 10;
  String _spriteUrlSolicitada = '';
  void _descartarPreviewPlayer() {}

  Future<void> _carregarStoryboard(String urlStream, int durSeg, int geracao, {int tentativa = 0}) async {
    final u = urlStream.trim();
    final ul = u.toLowerCase();
    if (_isCanalTv || !u.startsWith('http') || ul.contains('/live/') || ul.contains('127.0.0.1') || ul.contains('localhost')) return;
    if (durSeg < 60 || !mounted || geracao != _geracaoPlayback) return;
    if (tentativa == 0 && _spriteUrlSolicitada == u) return;
    _spriteUrlSolicitada = u;
    try {
      final uri = Uri.parse('${SupabaseService.vpsDbUrl}/storyboard/meta?url=${Uri.encodeComponent(u)}&dur=$durSeg');
      final r = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 6));
      if (!mounted || geracao != _geracaoPlayback || r.statusCode != 200) return;
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is! Map) return;
      if (d['ready'] == true && (d['url'] ?? '').toString().isNotEmpty) {
        setState(() {
          _spriteUrl = d['url'].toString();
          _spriteCols = (d['cols'] as num?)?.toInt() ?? 10;
          _spriteRows = (d['rows'] as num?)?.toInt() ?? 10;
          _spriteStepSeg = ((d['step'] as num?)?.toInt() ?? 10).clamp(5, 120);
        });
      } else if (d['ok'] == true && tentativa < 4) {
        Future.delayed(const Duration(seconds: 12), () {
          if (mounted && geracao == _geracaoPlayback && _spriteUrl.isEmpty) {
            _carregarStoryboard(u, durSeg, geracao, tentativa: tentativa + 1);
          }
        });
      }
    } catch (_) {}
  }
  bool _preAqueceuProx = false;
  int _contagemAutoPlay = 0;
  bool _mostrarBotaoProx40 = false;
  int _voltarCliquesSaida = 0;
  Timer? _autoPlayTimer;
  int _introInicio = 5;
  int _introFim = 0;
  final Set<String> _fontesTentadas = {};
  bool _tentouSemTs = false;
  bool _tentouRelayVpsContingencia = false; // [BLINDADO - RELAY VPS CONTINGENCIA]
  String? _osdTexto;
  IconData? _osdIcone;
  Timer? _osdTimer;
  String _epgAgora = '';
  String _epgProximo = '';
  String _epgSinopse = '';

  bool get _isCanalTv {
    if (widget.obra.isSerie || widget.listaEpisodios.length > 1) return false;
    final c = widget.obra.categoria.toLowerCase();
    if (c.contains('filme') || c.contains('serie') || c.contains('série') || c.contains('anime') || c.contains('novela') || c.contains('apple tv')) return false;
    final u = _fonteAtual.urlStream.toLowerCase();
    return c.contains('tv') || c.contains('canal') || c.contains('live') || c.contains('esporte') || c.contains('sport') || u.contains('/live/') || u.endsWith('.ts') || u.endsWith('/ts');
  }
  DateTime _ultVoltarPlayer = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime _ultSeek = DateTime.fromMillisecondsSinceEpoch(0);
  int _ultDir = 0;
  bool _modalAberto = false;
  DateTime? _ignorarErroSubAte;

  final FocusNode _fnRoot = FocusNode(debugLabel: 'player_root');
  final FocusNode _fnVoltar = FocusNode(debugLabel: 'btn_voltar');
  final FocusNode _fnRewind = FocusNode(debugLabel: 'btn_rewind');
  final FocusNode _fnPlayPause = FocusNode(debugLabel: 'btn_play_pause');
  final FocusNode _fnForward = FocusNode(debugLabel: 'btn_forward');
  final FocusNode _fnSlider = FocusNode(debugLabel: 'timeline_slider');
  final FocusNode _fnSliderDummy = FocusNode(canRequestFocus: false, skipTraversal: true);
  final FocusNode _fnProxEp = FocusNode(debugLabel: 'btn_prox_ep');
  final FocusNode _fnEpisodios = FocusNode(debugLabel: 'btn_episodios');
  final FocusNode _fnFontes = FocusNode(debugLabel: 'btn_fontes');
  final FocusNode _fnLegendas = FocusNode(debugLabel: 'btn_legendas');
  final FocusNode _fnTorrent = FocusNode(debugLabel: 'btn_torrent');
  FonteMidia? get _fonteTorrentManual {
    final u = _fonteAtual.urlStream.trim().toLowerCase();
    if (u.startsWith('magnet:') || u.contains('.torrent')) return null;
    for (final f in widget.obra.fontes) {
      if (widget.obra.isSerie && _fonteAtual.episodio != null && (f.episodio != _fonteAtual.episodio || (f.temporada ?? 1) != (_fonteAtual.temporada ?? 1))) continue;
      final fu = f.urlStream.trim().toLowerCase();
      if (fu.startsWith('magnet:') || fu.contains('.torrent')) return f;
      final b = f.urlStreamBackup.trim();
      final bl = b.toLowerCase();
      if (bl.startsWith('magnet:') || bl.contains('.torrent')) {
        return FonteMidia(id: f.id, titulo: f.titulo, categoria: f.categoria, urlStream: b, urlStreamBackup: f.urlStream, formato: f.formato, resolucao: f.resolucao, tipoAudio: f.tipoAudio, idiomasAudio: f.idiomasAudio, headers: f.headers, temporada: f.temporada, episodio: f.episodio);
      }
    }
    return null;
  }
  final FocusNode _fnPularAbertura = FocusNode(debugLabel: 'btn_pular_abertura');
  final FocusNode _fnProxFloat = FocusNode(debugLabel: 'btn_prox_float');
  final FocusNode _fnCancelProxFloat = FocusNode(debugLabel: 'btn_cancel_prox_float');
  final FocusNode _fnAssistirInicio = FocusNode(debugLabel: 'btn_assistir_inicio');
  final FocusNode _fnRetry = FocusNode(debugLabel: 'btn_retry');

  @override
  void initState() {
    super.initState();
    _sessoesPlayerAtivas++;
    // [BLINDADO - AVISO EXPIRACAO PLAYER]
    UsuarioAcessoService.motivoNotifier.addListener(_aoMudarAcesso);
    MaxAssistantService.onControlePlayer = _executarControlePlayerMax;
    _obraAnteriorMax = MaxAssistantService.instance.obraEmVisualizacao;
    MaxAssistantService.instance.definirObraEmVisualizacao(widget.obra);
    MaxAssistantService.instance.definirContextoTela(tela: 'player');
    CinemaOrientation.emPlayer = true;
    try { WakelockPlus.enable(); } catch (_) {}
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      final asp = p.getInt('player_aspecto_v1');
      setState(() {
        _modoTvForcado = p.getBool('modo_tv_forcado');
        if (asp != null) _modoAspecto = asp.clamp(0, _nomesAspecto.length - 1);
      });
    });
    _fonteAtual = widget.fonteInicial;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    // [BLINDADO - PLAYER HARDWARE TURBO TV] Decodificacao hardware + perfil leve Ao Vivo vs VOD.
    final bool ehAoVivoInit = widget.obra.isTvAoVivo;
    _player = Player(
      configuration: PlayerConfiguration(
        bufferSize: ehAoVivoInit ? 8 * 1024 * 1024 : 12 * 1024 * 1024,
      ),
    );
    if (_player.platform is NativePlayer) {
      final np = _player.platform as NativePlayer;
      np.setProperty('hwdec', 'auto');
      np.setProperty('vd-lavc-fast', 'yes');
      np.setProperty('hr-seek', 'no'); // [BLINDADO - HR-SEEK NO PLAYER PRINCIPAL KEYFRAME SYNC]
      np.setProperty('framedrop', 'vo');
      np.setProperty('video-sync', 'audio');
      np.setProperty('demuxer-lavf-o', (ehAoVivoInit || _isCanalTv) ? 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=3,rw_timeout=15000000' : 'reconnect=1,reconnect_delay_max=3,rw_timeout=15000000');
      if (!ehAoVivoInit && !_isCanalTv) np.setProperty('demuxer-seekable-cache', 'yes');
      if (!ehAoVivoInit && !_isCanalTv) np.setProperty('force-seekable', 'yes');
      np.setProperty('network-timeout', '25');
      np.setProperty('cache', 'yes');
      np.setProperty('hls-bitrate', 'max');
      np.setProperty('cache-secs', ehAoVivoInit ? '4' : '30');
      np.setProperty('cache-pause-initial', 'yes');
      np.setProperty('cache-pause-wait', ehAoVivoInit ? '0.5' : '1.0');
      np.setProperty('demuxer-readahead-secs', ehAoVivoInit ? '3' : '25');
      np.setProperty('demuxer-max-bytes', ehAoVivoInit ? '8388608' : '33554432');
    }
    _videoCtrl = VideoController(
      _player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: true,
      ),
    );

    _subs.add(_player.stream.position.listen((p) {
      _posicao = p;
      if (p.inSeconds > 2) {
        _ultimaPosicaoBoa = p;
        _segundosTravado = 0;
      }
      if (!_arrastandoBarra) _posNotifier.value = p;
      final proxEp = _proximoEpisodio;
      if (proxEp != null && _duracao.inSeconds > 90 && _erroPlayer == null) {
        final faltam = _duracao.inSeconds - p.inSeconds;
        if (faltam <= 40 && faltam > 0 && !_mostrarBotaoProx40 && mounted) {
          setState(() => _mostrarBotaoProx40 = true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _mostrarBotaoProx40 && _erroPlayer == null) {
              _fnProxFloat.requestFocus();
            }
          });
        }
        if (faltam <= 35 && !_preAqueceuProx) {
          _preAqueceuProx = true;
          CdnStreamService.preAquecerMagnet(proxEp.urlStream);
        }
        if (faltam <= 15 && faltam > 0 && _contagemAutoPlay == 0 && _autoPlayTimer == null && mounted) {
          setState(() => _contagemAutoPlay = 10);
          _autoPlayTimer = Timer.periodic(const Duration(seconds: 1), (tm) {
            if (!mounted) { tm.cancel(); return; }
            if (_contagemAutoPlay <= 1) {
              tm.cancel();
              _autoPlayTimer = null;
              setState(() => _contagemAutoPlay = 0);
              _iniciarFonte(proxEp);
            } else {
              setState(() => _contagemAutoPlay--);
            }
          });
        }
      }
    }));

    _subs.add(_player.stream.duration.listen((d) {
      _duracao = d;
      _durNotifier.value = d;
      if (!_isCanalTv && d.inSeconds >= 60 && _urlFinalAberta.isNotEmpty && _spriteUrl.isEmpty) {
        unawaited(_carregarStoryboard(_urlFinalAberta, d.inSeconds, _geracaoPlayback));
      }
      if (!_isCanalTv && _ultimaPosicaoBoa.inSeconds > 5 && d > _ultimaPosicaoBoa + const Duration(seconds: 5)) {
        final alvo = _ultimaPosicaoBoa;
        _ultimaPosicaoBoa = Duration.zero;
        _player.seek(alvo);
        return;
      }
      if (!_isCanalTv && !_retomadaAplicada && d.inSeconds > 20) {
        // [BLINDADO - RETOMADA EXATA POSICAO SALVA]
        int alvoSeg = widget.posicaoInicialSegundos > 5 ? widget.posicaoInicialSegundos : _alvoRetomadaPendenteSeg;
        if (alvoSeg <= 5 && widget.progressoInicial > 0.015 && widget.progressoInicial < 0.96) {
          alvoSeg = (d.inSeconds * widget.progressoInicial).round();
        }
        if (alvoSeg > 5 && alvoSeg < (d.inSeconds - 10)) {
          _retomadaAplicada = true;
          _alvoRetomadaPendenteSeg = alvoSeg;
          final alvo = Duration(seconds: alvoSeg);
          _player.seek(alvo);
          Future.delayed(const Duration(milliseconds: 900), () {
            if (mounted && _alvoRetomadaPendenteSeg > 5 && _posicao.inSeconds < (_alvoRetomadaPendenteSeg - 8)) {
              _player.seek(Duration(seconds: _alvoRetomadaPendenteSeg));
            }
          });
          if (mounted) {
            setState(() => _mostrarBotaoInicio = true);
            _mostrarOsd(Icons.history, 'Retomado de ${_formatarTempo(alvo)}');
            Future.delayed(const Duration(seconds: 8), () {
              if (mounted) { final tf = _fnAssistirInicio.hasFocus; setState(() => _mostrarBotaoInicio = false); if (tf && _controlesVisiveis) _fnPlayPause.requestFocus(); }
            });
          }
        }
      }
    }));

    _subs.add(_player.stream.playing.listen((pl) {
      if (mounted) {
        final iniciouAgora = pl && _carregandoStream;
        setState(() {
          _tocando = pl;
          if (pl) {
            _erroPlayer = null;
            _carregandoStream = false;
          }
        });
        if (iniciouAgora) {
          _mostrarControlesEFocarPlay();
        }
      }
    }));

    _subs.add(_player.stream.buffering.listen((b) {
      if (mounted && !b) setState(() => _carregandoStream = false);
    }));

    _subs.add(_player.stream.completed.listen((done) {
      if (!done || !mounted || _isCanalTv || _erroPlayer != null || _carregandoStream) return;
      final proxEp = _proximoEpisodio;
      if (proxEp != null && _posicao.inSeconds > 15) {
        _autoPlayTimer?.cancel();
        _autoPlayTimer = null;
        setState(() { _contagemAutoPlay = 0; _mostrarBotaoProx40 = false; });
        _iniciarFonte(proxEp);
      }
    }));

    _subs.add(_player.stream.error.listen((err) async {
      if (!mounted || _tratandoErroPlayer) return;
      _tratandoErroPlayer = true;
      try {
      final errLow = err.toLowerCase();
      if (errLow.contains('vtt_proxy') || errLow.contains('strem.io') || errLow.contains('subencoding') || errLow.contains('opensubtitles') || errLow.contains('.srt') || errLow.contains('.vtt')) {
        if (mounted) _mostrarOsd(Icons.subtitles_off, 'Legenda indisponível (tente outra)');
        return;
      }
      final emJanelaSub = _ignorarErroSubAte != null && DateTime.now().isBefore(_ignorarErroSubAte!);
      if (errLow.contains('could not open codec') || errLow.contains('subtitle') || errLow.contains('external file') || errLow.contains('sub-add') || errLow.contains('legenda') || errLow.contains('.vtt') || errLow.contains('.srt') || errLow.contains('.ass') || (emJanelaSub && _tocando)) {
        if (emJanelaSub && mounted) _mostrarOsd(Icons.subtitles_off, 'Legenda indisponível');
        return;
      }
      final ger = _geracaoPlayback;
      if (_posicao.inSeconds > 2) _ultimaPosicaoBoa = _posicao;

      if (_viaAtual == 'cdn' && !_forcandoP2pNaSessao) {
        CdnStreamService.invalidarCache(_fonteAtual.urlStream);
        _forcandoP2pNaSessao = true;
        if (mounted) setState(() { _carregandoStream = true; _statusCarregamento = 'CDN indisponível, alternando para P2P...'; });
        if (ger == _geracaoPlayback) await _abrirMidia(_fonteAtual.urlStream, geracao: ger);
        return;
      }

      if (_retryAutoCount < 1 && (_fonteAtual.urlStream.toLowerCase().startsWith('magnet:') || _fonteAtual.urlStream.toLowerCase().endsWith('.torrent'))) {
        _retryAutoCount++;
        CdnStreamService.invalidarCache(_fonteAtual.urlStream);
        await Future.delayed(const Duration(milliseconds: 900));
        if (mounted && ger == _geracaoPlayback) await _abrirMidia(_fonteAtual.urlStream, geracao: ger);
        return;
      }

      // [BLINDADO - FALLBACK PLAY SEM SUFIXO TS] Se /play/.../ts der 404/erro, tenta sem /ts (302 -> stream ao vivo).
      if (!_tentouSemTs && _urlFinalAberta.toLowerCase().contains('/play/') && _urlFinalAberta.toLowerCase().endsWith('/ts')) {
        _tentouSemTs = true;
        final urlSemTs = _urlFinalAberta.substring(0, _urlFinalAberta.length - 3);
        if (mounted) setState(() { _carregandoStream = true; _statusCarregamento = 'Ajustando rota do canal ao vivo...'; });
        if (ger == _geracaoPlayback) await _abrirMidia(urlSemTs, geracao: ger);
        return;
      }
      // [BLINDADO - FALLBACK DIRETO SEM RELAY] Se VPS Relay falhar no canal TV, tenta stream direto antes de desistir.
      if (_isCanalTv && !_tentouDiretoSemRelay && _urlFinalAberta.isNotEmpty && podeFallbackDiretoSemRelay(_urlFinalAberta)) {
        _tentouDiretoSemRelay = true;
        if (mounted) setState(() { _carregandoStream = true; _statusCarregamento = 'Alternando para transmissão direta...'; });
        if (ger == _geracaoPlayback) await _abrirMidia(_urlFinalAberta, geracao: ger);
        return;
      }
      // [BLINDADO - FAILOVER UNICO] Evita chamada duplicada de failover em canais de TV.
      final trocou = await _tentarProximaFonteOuBackup(err, geracao: ger);
      if (!trocou && mounted && ger == _geracaoPlayback) {
        setState(() {
          _carregandoStream = false;
          _erroPlayer = 'Falha ao reproduzir stream: $err';
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fnRetry.requestFocus();
        });
      }
      } finally {
        _tratandoErroPlayer = false;
      }
    }));

    // [BLINDADO - PREFERENCIAS LEGENDA E SCRUB RAPIDO] Carrega tamanho, cor e ativacao fixas da legenda.
    SharedPreferences.getInstance().then((sp) {
      if (!mounted) return;
      final pp = MaxMemoryService.instance.legendaPrefsAtual;
      final tam = (pp['tamanho'] as num?)?.toDouble() ?? sp.getDouble('legenda_tamanho_v1');
      final cor = (pp['cor'] as num?)?.toInt() ?? sp.getInt('legenda_cor_v1');
      final atv = pp['ativa'] is bool ? pp['ativa'] as bool : sp.getBool('legenda_ativa_v1');
      final modo = pp['modo']?.toString() ?? sp.getString('legenda_modo_v1');
      final idioma = pp['idioma']?.toString() ?? sp.getString('legenda_idioma_v1');
      final label = pp['label']?.toString() ?? sp.getString('legenda_label_v1');
      final forced = pp['forced'] is bool ? pp['forced'] as bool : sp.getBool('legenda_forced_v1');
      if (tam != null || cor != null || atv != null || modo != null || idioma != null || label != null || forced != null) {
        setState(() {
          if (tam != null) _tamanhoLegenda = tam.clamp(18.0, 55.0);
          if (cor != null) _corLegenda = Color(cor);
          if (atv != null) _legendaAtiva = atv;
          if (modo != null) _legendaModoPref = modo;
          if (idioma != null) _legendaIdiomaPref = idioma;
          if (label != null) _legendaLabelPref = label;
          if (forced != null) _legendaForcedPref = forced;
        });
      }
    });
    if (widget.posicaoInicialSegundos > 0 || widget.progressoInicial > 0.0) {
      SharedPreferences.getInstance().then((sp) {
        final seg = (widget.obra.isSerie ? sp.getInt('prog_seg_${widget.obra.chaveGrupo}_S${_fonteAtual.temporada ?? 1}E${_fonteAtual.episodio ?? 0}') : null) ?? sp.getInt('prog_seg_${widget.obra.chaveGrupo}_${_fonteAtual.id}') ?? (widget.obra.isSerie ? 0 : (sp.getInt('prog_seg_${widget.obra.chaveGrupo}') ?? 0));
        if (seg > 5) _alvoRetomadaPendenteSeg = seg;
      });
    }
    _iniciarFonte(_fonteAtual);
    _reiniciarTimerControles();
    _saveProgressTimer = Timer.periodic(const Duration(seconds: 12), (_) => _salvarProgressoAtual());

    _watchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_operacaoWatchdogEmAndamento) return;
      _operacaoWatchdogEmAndamento = true;
      try {
        if (!mounted || _carregandoStream || _erroPlayer != null || !_tocando || _arrastandoBarra) return;
        // [BLINDADO - RESERVA MAGNET QUALIDADE BAIXA OU AUSENTE]
        if (_player.state.buffering) {
          _segundosTravado += 2;
          final limiteBuffering = _isCanalTv ? 12 : 18;
          if (_segundosTravado >= limiteBuffering && _recuperacoesSessao < 2) {
            _segundosTravado = 0;
            _recuperacoesSessao++;
            final ger = _geracaoPlayback;
            if (_posicao.inSeconds > 2) _ultimaPosicaoBoa = _posicao;
            if (_viaAtual == 'cdn') {
              CdnStreamService.invalidarCache(_fonteAtual.urlStream);
              _forcandoP2pNaSessao = true;
              _mostrarOsd(Icons.swap_horiz, 'Oscilação na CDN, alternando para P2P...');
              await _abrirMidia(_fonteAtual.urlStream, geracao: ger);
            } else {
              if (_isCanalTv && !_tentouDiretoSemRelay && _urlFinalAberta.isNotEmpty && podeFallbackDiretoSemRelay(_urlFinalAberta)) {
                _tentouDiretoSemRelay = true;
                _mostrarOsd(Icons.swap_horiz, 'Relay oscilando, abrindo link direto...');
                await _abrirMidia(_urlFinalAberta, geracao: ger);
              } else {
                if (!_isCanalTv) _mostrarOsd(Icons.swap_horiz, 'Buscando fonte mais rápida...');
                await _tentarProximaFonteOuBackup('Buffering prolongado (>${limiteBuffering}s)', geracao: ger);
              }
            }
          }
        } else {
          _segundosTravado = 0;
        }
      } finally {
        _operacaoWatchdogEmAndamento = false;
      }
    });
  }
  Future<void> _carregarEpgCanal() async {
    if (!mounted) return;
    setState(() {
      _epgAgora = widget.obra.sinopse.startsWith('Ao vivo agora:')
          ? widget.obra.sinopse.replaceFirst('Ao vivo agora:', '').trim()
          : '';
      _epgProximo = '';
      _epgSinopse = '';
    });
    if (!_isCanalTv) return;
    final rawUrl = _fonteAtual.urlStream.trim();
    if (!rawUrl.startsWith('http')) return;
    try {
      final r = await http
          .post(
            Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/epg/short'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'url': rawUrl}),
          )
          .timeout(const Duration(seconds: 6));
      if (r.statusCode == 200) {
        final dec = jsonDecode(utf8.decode(r.bodyBytes));
        if (dec is Map && dec['ok'] == true) {
          final ag = (dec['agora'] ?? '').toString().trim();
          final pr = (dec['proximo'] ?? '').toString().trim();
          var sin = (dec['sinopse'] ?? '').toString().trim();
          // [BLINDADO - SEM CHAVE TMDB LITERAL] Nunca expoe chave TMDB fixa no codigo.
          if (sin.isEmpty && ag.length >= 3) {
            final q = Uri.encodeQueryComponent(ag.split('-').first.trim());
            for (final tipo in const ['movie', 'tv']) {
              try {
                final tmdbR = await http
                    .get(Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/tmdb/search/$tipo?language=pt-BR&query=$q'))
                    .timeout(const Duration(seconds: 5));
                if (tmdbR.statusCode == 200) {
                  final td = jsonDecode(utf8.decode(tmdbR.bodyBytes));
                  if (td is Map && td['results'] is List && (td['results'] as List).isNotEmpty) {
                    sin = ((td['results'] as List).first['overview'] ?? '').toString().trim();
                    if (sin.isNotEmpty) break;
                  }
                }
              } catch (_) {}
            }
          }
          if (mounted) {
            setState(() {
              if (ag.isNotEmpty) _epgAgora = ag;
              if (pr.isNotEmpty) _epgProximo = pr;
              if (sin.isNotEmpty) _epgSinopse = sin;
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _carregarIntroEpisodio() async {
    if (!widget.obra.isSerie) return;
    final t = _fonteAtual.temporada ?? 1;
    final e = _fonteAtual.episodio ?? 1;
    final chave = '${widget.obra.tmdbId ?? widget.obra.chaveGrupo}_s${t}_e$e';
    if (mounted) {
      setState(() {
        _introInicio = 5;
        _introFim = widget.obra.aberturaSegundos > 0 ? (5 + widget.obra.aberturaSegundos) : 0;
      });
    }
    try {
      final uri = Uri.parse('${SupabaseService.vpsDbUrl}/kv/episodio_intros?chave_ep=${Uri.encodeComponent(chave)}');
      final r = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 4));
      if (r.statusCode == 200) {
        final rows = jsonDecode(utf8.decode(r.bodyBytes)) as List;
        if (rows.isNotEmpty && rows.first is Map && mounted) {
          setState(() {
            _introInicio = (rows.first['inicio_seg'] as num?)?.toInt() ?? 5;
            _introFim = (rows.first['fim_seg'] as num?)?.toInt() ?? _introFim;
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _salvarIntroNuvem(int ini, int fim, String origem) async {
    if (!widget.obra.isSerie || fim <= ini + 15) return;
    final t = _fonteAtual.temporada ?? 1;
    final e = _fonteAtual.episodio ?? 1;
    final chave = '${widget.obra.tmdbId ?? widget.obra.chaveGrupo}_s${t}_e$e';
    try {
      await http.post(
        Uri.parse('${SupabaseService.vpsDbUrl}/kv/episodio_intros'),
        headers: SupabaseService.vpsHeaders,
        body: jsonEncode({'id': chave, 'chave_ep': chave, 'tmdb_id': widget.obra.tmdbId, 'temporada': t, 'episodio': e, 'inicio_seg': ini, 'fim_seg': fim, 'origem': origem}),
      ).timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  Future<void> _iniciarFonte(FonteMidia fonte, {bool limparHistoricoTentativas = true}) async {
    final ger = ++_geracaoPlayback;
    _seekDebounceTimer?.cancel();
    _atrasoLegenda = 0.0;
    _spriteUrl = '';
    _spriteUrlSolicitada = '';
    if (_player.platform is NativePlayer) {
      try { (_player.platform as NativePlayer).setProperty('sub-delay', '0.0'); } catch (_) {}
    }
    if (widget.obra.isTvAoVivo) {
      _velocidade = 1.0;
      try { _player.setRate(1.0); } catch (_) {}
    }
    if (limparHistoricoTentativas) {
      _fontesTentadas.clear();
      _ultimaPosicaoBoa = Duration.zero;
      _recuperacoesSessao = 0;
    }
    if (_fonteAtual.urlStream.toLowerCase().startsWith('magnet:?') &&
        _fonteAtual.urlStream != fonte.urlStream) {
      TorrServerService.removerTorrent(_fonteAtual.urlStream);
    }
    _fontesTentadas.add(fonte.id);
    _retryAutoCount = 0;
    _tratandoErroPlayer = false;
    _forcandoP2pNaSessao = false;
    _tentouDiretoSemRelay = false;
    _tentouSemTs = false; // [BLINDADO - RESET FALLBACK RELAY]
    _tentouRelayVpsContingencia = false;
    _viaAtual = '';
    _segundosTravado = 0;
    try { await _player.stop(); } catch (_) {}
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted || ger != _geracaoPlayback) return;
    setState(() {
      final trocouFonte = fonte.id != _fonteAtual.id;
      _fonteAtual = fonte;
      _tentouBackup = false;
      _carregandoStream = true;
      _erroPlayer = null;
      _osdTexto = null;
      _preAqueceuProx = false;
      _contagemAutoPlay = 0;
      _mostrarBotaoProx40 = false;
      if (trocouFonte) {
        _posicao = Duration.zero; _posNotifier.value = Duration.zero;
        _duracao = Duration.zero; _durNotifier.value = Duration.zero;
      }
      if (fonte.id != widget.fonteInicial.id) {
        _retomadaAplicada = true;
        _alvoRetomadaPendenteSeg = 0;
        _mostrarBotaoInicio = false;
      }
    });
    _relayTimeoutTimer?.cancel();
    _relayTimeoutTimer = null;
    _autoPlayTimer?.cancel();
    _autoPlayTimer = null;
    SupabaseService.registrarVisualizacao(fonte.id);
    _carregarIntroEpisodio();
    _carregarEpgCanal();
    await _abrirMidia(fonte.urlStream, geracao: ger);
    if (!_isCanalTv && ger == _geracaoPlayback) {
      if ((_velocidade - 1.0).abs() > 0.01) {
        try { _player.setRate(_velocidade); } catch (_) {}
      }
      unawaited(_aplicarPreferenciaLegendaAuto(ger));
    }
  }

  Future<bool> _tentarProximaFonteOuBackup(String motivoFalha, {int? geracao}) async {
    final ger = geracao ?? _geracaoPlayback;
    if (ger != _geracaoPlayback) return true;
    final _ehFonteMag = _fonteAtual.urlStream.toLowerCase().startsWith('magnet:') || _fonteAtual.urlStream.toLowerCase().endsWith('.torrent');
    if (!_tentouBackup && _fonteAtual.urlStreamBackup.isNotEmpty) {
      final _bLow = _fonteAtual.urlStreamBackup.toLowerCase();
      if (!_ehFonteMag || _bLow.startsWith('magnet:') || _bLow.endsWith('.torrent')) {
        _tentouBackup = true;
        _forcandoP2pNaSessao = false;
        if (mounted) setState(() { _carregandoStream = true; _erroPlayer = null; _statusCarregamento = 'Tentando link alternativo...'; });
        await _abrirMidia(_fonteAtual.urlStreamBackup, geracao: ger);
        return true;
      }
    }
    if (_isCanalTv && !_tentouRelayVpsContingencia && _urlFinalAberta.startsWith('http') && !_urlFinalAberta.contains('vps-e2db130e.vps.ovh.ca/vps-db/relay_tv')) {
      _tentouRelayVpsContingencia = true;
      if (mounted) setState(() { _carregandoStream = true; _erroPlayer = null; _statusCarregamento = 'Resgatando canal via VPS...'; });
      await _abrirMidia('https://vps-e2db130e.vps.ovh.ca/vps-db/relay_tv?url=${Uri.encodeComponent(_urlFinalAberta)}', geracao: ger);
      return true;
    }
    var alternativas = widget.obra.fontes.where((f) {
      if (_fontesTentadas.contains(f.id)) return false;
      if (_fonteAtual.episodio != null) return f.temporada == _fonteAtual.temporada && f.episodio == _fonteAtual.episodio;
      return true;
    }).toList();
    if (_isCanalTv && alternativas.length > 1) {
      try {
        final rOrd = await http.post(
          Uri.parse('https://vps-e2db130e.vps.ovh.ca/vps-db/ordenar_fontes'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'urls': alternativas.take(12).map((f) => f.urlStream).toList()}),
        ).timeout(const Duration(milliseconds: 2200));
        if (rOrd.statusCode == 200) {
          final dec = jsonDecode(rOrd.body);
          final res = (dec is Map ? dec['resultados'] : null) as List? ?? [];
          final rank = <String, int>{};
          for (var i = 0; i < res.length; i++) {
            final u = (res[i] is Map ? res[i]['url'] : '').toString();
            if (u.isNotEmpty) rank[u] = i;
          }
          alternativas.sort((x, y) => (rank[x.urlStream] ?? 999).compareTo(rank[y.urlStream] ?? 999));
        }
      } catch (_) {}
    }
    if (alternativas.isNotEmpty) {
      await _iniciarFonte(alternativas.first, limparHistoricoTentativas: false);
      return true;
    }
    final _urlSegura = sanitizarUrlSegura(_fonteAtual.urlStream);
    SupabaseService.reportarLinkQuebrado(
      fonteId: _fonteAtual.id,
      urlStream: _urlSegura,
      titulo: widget.obra.titulo,
      erro: sanitizarUrlSegura(motivoFalha),
    );
    CatalogAuditService.instance.reportarProblemaParaScrape(
      titulo: widget.obra.titulo,
      categoria: 'link-sem-peers',
      detalhes: 'Falha em todas as fontes de ${widget.obra.titulo} (${_fonteAtual.etiquetaEpisodio}): ${sanitizarUrlSegura(motivoFalha)}',
    );
    return false;
  }

  Future<void> _abrirMidia(String url, {int? geracao}) async {
    final ger = geracao ?? _geracaoPlayback;
    try {
      String urlFinal = url.trim();
      if (!SupabaseService.ehLinkValido(urlFinal)) {
        const motivo = 'Link inválido no catálogo';
        final trocou = await _tentarProximaFonteOuBackup(motivo, geracao: ger);
        if (!trocou && mounted && ger == _geracaoPlayback) {
          setState(() {
            _carregandoStream = false;
            _erroPlayer = '$motivo\nReportamos automaticamente para correção no catálogo.';
          });
        }
        return;
      }
      final lower = urlFinal.toLowerCase();
      if (lower.startsWith('magnet:?xt=urn:btih:') || lower.endsWith('.torrent')) {
        CdnResolucaoInfo? cdnInfo;
        if (lower.startsWith('magnet:?xt=urn:btih:') && !_forcandoP2pNaSessao) {
          if (mounted) setState(() { _statusCarregamento = 'Conectando à Gcore CDN...'; _progressoCarregamento = null; });
          cdnInfo = await CdnStreamService.resolverMagnet(urlFinal);
        }
        if (!mounted || ger != _geracaoPlayback) return;

        if (cdnInfo != null && cdnInfo.url.isNotEmpty) {
          _viaAtual = 'cdn';
          if (mounted) setState(() { _statusCarregamento = 'Iniciando via Gcore CDN (${cdnInfo!.latenciaMs}ms)...'; _progressoCarregamento = 0.95; });
          urlFinal = cdnInfo.url;
        } else {
          // Prioriza M3U/HTTP alternativo antes de P2P local (P2P falha/trava muito em TV Box)
          final altHttp = widget.obra.fontes.where((f) {
            if (_fontesTentadas.contains(f.id)) return false;
            final fu = f.urlStream.trim().toLowerCase();
            if (fu.isEmpty || fu.startsWith('magnet:') || fu.endsWith('.torrent')) return false;
            if (_fonteAtual.episodio != null && (f.temporada != _fonteAtual.temporada || f.episodio != _fonteAtual.episodio)) return false;
            return true;
          }).toList();
          if (altHttp.isNotEmpty && !_forcandoP2pNaSessao) {
            if (mounted) setState(() { _carregandoStream = true; _statusCarregamento = 'CDN indisponível, abrindo fonte M3U direta...'; });
            await _iniciarFonte(altHttp.first, limparHistoricoTentativas: false);
            return;
          }
          _viaAtual = 'p2p';
          final swP2p = Stopwatch()..start();
          final info = await TorrServerService.prepararMagnet(
            urlFinal,
            onStatus: (st) { if (mounted && ger == _geracaoPlayback) setState(() => _statusCarregamento = st); },
            onProgress: (pr) { if (mounted && ger == _geracaoPlayback) setState(() => _progressoCarregamento = pr); },
            cancelado: () => !mounted || ger != _geracaoPlayback,
          );
          swP2p.stop();
          if (!mounted || ger != _geracaoPlayback) return;
          if (info == null) {
            final motivo = TorrServerService.ultimoErro.isNotEmpty ? TorrServerService.ultimoErro : 'Não foi possível carregar o stream no momento.';
            final trocou = await _tentarProximaFonteOuBackup(motivo, geracao: ger);
            if (!trocou && mounted && ger == _geracaoPlayback) {
              setState(() {
                _carregandoStream = false;
                _erroPlayer = '$motivo\nReportamos automaticamente para atualização no catálogo.';
              });
            }
            return;
          }
          if (mounted) {
            setState(() {
              _statusCarregamento = 'P2P pronto (${info.totalSeeds} seeds • ${info.activePeers} peers)';
              _progressoCarregamento = 1.0;
            });
          }
          CdnStreamService.ultimoDiagnostico = 'Origem: P2P Local (TorrServer) | ${swP2p.elapsedMilliseconds}ms';
          urlFinal = info.playUrl;
        }
      } else {
        _viaAtual = 'direto';
      }

      if (!mounted || ger != _geracaoPlayback) return;
      final headers = Map<String, String>.from(_fonteAtual.headers);
      if (!headers.containsKey('User-Agent') && !urlFinal.startsWith('http://127.0.0.1')) {
        final lowU = urlFinal.toLowerCase();
        // [BLINDADO - IPTV TS DIRETO VLC UA]
        headers['User-Agent'] = (lowU.contains('.ts') || lowU.endsWith('/ts') || lowU.contains('/play/') || lowU.contains('.m3u8') || lowU.contains('/live/') || lowU.contains('/movie/') || lowU.contains('/series/')) ? 'VLC/3.0.18 LibVLC/3.0.18' : 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36';
        headers.putIfAbsent('Accept', () => '*/*');
      }
      if (!mounted || ger != _geracaoPlayback) return;
      _urlFinalAberta = urlFinal;
      // [BLINDADO - RELAY TV AO VIVO] Passa forcarAoVivo para canais de TV tambem usarem VPS Relay em .m3u8.
      // [BLINDADO - RELAY COM FALLBACK] Usa VPS Relay primeiro e abre direto se _tentouDiretoSemRelay for true.
      final ehListaUsr = _fonteAtual.id.startsWith('usr_');
      final lowR = urlFinal.toLowerCase();
      final ehIptvExt = ehListaUsr || lowR.contains('/play/') || lowR.endsWith('/ts') || lowR.endsWith('.ts') || lowR.contains('/live/');
      final urlTocar = (_tentouDiretoSemRelay || ehIptvExt) ? urlFinal : _converterParaRelay(urlFinal, forcarAoVivo: _isCanalTv);
      _relayTimeoutTimer?.cancel();
      if (_isCanalTv && !_tentouDiretoSemRelay && urlTocar != urlFinal && podeFallbackDiretoSemRelay(urlFinal)) {
        _relayTimeoutTimer = Timer(const Duration(seconds: 7), () async {
          if (!mounted || ger != _geracaoPlayback || _tentouDiretoSemRelay) return;
          if (_carregandoStream && !_tocando) {
            _tentouDiretoSemRelay = true;
            if (mounted) setState(() => _statusCarregamento = 'Relay sem resposta, abrindo link direto...');
            try { await _player.stop(); } catch (_) {}
            if (mounted && ger == _geracaoPlayback) {
              await _abrirMidia(urlFinal, geracao: ger);
            }
          }
        });
      }
      await _player.open(Media(urlTocar, httpHeaders: headers), play: true);
    } catch (e) {
      if (mounted && ger == _geracaoPlayback) {
        final trocou = await _tentarProximaFonteOuBackup(e.toString(), geracao: ger);
        if (!trocou && mounted && ger == _geracaoPlayback) {
          setState(() {
            _carregandoStream = false;
            _erroPlayer = e.toString();
          });
        }
      }
    }
  }

  Future<void> _salvarProgressoAtual() async {
    if (_isCanalTv || _posicao.inSeconds < 5) return;
    final durEf = _duracao.inSeconds > _posicao.inSeconds ? _duracao.inSeconds : (_posicao.inSeconds + 60);
    final pct = _posicao.inSeconds / durEf;
    try {
      final sp = await SharedPreferences.getInstance();
      if (!widget.obra.isSerie) await sp.setInt('prog_seg_${widget.obra.chaveGrupo}', _posicao.inSeconds);
      await sp.setInt('prog_seg_${widget.obra.chaveGrupo}_${_fonteAtual.id}', _posicao.inSeconds);
      if (widget.obra.isSerie && (_fonteAtual.episodio ?? 0) > 0) {
        await sp.setInt('prog_seg_${widget.obra.chaveGrupo}_S${_fonteAtual.temporada ?? 1}E${_fonteAtual.episodio}', _posicao.inSeconds);
      }
      if (_fonteAtual.etiquetaEpisodio.isNotEmpty) await sp.setInt('prog_seg_${widget.obra.chaveGrupo}_${_fonteAtual.etiquetaEpisodio}', _posicao.inSeconds);
    } catch (_) {}
    await SupabaseService.salvarProgressoAssistido(
      chaveGrupo: widget.obra.chaveGrupo,
      progresso: pct,
      etiquetaEp: _fonteAtual.etiquetaEpisodio,
      posicaoSegundos: _posicao.inSeconds,
      duracaoSegundos: durEf,
      fonteId: _fonteAtual.id,
    );
  }

  void _atualizarScrubPreview(Duration alvo, String urlStreamAtual) {
    _scrubHideTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _arrastandoBarra = true;
      _posicaoPreview = alvo;
    });
    _scrubHideTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _arrastandoBarra = false);
    });
    // [BLINDADO - PREVIEW CENAS REAIS NO SCRUB] [BLINDADO - PREVIEW LEVE SEM CONFLITO HWDEC] [BLINDADO - PREVIEW SCRUB 10MS] [BLINDADO - PREVIEW SCRUB SOB DEMANDA] bolha leve sem 2o libmpv/404
  }

  Future<void> _salvarPreferenciasLegenda() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setDouble('legenda_tamanho_v1', _tamanhoLegenda);
      await sp.setInt('legenda_cor_v1', _corLegenda.value);
      await sp.setBool('legenda_ativa_v1', _legendaAtiva);
      await sp.setString('legenda_modo_v1', _legendaModoPref);
      await sp.setString('legenda_idioma_v1', _legendaIdiomaPref);
      await sp.setString('legenda_label_v1', _legendaLabelPref);
      await sp.setBool('legenda_forced_v1', _legendaForcedPref);
      await MaxMemoryService.instance.salvarLegendaPrefsPerfil({
        'tamanho': _tamanhoLegenda,
        'cor': _corLegenda.value,
        'ativa': _legendaAtiva,
        'modo': _legendaModoPref,
        'idioma': _legendaIdiomaPref,
        'label': _legendaLabelPref,
        'forced': _legendaForcedPref,
      });
    } catch (_) {}
  }

  bool _idiomaCombinaSub(String pref, String cand) {
    final p = pref.toLowerCase().trim();
    final c = cand.toLowerCase().trim();
    if (p.isEmpty || c.isEmpty) return false;
    if (c == p || c.contains(p) || p.contains(c)) return true;
    final pPtBr = p.contains('br') || p.contains('brazil');
    final cPtBr = c.contains('br') || c.contains('brazil');
    final pPt = pPtBr || p.contains('por') || p.contains('portug');
    final cPt = cPtBr || c.contains('por') || c.contains('portug');
    if (pPtBr && cPtBr) return true;
    if (pPt && cPt && !pPtBr) return true;
    return false;
  }

  Future<void> _aplicarPreferenciaLegendaAuto(int geracao) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final atv = sp.getBool('legenda_ativa_v1') ?? _legendaAtiva;
      final modo = sp.getString('legenda_modo_v1') ?? _legendaModoPref;
      final idioma = sp.getString('legenda_idioma_v1') ?? _legendaIdiomaPref;
      final label = sp.getString('legenda_label_v1') ?? _legendaLabelPref;
      final forced = sp.getBool('legenda_forced_v1') ?? _legendaForcedPref;

      if (!atv || modo.isEmpty) return;

      await Future.delayed(const Duration(milliseconds: 1600));
      if (!mounted || geracao != _geracaoPlayback || _isCanalTv) return;

      if (modo == 'embutida') {
        final subs = _player.state.tracks.subtitle
            .where((t) => t.id != 'no' && t.id != 'auto')
            .toList();
        if (subs.isNotEmpty) {
          dynamic escolhida;
          for (final st in subs) {
            final txt = '${st.title ?? ""} ${st.language ?? ""}'.toLowerCase();
            final ehForced = txt.contains('forced');
            if (ehForced != forced) continue;
            if (label.isNotEmpty && txt.contains(label.toLowerCase())) {
              escolhida = st;
              break;
            }
          }
          if (escolhida == null && idioma.isNotEmpty) {
            for (final st in subs) {
              final txt = '${st.title ?? ""} ${st.language ?? ""}'.toLowerCase();
              final ehForced = txt.contains('forced');
              if (ehForced == forced && _idiomaCombinaSub(idioma, txt)) {
                escolhida = st;
                break;
              }
            }
          }
          if (escolhida == null && idioma.isNotEmpty) {
            for (final st in subs) {
              final txt = '${st.title ?? ""} ${st.language ?? ""}'.toLowerCase();
              if (_idiomaCombinaSub(idioma, txt)) {
                escolhida = st;
                break;
              }
            }
          }
          if (escolhida != null) {
            await _player.setSubtitleTrack(escolhida);
            if (mounted && geracao == _geracaoPlayback) {
              final nome = (escolhida.title ?? escolhida.language ?? 'Interna').toString();
              setState(() {
                _legendaAtiva = true;
                _legendaSelecionada = nome;
              });
              _mostrarOsd(Icons.subtitles, 'Legenda: $nome');
            }
            return;
          }
        }
      }

      // Preferencia externa ou fallback automatico quando embutida nao existir
      final lista = await SubtitleService.buscarMultiBancos(
        obra: widget.obra,
        fonte: _fonteAtual,
        tituloBusca: widget.obra.titulo,
      );
      if (!mounted || geracao != _geracaoPlayback || lista.isEmpty) return;

      dynamic melhor;
      if (idioma.isNotEmpty) {
        final prefLow = idioma.toLowerCase();
        for (final it in lista) {
          final itLow = it.idioma.toLowerCase();
          if (itLow == prefLow) {
            melhor = it;
            break;
          }
        }
        if (melhor == null) {
          for (final it in lista) {
            if (_idiomaCombinaSub(idioma, it.idioma)) {
              melhor = it;
              break;
            }
          }
        }
      }
      melhor ??= lista.first;

      _ignorarErroSubAte = DateTime.now().add(const Duration(seconds: 6));
      final proxyUrl = SubtitleService.montarUrlProxyVtt(melhor.url);
      await _player.setSubtitleTrack(
        SubtitleTrack.uri(proxyUrl, title: melhor.nome, language: melhor.idioma),
      );
      if (mounted && geracao == _geracaoPlayback) {
        setState(() {
          _legendaAtiva = true;
          _legendaSelecionada = melhor.nome;
        });
        _mostrarOsd(Icons.subtitles, 'Legenda: ${melhor.idioma}');
      }
    } catch (_) {}
  }

  void _processarVoltarUnificado() {
    if (_telaTravada) {
      setState(() => _telaTravada = false);
      _mostrarOsd(Icons.lock_open, 'Tela desbloqueada');
      _mostrarControlesEFocarPlay();
      return;
    }
    if (_controlesVisiveis || _arrastandoBarra) {
      _bloqueioSairAte = DateTime.now().add(const Duration(milliseconds: 400));
      _voltarCliquesSaida = 0;
      setState(() { _controlesVisiveis = false; _arrastandoBarra = false; _osdTexto = null; });
      _descartarPreviewPlayer();
      _fnRoot.requestFocus();
      return;
    }
    final ag = DateTime.now();
    if (ag.isBefore(_bloqueioSairAte)) return;
    if (ag.difference(_ultVoltarPlayer).inMilliseconds > 2500) {
      _voltarCliquesSaida = 1;
      _ultVoltarPlayer = ag;
      return;
    }
    _voltarCliquesSaida++;
    _ultVoltarPlayer = ag;
    if (_voltarCliquesSaida >= 2) {
      _voltarCliquesSaida = 0;
      _sairDoPlayer();
    }
  }

  Future<void> _sairDoPlayer() async {
    if (_saindoPlayer) return;
    _saindoPlayer = true;
    try {
      _descartarPreviewPlayer();
      await _salvarProgressoAtual().timeout(const Duration(milliseconds: 900));
    } catch (_) {} finally {
      if (mounted) Navigator.of(context).pop(true);
      _saindoPlayer = false;
    }
  }

  void _mostrarControlesEFocarPlay() {
    if (!mounted) return;
    final estavaOculto = !_controlesVisiveis;
    _reiniciarTimerControles();
    if (estavaOculto || _fnRoot.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controlesVisiveis && !_modalAberto) {
          _fnPlayPause.requestFocus();
        }
      });
    }
  }

  void _reiniciarTimerControles() {
    _hideTimer?.cancel();
    _scrubHideTimer?.cancel(); // [BLINDADO - DISPOSE SCRUB TIMER]
    if (!mounted) return;
    if (!_controlesVisiveis) {
      setState(() => _controlesVisiveis = true);
    }
    // [BLINDADO - PAUSE AUTO OCULTA 3S] Pausa oculta HUD apos 3s deixando frame limpo.
    final segs = _tocando ? 5 : 3;
    _hideTimer = Timer(Duration(seconds: segs), () {
      if (mounted && !_modalAberto && !_arrastandoBarra) {
        setState(() => _controlesVisiveis = false);
        _fnRoot.requestFocus();
      }
    });
  }

  FonteMidia? get _proximoEpisodio {
    if (widget.listaEpisodios.isEmpty) return null;
    var idx = widget.listaEpisodios.indexWhere((e) => e.id == _fonteAtual.id);
    if (idx < 0 && _fonteAtual.episodio != null) {
      final tAt = _fonteAtual.temporada ?? 1;
      idx = widget.listaEpisodios.indexWhere((e) => (e.temporada ?? 1) == tAt && e.episodio == _fonteAtual.episodio);
    }
    if (idx >= 0 && idx + 1 < widget.listaEpisodios.length) {
      final nextEp = widget.listaEpisodios[idx + 1];
      final uAt = _fonteAtual.urlStream;
      if (uAt.contains('#ep=')) {
        final baseMag = uAt.split('#').first;
        final frag = uAt.split('#ep=').last;
        final sufAlts = frag.contains('|') ? '|${frag.split('|').skip(1).join('|')}' : '';
        final tNx = nextEp.temporada ?? _fonteAtual.temporada ?? 1;
        final nNx = nextEp.episodio ?? (idx + 2);
        return FonteMidia(
          id: '${baseMag.hashCode}_S${tNx}E$nNx',
          titulo: '${widget.obra.titulo} T${tNx}E$nNx [Torrent]',
          categoria: nextEp.categoria,
          urlStream: '$baseMag#ep=S${tNx}E$nNx$sufAlts',
          urlStreamBackup: nextEp.urlStreamBackup,
          formato: nextEp.formato,
          resolucao: nextEp.resolucao,
          tipoAudio: nextEp.tipoAudio,
          idiomasAudio: nextEp.idiomasAudio,
          headers: nextEp.headers,
          temporada: tNx,
          episodio: nNx,
        );
      }
      return nextEp;
    }
    return null;
  }

  bool get _pularAberturaVisivel =>
      widget.obra.isSerie &&
      _erroPlayer == null &&
      _introFim > _introInicio + 10 &&
      _posicao.inSeconds >= _introInicio &&
      _posicao.inSeconds <= (_introFim - 3);

  void _pularAbertura() {
    final alvo = _introFim > _posicao.inSeconds
        ? Duration(seconds: _introFim)
        : (_posicao + Duration(seconds: widget.obra.aberturaSegundos));
    _player.seek(alvo);
    _salvarIntroNuvem(_introInicio, alvo.inSeconds, 'usuario_nuvem');
    _mostrarOsd(Icons.fast_forward, 'Abertura pulada');
    _reiniciarTimerControles();
  }

  String _formatarTempo(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }


  void _executarControlePlayerMax(String comando, dynamic valor) {
    if (!mounted) return;
    try {
      if (comando == 'pausar') {
        _player.pause();
      } else if (comando == 'continuar') {
        _player.play();
      } else if (comando == 'fechar') {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      } else if (comando == 'avancar' || comando == 'voltar') {
        final seg = valor is int ? valor : (int.tryParse('$valor') ?? 60);
        final delta = Duration(seconds: comando == 'avancar' ? seg : -seg);
        final atual = _posNotifier.value;
        final dur = _durNotifier.value;
        var alvo = atual + delta;
        if (alvo < Duration.zero) alvo = Duration.zero;
        if (dur > Duration.zero && alvo > dur) alvo = dur;
        _posicao = alvo;
        _posNotifier.value = alvo;
        _mpvSeekAbsoluto(alvo);
        _mostrarOsd(comando == 'avancar' ? Icons.forward_10 : Icons.replay_10, _formatarTempo(alvo));
      } else if (comando == 'ir_para') {
        final seg = valor is int ? valor : (int.tryParse('$valor') ?? 0);
        final dur = _durNotifier.value;
        var alvo = Duration(seconds: seg < 0 ? 0 : seg);
        if (dur > Duration.zero && alvo > dur) alvo = dur;
        _posicao = alvo;
        _posNotifier.value = alvo;
        _mpvSeekAbsoluto(alvo);
        _mostrarOsd(Icons.fast_forward, 'Indo para ${_formatarTempo(alvo)}');
      } else if (comando == 'proximo_ep') {
        final prox = _proximoEpisodio;
        if (prox != null) {
          _iniciarFonte(prox);
        }
      } else if (comando == 'ir_episodio') {
        final numEp = valor is int ? valor : (int.tryParse('$valor') ?? 0);
        if (numEp > 0) {
          final cand = widget.obra.fontes.where(
            (f) => f.temporada == _fonteAtual.temporada && f.episodio == numEp,
          ).toList();
          if (cand.isNotEmpty) {
            _iniciarFonte(cand.first);
          }
        }
      } else if (comando == 'legenda_on') {
        setState(() => _legendaAtiva = true);
      } else if (comando == 'legenda_off') {
        setState(() => _legendaAtiva = false);
      } else if (comando == 'legenda_maior') {
        setState(() => _tamanhoLegenda = (_tamanhoLegenda + 4).clamp(14.0, 55.0));
      } else if (comando == 'legenda_menor') {
        setState(() => _tamanhoLegenda = (_tamanhoLegenda - 4).clamp(14.0, 55.0));
      } else if (comando == 'legenda_idioma' && valor != null) {
        setState(() {
          _legendaAtiva = true;
          _legendaIdiomaPref = valor.toString();
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    CinemaOrientation.emPlayer = false;
    try { WakelockPlus.disable(); } catch (_) {}
    _salvarProgressoAtual();
    _geracaoPlayback++;
    _hideTimer?.cancel();
    _scrubHideTimer?.cancel();
    _osdTimer?.cancel();
    _watchdogTimer?.cancel();
    _seekDebounceTimer?.cancel();
    _relayTimeoutTimer?.cancel();
    _autoPlayTimer?.cancel();
    UsuarioAcessoService.motivoNotifier.removeListener(_aoMudarAcesso);
    MaxAssistantService.onControlePlayer = null;
    MaxAssistantService.instance.definirObraEmVisualizacao(_obraAnteriorMax);
    _saveProgressTimer?.cancel();
    for (final sub in _subs) { sub.cancel(); }
    _posNotifier.dispose();
    _durNotifier.dispose();
    for (final fn in [
      _fnRoot, _fnVoltar, _fnRewind, _fnPlayPause, _fnForward,
      _fnSlider, _fnSliderDummy, _fnProxEp, _fnEpisodios,
      _fnFontes, _fnLegendas, _fnImagem, _fnVelocidade, _fnAspecto, _fnTravar, _fnMaxPlayer, _fnTorrent, _fnPularAbertura, _fnProxFloat, _fnCancelProxFloat, _fnAssistirInicio, _fnRetry,
    ]) {
      fn.dispose();
    }
    _descartarPreviewPlayer();
    _player.dispose();
    _sessoesPlayerAtivas = (_sessoesPlayerAtivas - 1).clamp(0, 999);
    if (_sessoesPlayerAtivas == 0) {
      TorrServerService.encerrar();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (_modoTvForcado == true) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
    super.dispose();
  }
  List<FocusNode> get _botoesRodapeAtivos => [
        if (_proximoEpisodio != null) _fnProxEp,
        if (widget.listaEpisodios.isNotEmpty) _fnEpisodios,
        _fnFontes,
        if (_fonteTorrentManual != null) _fnTorrent,
        _fnLegendas,
        if (!_isCanalTv) _fnVelocidade,
        _fnAspecto,
        _fnImagem,
        _fnTravar,
        _fnMaxPlayer,
      ];

  void _zappingCanalTv(int delta) {
    final canais = SupabaseService.canaisTvEmMemoria;
    if (canais.length < 2) return;
    int idx = canais.indexWhere((c) => c.titulo == widget.obra.titulo);
    if (idx < 0) idx = 0;
    final prox = canais[(idx + delta + canais.length) % canais.length];
    _abrirCanalDoGuia(prox);
  }

  void _abrirCanalDoGuia(ObraAgrupada canal) {
    if (!mounted || canal.fontes.isEmpty) return;
    try { _player.stop(); } catch (_) {}
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => CinemaPlayerScreen(
          obra: canal,
          fonteInicial: canal.fontes.first,
        ),
      ),
    );
  }

  // [BLINDADO - BOTAO TRANSMITIR DLNA PLAYER] Transmissao direta DLNA para qualquer Smart TV na mesma rede Wi-Fi.
  Future<void> _abrirModalTransmitirTv() async {
    if (!mounted) return;
    setState(() => _modalAberto = true);
    String urlAtiva = _fonteAtual.urlStream.trim();
    try {
      if (_player.state.playlist.medias.isNotEmpty) {
        final uPlay = _player.state.playlist.medias.first.uri.trim();
        if (uPlay.startsWith('http')) urlAtiva = uPlay;
      }
    } catch (_) {}

    List<DlnaDispositivo> tvs = [];
    bool buscando = true;
    String statusMsg = 'Procurando Smart TVs na rede Wi-Fi...';

    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xF210141D),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          if (buscando && tvs.isEmpty && statusMsg.startsWith('Procurando')) {
            DlnaCastService.descobrirTvs().then((achadas) {
              if (!ctx.mounted) return;
              setModal(() {
                tvs = achadas;
                buscando = false;
                statusMsg = achadas.isEmpty
                    ? 'Nenhuma Smart TV DLNA encontrada neste Wi-Fi. Verifique se a TV esta ligada na mesma rede ou use o Smart View / Transmitir Tela do celular.'
                    : 'Toque na TV para transmitir direto em alta velocidade:';
              });
            });
          }
          final ativa = DlnaCastService.dispositivoAtivo;
          return Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.cast_connected, color: Color(0xFFF5B82E)),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('Transmitir para Smart TV (Sem App)', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, color: Colors.white70),
                      onPressed: () {
                        setModal(() {
                          buscando = true;
                          tvs = [];
                          statusMsg = 'Procurando Smart TVs na rede Wi-Fi...';
                        });
                      },
                    ),
                    IconButton(icon: const Icon(Icons.close, color: Colors.white70), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(statusMsg, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 12),
                if (buscando)
                  const Center(child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(color: Color(0xFFF5B82E)))),
                if (!buscando && tvs.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 210),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: tvs.length,
                      itemBuilder: (_, i) {
                        final tv = tvs[i];
                        final selecionada = ativa?.controlUrl == tv.controlUrl;
                        return ListTile(
                          dense: true,
                          leading: Icon(Icons.tv, color: selecionada ? const Color(0xFFF5B82E) : Colors.white70),
                          title: Text(tv.nome, style: TextStyle(color: selecionada ? const Color(0xFFF5B82E) : Colors.white, fontWeight: FontWeight.bold)),
                          subtitle: Text(tv.host, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                          trailing: const Icon(Icons.play_circle_fill, color: Color(0xFFF5B82E)),
                          onTap: () async {
                            if (!urlAtiva.startsWith('http')) {
                              setModal(() => statusMsg = 'Este link nao e HTTP direto. Use o Smart View / Transmitir Tela do celular.');
                              return;
                            }
                            setModal(() => statusMsg = 'Encerrando player local e enviando para ${tv.nome}...');
                            // [BLINDADO - STOP LOCAL ANTES DO DLNA] Libera conexao e decoder do celular antes da TV abrir.
                            try { await _player.stop(); } catch (_) {}
                            await Future.delayed(const Duration(milliseconds: 500));
                            final ok = await DlnaCastService.transmitirUrl(tv, urlAtiva, widget.obra.titulo);
                            if (ctx.mounted) {
                              setModal(() => statusMsg = ok
                                  ? 'Reproduzindo em ${tv.nome}! Voce pode controlar abaixo.'
                                  : 'A TV ${tv.nome} recusou este formato. Tente outra fonte ou Smart View do celular.');
                            }
                          },
                        );
                      },
                    ),
                  ),
                if (ativa != null) ...[
                  const Divider(color: Colors.white12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton.icon(icon: const Icon(Icons.play_arrow, color: Colors.white), label: const Text('Play', style: TextStyle(color: Colors.white)), onPressed: () => DlnaCastService.retomar(ativa)),
                      TextButton.icon(icon: const Icon(Icons.pause, color: Colors.white), label: const Text('Pausar', style: TextStyle(color: Colors.white)), onPressed: () => DlnaCastService.pausar(ativa)),
                      TextButton.icon(icon: const Icon(Icons.stop, color: Colors.redAccent), label: const Text('Parar TV', style: TextStyle(color: Colors.redAccent)), onPressed: () async {
                        await DlnaCastService.parar(ativa);
                        if (ctx.mounted) setModal(() => statusMsg = 'Transmissao encerrada.');
                      }),
                    ],
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
    if (mounted) setState(() => _modalAberto = false);
  }

  Future<void> _abrirMiniGuiaCanais() async {
    final canais = SupabaseService.canaisTvEmMemoria;
    if (canais.isEmpty || !mounted) return;
    setState(() => _modalAberto = true);
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xF010141D),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.62,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Row(
                children: [
                  const Icon(Icons.live_tv, color: Color(0xFFF5B82E)),
                  const SizedBox(width: 10),
                  Text('Mini-Guia ao Vivo (${canais.length} canais)', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(icon: const Icon(Icons.close, color: Colors.white70), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Expanded(
              child: ListView.builder(
                itemCount: canais.length,
                itemBuilder: (_, i) {
                  final c = canais[i];
                  final atual = c.titulo == widget.obra.titulo;
                  return ListTile(
                    autofocus: atual,
                    dense: true,
                    leading: Icon(atual ? Icons.play_arrow : Icons.tv, color: atual ? const Color(0xFFF5B82E) : Colors.white54),
                    title: Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: atual ? const Color(0xFFF5B82E) : Colors.white, fontWeight: atual ? FontWeight.bold : FontWeight.normal)),
                    onTap: () {
                      Navigator.pop(ctx);
                      if (!atual) _abrirCanalDoGuia(c);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() => _modalAberto = false);
  }

  KeyEventResult _tratarTeclaDpad(LogicalKeyboardKey k, {bool isRepeat = false}) {
    if (_modalAberto) return KeyEventResult.ignored;

    if (k == LogicalKeyboardKey.mediaPlayPause ||
        k == LogicalKeyboardKey.mediaPlay ||
        k == LogicalKeyboardKey.mediaPause) {
      _alternarPlayPause();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward) {
      _buscarRelativo(15);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind) {
      _buscarRelativo(-15);
      return KeyEventResult.handled;
    }
    // [BLINDADO - ZAPPING E MINI GUIA PLAYER] Troca rapida de canal (Canal +/-) e Mini-Guia ao vivo.
    if (widget.obra.isTvAoVivo && (k == LogicalKeyboardKey.channelUp || k == LogicalKeyboardKey.pageUp)) {
      _zappingCanalTv(1);
      return KeyEventResult.handled;
    }
    if (widget.obra.isTvAoVivo && (k == LogicalKeyboardKey.channelDown || k == LogicalKeyboardKey.pageDown)) {
      _zappingCanalTv(-1);
      return KeyEventResult.handled;
    }
    if (widget.obra.isTvAoVivo && (k == LogicalKeyboardKey.contextMenu || k == LogicalKeyboardKey.guide)) {
      _abrirMiniGuiaCanais();
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
      _processarVoltarUnificado();
      return KeyEventResult.handled;
    }

    if (_erroPlayer != null) {
      if (_isConfirmKey(k)) { _iniciarFonte(_fonteAtual); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    }
    if (_carregandoStream) {
      if (_isConfirmKey(k) || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) { _mostrarControlesEFocarPlay(); return KeyEventResult.handled; }
      return KeyEventResult.ignored;
    }

    if (!_controlesVisiveis) {
      if (_isConfirmKey(k)) {
        _alternarPlayPause();
        _mostrarControlesEFocarPlay();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight) {
        _buscarRelativo(10);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowLeft) {
        _buscarRelativo(-10);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
        _mostrarControlesEFocarPlay();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    _reiniciarTimerControles();

    // [BLINDADO - CONTROLE TV AUTO RECUPERACAO FOCO]
    final algumFoco = _fnVoltar.hasFocus || _fnRewind.hasFocus || _fnPlayPause.hasFocus || _fnForward.hasFocus || _fnSlider.hasFocus || _fnPularAbertura.hasFocus || _fnProxFloat.hasFocus || _fnCancelProxFloat.hasFocus || _fnAssistirInicio.hasFocus || _botoesRodapeAtivos.any((fn) => fn.hasFocus);
    if (_fnRoot.hasPrimaryFocus || !algumFoco) {
      _fnPlayPause.requestFocus();
      if (_isConfirmKey(k)) _alternarPlayPause();
      return KeyEventResult.handled;
    }

    final rodape = _botoesRodapeAtivos;

    if (_fnVoltar.hasFocus) {
      if (k == LogicalKeyboardKey.arrowDown) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) { _sairDoPlayer(); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    if (_fnRewind.hasFocus) {
      if (k == LogicalKeyboardKey.arrowRight) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowUp) { _fnVoltar.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) { _buscarRelativo(-10); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    // [BLINDADO - PLAYER CENTRO PLAY UNICO E SEEK IMEDIATO]
    if (_fnPlayPause.hasFocus) {
      if (k == LogicalKeyboardKey.arrowLeft) { _buscarRelativo(isRepeat ? -45 : -20); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowRight) { _buscarRelativo(isRepeat ? 45 : 20); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowUp) { _fnVoltar.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) { _alternarPlayPause(); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    if (_fnForward.hasFocus) {
      if (k == LogicalKeyboardKey.arrowLeft) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowRight && _pularAberturaVisivel) {
        _fnPularAbertura.requestFocus();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight && (_mostrarBotaoProx40 || _contagemAutoPlay > 0) && _proximoEpisodio != null) {
        _fnProxFloat.requestFocus();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp) { _fnVoltar.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) { _buscarRelativo(10); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    if (_fnPularAbertura.hasFocus) {
      if (k == LogicalKeyboardKey.arrowLeft) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowUp) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) { _pularAbertura(); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    if (_fnProxFloat.hasFocus) {
      if (k == LogicalKeyboardKey.arrowLeft) { _fnCancelProxFloat.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowUp) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k) && _proximoEpisodio != null) {
        _autoPlayTimer?.cancel(); _autoPlayTimer = null;
        setState(() => _contagemAutoPlay = 0);
        _iniciarFonte(_proximoEpisodio!);
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    if (_fnCancelProxFloat.hasFocus) {
      if (k == LogicalKeyboardKey.arrowRight) { _fnProxFloat.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) {
        _autoPlayTimer?.cancel(); _autoPlayTimer = null;
        setState(() => _contagemAutoPlay = 0);
        _fnPlayPause.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    if (_fnAssistirInicio.hasFocus) {
      if (k == LogicalKeyboardKey.arrowRight && _pularAberturaVisivel) {
        _fnPularAbertura.requestFocus();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp) { _fnPlayPause.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (_isConfirmKey(k)) {
        _player.seek(Duration.zero);
        setState(() => _mostrarBotaoInicio = false);
        _mostrarOsd(Icons.replay, 'Reiniciado do início');
        _fnPlayPause.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    if (_fnSlider.hasFocus) {
      if (k == LogicalKeyboardKey.arrowUp) { if ((_mostrarBotaoProx40 || _contagemAutoPlay > 0) && _proximoEpisodio != null) { _fnProxFloat.requestFocus(); } else { _fnPlayPause.requestFocus(); } return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowDown) {
        if (_mostrarBotaoInicio) {
          _fnAssistirInicio.requestFocus();
        } else if (rodape.isNotEmpty) {
          rodape.first.requestFocus();
        }
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowLeft) {
        final d = k == LogicalKeyboardKey.arrowRight ? 1 : -1;
        if (isRepeat) {
          _buscarRelativo(45 * d);
        } else {
          final now = DateTime.now();
          final dbl = _ultDir == d && now.difference(_ultSeek).inMilliseconds < 400;
          _ultSeek = now;
          _ultDir = d;
          _buscarRelativo(dbl ? 35 * d : 20 * d);
        }
        return KeyEventResult.handled;
      }
      if (_isConfirmKey(k)) { _alternarPlayPause(); return KeyEventResult.handled; }
      return KeyEventResult.handled;
    }

    final idxRodape = rodape.indexWhere((fn) => fn.hasFocus);
    if (idxRodape >= 0) {
      if (k == LogicalKeyboardKey.arrowUp) { _fnSlider.requestFocus(); return KeyEventResult.handled; }
      if (k == LogicalKeyboardKey.arrowLeft && idxRodape > 0) {
        rodape[idxRodape - 1].requestFocus();
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowRight && idxRodape + 1 < rodape.length) {
        rodape[idxRodape + 1].requestFocus();
        return KeyEventResult.handled;
      }
      if (_isConfirmKey(k)) {
        final atual = rodape[idxRodape];
        if (atual == _fnProxEp && _proximoEpisodio != null) {
          _iniciarFonte(_proximoEpisodio!);
        } else if (atual == _fnEpisodios) {
          _abrirModalEpisodios();
        } else if (atual == _fnFontes) {
          _abrirModalFontes();
        } else if (atual == _fnLegendas) {
          _abrirModalLegendas();
        } else if (atual == _fnVelocidade && !_isCanalTv) {
          _alternarVelocidade();
        } else if (atual == _fnAspecto) {
          _alternarAspecto();
        } else if (atual == _fnImagem) {
          _alternarPerfilImagem();
        } else if (atual == _fnTravar) {
          _alternarTravaTela();
        } else if (atual == _fnMaxPlayer) {
          MaxAssistantModal.abrir(context);
        } else if (atual == _fnTorrent && _fonteTorrentManual != null) {
          final m = _fonteTorrentManual!;
          if (_posicao.inSeconds > 2) _ultimaPosicaoBoa = _posicao;
          _mostrarOsd(Icons.downloading, 'Abrindo Torrent...');
          _iniciarFonte(m, limparHistoricoTentativas: false);
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  void _abrirModalLegendas() {
    _hideTimer?.cancel();
    _modalAberto = true;
    final buscaCtrl = TextEditingController(text: widget.obra.titulo);
    final fnFechar = FocusNode(debugLabel: 'sub_fechar');
    final fnToggle = FocusNode(debugLabel: 'sub_toggle');
    final fnMenos = FocusNode(debugLabel: 'sub_menos');
    final fnMais = FocusNode(debugLabel: 'sub_mais');
    final fnCorBranca = FocusNode(debugLabel: 'sub_cor_branca');
    final fnCorAmarela = FocusNode(debugLabel: 'sub_cor_amarela');
    final fnCorCiano = FocusNode(debugLabel: 'sub_cor_ciano');
    final fnSubMenos = FocusNode(debugLabel: 'sub_sync_menos');
    final fnSubReset = FocusNode(debugLabel: 'sub_sync_reset');
    final fnSubMais = FocusNode(debugLabel: 'sub_sync_mais');
    final fnBuscar = FocusNode(debugLabel: 'sub_buscar');

    List<LegendaOnlineItem> resultadosSub = [];
    bool carregandoSub = true;
    bool jaBuscou = false;
    bool iniciouAuto = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141822),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => PopScope(
        canPop: true,
        child: FocusScope(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.escape ||
                    event.logicalKey == LogicalKeyboardKey.goBack)) {
              Navigator.pop(ctx);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: StatefulBuilder(
            builder: (ctx, setModal) {
              Future<void> executarBusca() async {
                if (carregandoSub && jaBuscou) return;
                setModal(() {
                  carregandoSub = true;
                  jaBuscou = true;
                });
                final lista = await SubtitleService.buscarMultiBancos(
                  obra: widget.obra,
                  fonte: _fonteAtual,
                  tituloBusca: buscaCtrl.text.trim(),
                );
                if (ctx.mounted) {
                  setModal(() {
                    resultadosSub = lista;
                    carregandoSub = false;
                  });
                }
              }

              if (!iniciouAuto) {
                iniciouAuto = true;
                Future.microtask(executarBusca);
              }

              final subsInternas = _player.state.tracks.subtitle
                  .where((t) => t.id != 'no' && t.id != 'auto')
                  .toList();

              return Padding(
                padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 16),
                child: SizedBox(
                  height: 410,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CinemaFocusBox(
                            focusNode: fnFechar,
                            borderRadius: 10,
                            onTap: () => Navigator.pop(ctx),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(10)),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.close, color: Colors.white, size: 16),
                                  SizedBox(width: 4),
                                  Text('Fechar', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text('Legendas', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                          ),
                          CinemaFocusBox(
                            focusNode: fnToggle,
                            autofocus: true,
                            borderRadius: 12,
                            onTap: () {
                              final v = !_legendaAtiva;
                              setState(() => _legendaAtiva = v);
                              _salvarPreferenciasLegenda();
                              setModal(() {});
                              if (!v) _player.setSubtitleTrack(SubtitleTrack.no());
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: _legendaAtiva ? const Color(0xFFF5B82E) : Colors.white12,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _legendaAtiva ? 'Legenda: ATIVADA' : 'Legenda: DESATIVADA',
                                style: TextStyle(
                                  color: _legendaAtiva ? Colors.black : Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Text('Tamanho:', style: TextStyle(color: Colors.white70, fontSize: 13)),
                          const SizedBox(width: 8),
                          CinemaFocusBox(
                            focusNode: fnMenos,
                            borderRadius: 8,
                            onTap: () {
                              setState(() => _tamanhoLegenda = (_tamanhoLegenda - 2).clamp(18, 55));
                              _salvarPreferenciasLegenda();
                              setModal(() {});
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                              child: const Text('A-', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              '${_tamanhoLegenda.toInt()}',
                              style: const TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w900, fontSize: 15),
                            ),
                          ),
                          CinemaFocusBox(
                            focusNode: fnMais,
                            borderRadius: 8,
                            onTap: () {
                              setState(() => _tamanhoLegenda = (_tamanhoLegenda + 2).clamp(18, 55));
                              _salvarPreferenciasLegenda();
                              setModal(() {});
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                              child: const Text('A+', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                            ),
                          ),
                          const Spacer(),
                          const Text('Cor:', style: TextStyle(color: Colors.white70, fontSize: 13)),
                          const SizedBox(width: 8),
                          ...[
                            (Colors.white, fnCorBranca),
                            (const Color(0xFFF5B82E), fnCorAmarela),
                            (Colors.cyanAccent, fnCorCiano),
                          ].map(
                            (par) => Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: CinemaFocusBox(
                                focusNode: par.$2,
                                borderRadius: 16,
                                onTap: () {
                                  setState(() => _corLegenda = par.$1);
                                  _salvarPreferenciasLegenda();
                                  setModal(() {});
                                },
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: par.$1,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _corLegenda == par.$1 ? Colors.redAccent : Colors.white54,
                                      width: 2.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Text('Sincronia:', style: TextStyle(color: Colors.white70, fontSize: 13)),
                          const SizedBox(width: 8),
                          CinemaFocusBox(
                            focusNode: fnSubMenos,
                            borderRadius: 8,
                            onTap: () { _ajustarAtrasoLegenda(-0.5); setModal(() {}); },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                              child: const Text('-0,5s', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: CinemaFocusBox(
                              focusNode: fnSubReset,
                              borderRadius: 8,
                              onTap: () { _ajustarAtrasoLegenda(0.0, absoluto: true); setModal(() {}); },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(8)),
                                child: Text(
                                  '${_atrasoLegenda >= 0 ? '+' : ''}${_atrasoLegenda.toStringAsFixed(1)}s',
                                  style: const TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w900, fontSize: 13),
                                ),
                              ),
                            ),
                          ),
                          CinemaFocusBox(
                            focusNode: fnSubMais,
                            borderRadius: 8,
                            onTap: () { _ajustarAtrasoLegenda(0.5); setModal(() {}); },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                              child: const Text('+0,5s', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: buscaCtrl,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5),
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => executarBusca(),
                              decoration: InputDecoration(
                                hintText: 'Título para buscar legenda...',
                                filled: true,
                                fillColor: Colors.white10,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CinemaFocusBox(
                            focusNode: fnBuscar,
                            borderRadius: 8,
                            onTap: executarBusca,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.search, size: 18, color: Colors.black),
                                  SizedBox(width: 6),
                                  Text('Buscar', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (subsInternas.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              const Center(
                                child: Text('Embutidas: ', style: TextStyle(color: Color(0xFFF5B82E), fontSize: 12, fontWeight: FontWeight.w800)),
                              ),
                              ...subsInternas.map((st) => Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: CinemaFocusBox(
                                      borderRadius: 14,
                                      onTap: () async {
                                        await _player.setSubtitleTrack(st);
                                        final nomeEm = st.title ?? st.language ?? 'Interna';
                                        final txtEm = '${st.title ?? ""} ${st.language ?? ""}'.toLowerCase();
                                        setState(() {
                                          _legendaAtiva = true;
                                          _legendaSelecionada = nomeEm;
                                          _legendaModoPref = 'embutida';
                                          _legendaIdiomaPref = st.language ?? nomeEm;
                                          _legendaLabelPref = nomeEm;
                                          _legendaForcedPref = txtEm.contains('forced');
                                        });
                                        _salvarPreferenciasLegenda();
                                        if (ctx.mounted) Navigator.pop(ctx);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(14)),
                                        child: Text(
                                          '${st.title ?? "Legenda"} (${(st.language ?? st.id).toUpperCase()})',
                                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ),
                                  )),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Expanded(
                        child: carregandoSub
                            ? const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(color: Color(0xFFF5B82E)),
                                    SizedBox(height: 10),
                                    Text('Buscando legendas em Português...', style: TextStyle(color: Colors.white70, fontSize: 13)),
                                  ],
                                ),
                              )
                            : resultadosSub.isEmpty
                                ? Center(
                                    child: Text(
                                      jaBuscou
                                          ? 'Nenhuma legenda encontrada.\nTente buscar pelo título original em inglês.'
                                          : 'Legenda ativa: $_legendaSelecionada',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.white60, fontSize: 13),
                                    ),
                                  )
                                : ListView.builder(
                                    itemCount: resultadosSub.length,
                                    itemBuilder: (_, i) {
                                      final item = resultadosSub[i];
                                      final selecionada = _legendaSelecionada == item.nome;
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: CinemaFocusBox(
                                          borderRadius: 8,
                                          onTap: () async {
                                            _ignorarErroSubAte = DateTime.now().add(const Duration(seconds: 6));
                                            try {
                                              final proxyUrl = SubtitleService.montarUrlProxyVtt(item.url);
                                              await _player.setSubtitleTrack(
                                                SubtitleTrack.uri(proxyUrl, title: item.nome, language: item.idioma),
                                              );
                                              if (mounted) setState(() {
                                                _legendaAtiva = true;
                                                _legendaSelecionada = item.nome;
                                                _legendaModoPref = 'externa';
                                                _legendaIdiomaPref = item.idioma;
                                                _legendaLabelPref = item.nome;
                                                _legendaForcedPref = item.nome.toLowerCase().contains('forced');
                                              });
                                              _salvarPreferenciasLegenda();
                                              _mostrarOsd(Icons.subtitles, 'Legenda: ${item.idioma}');
                                            } catch (_) {
                                              if (mounted) _mostrarOsd(Icons.subtitles_off, 'Falha ao carregar legenda');
                                            }
                                            if (ctx.mounted) Navigator.pop(ctx);
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: selecionada ? const Color(0xFFF5B82E).withOpacity(0.18) : Colors.white.withOpacity(0.05),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  selecionada ? Icons.check_circle : Icons.subtitles,
                                                  color: const Color(0xFFF5B82E),
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        item.nome,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                                                      ),
                                                      Text(item.idioma, style: const TextStyle(color: Colors.white54, fontSize: 11)),
                                                    ],
                                                  ),
                                                ),
                                              ],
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
              );
            },
          ),
        ),
      ),
    ).whenComplete(() {
      buscaCtrl.dispose();
      for (final fn in [fnFechar, fnToggle, fnMenos, fnMais, fnCorBranca, fnCorAmarela, fnCorCiano, fnSubMenos, fnSubReset, fnSubMais, fnBuscar]) {
        fn.dispose();
      }
      _modalAberto = false;
      if (mounted) {
        _reiniciarTimerControles();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fnLegendas.requestFocus();
        });
      }
    });
  }
  void _abrirModalFontes() {
    _hideTimer?.cancel();
    _modalAberto = true;
    final fontesMesmoEp = widget.obra.fontes.where((f) {
      if (_fonteAtual.episodio != null) {
        return f.temporada == _fonteAtual.temporada && f.episodio == _fonteAtual.episodio;
      }
      return true;
    }).toList();

    final faixasAudio = _player.state.tracks.audio.where((t) => t.id != 'no' && t.id != 'auto').toList();
    final audioAtualId = _player.state.track.audio.id;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141822),
      useSafeArea: true,
      builder: (ctx) => FocusScope(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.escape ||
                  event.logicalKey == LogicalKeyboardKey.goBack)) {
            Navigator.pop(ctx);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (faixasAudio.isNotEmpty) ...[
              const Text('Faixas de Áudio do Vídeo', style: TextStyle(color: Color(0xFFF5B82E), fontSize: 15, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              ...faixasAudio.asMap().entries.map((entry) {
                final tr = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: CinemaFocusBox(
                    autofocus: entry.key == 0,
                    borderRadius: 8,
                    onTap: () async {
                      await _player.setAudioTrack(tr);
                      if (ctx.mounted) Navigator.pop(ctx);
                      _mostrarOsd(Icons.audiotrack, 'Áudio: ${tr.title ?? tr.language ?? tr.id}');
                    },
                    child: ListTile(
                      dense: true,
                      leading: Icon(tr.id == audioAtualId ? Icons.check_circle : Icons.audiotrack, color: tr.id == audioAtualId ? const Color(0xFFF5B82E) : Colors.white54),
                      title: Text('${tr.title ?? "Faixa"} (${(tr.language ?? tr.id).toUpperCase()})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
                );
              }),
              const Divider(color: Colors.white12, height: 24),
            ],
            const Text('Resolução e Fontes', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            ...fontesMesmoEp.map(
              (f) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: CinemaFocusBox(
                  autofocus: faixasAudio.isEmpty && f.id == _fonteAtual.id,
                  borderRadius: 8,
                  onTap: () {
                    Navigator.pop(ctx);
                    _iniciarFonte(f);
                  },
                  child: ListTile(
                    leading: Icon(
                      f.id == _fonteAtual.id ? Icons.check_circle : Icons.play_circle_outline,
                      color: f.id == _fonteAtual.id ? const Color(0xFFF5B82E) : Colors.white54,
                    ),
                    title: Text(f.badgeResumo, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    subtitle: Text(f.formato.toUpperCase(), style: const TextStyle(color: Colors.white54)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      _modalAberto = false;
      if (mounted) {
        _reiniciarTimerControles();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fnFontes.requestFocus();
        });
      }
    });
  }

  void _abrirModalEpisodios() {
    _hideTimer?.cancel();
    _modalAberto = true;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141822),
      useSafeArea: true,
      builder: (ctx) => FocusScope(
        autofocus: true,
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.escape ||
                  event.logicalKey == LogicalKeyboardKey.goBack)) {
            Navigator.pop(ctx);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: widget.listaEpisodios.length,
          itemBuilder: (_, idx) {
            final ep = widget.listaEpisodios[idx];
            final atual = ep.id == _fonteAtual.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: CinemaFocusBox(
                autofocus: atual,
                borderRadius: 8,
                onTap: () {
                  Navigator.pop(ctx);
                  _iniciarFonte(ep);
                },
                child: ListTile(
                  leading: Text(
                    ep.etiquetaEpisodio.isNotEmpty ? ep.etiquetaEpisodio : 'Ep ${idx + 1}',
                    style: TextStyle(color: atual ? const Color(0xFFF5B82E) : Colors.white70, fontWeight: FontWeight.w800),
                  ),
                  title: Text(ep.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
                  trailing: Text(ep.resolucao, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                ),
              ),
            );
          },
        ),
      ),
    ).whenComplete(() {
      _modalAberto = false;
      if (mounted) {
        _reiniciarTimerControles();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fnEpisodios.requestFocus();
        });
      }
    });
  }

  void _mostrarOsd(IconData icone, String texto) {
    _osdTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _osdIcone = icone;
      _osdTexto = texto;
    });
    _osdTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _osdTexto = null;
          _osdIcone = null;
        });
      }
    });
  }

  void _mpvSeekAbsoluto(Duration alvo) {
    final seg = alvo.inSeconds < 0 ? 0 : alvo.inSeconds;
    try {
      if (_player.platform is NativePlayer) {
        (_player.platform as NativePlayer).command(['seek', '$seg', 'absolute']);
        return;
      }
    } catch (_) {}
    try { _player.seek(alvo); } catch (_) {}
  }

  void _alternarPlayPause() {
    _player.playOrPause();
    _reiniciarTimerControles();
  }

  void _buscarRelativo(int segundos) {
    final base = _arrastandoBarra ? _posicaoPreview : _posicao;
    final alvo = base + Duration(seconds: segundos);
    final clamped = alvo < Duration.zero
        ? Duration.zero
        : (_duracao > Duration.zero && alvo > _duracao ? _duracao : alvo);
    // [BLINDADO - SEEK DEBOUNCE 320MS]
    _seekDebounceTimer?.cancel();
    _posicao = clamped;
    _posNotifier.value = clamped;
    _segundosTravado = 0;
    _atualizarScrubPreview(clamped, _urlFinalAberta);
    _seekDebounceTimer = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      _mpvSeekAbsoluto(clamped);
    });
    _mostrarOsd(
      segundos < 0 ? Icons.replay_10 : Icons.forward_10,
      segundos < 0 ? '${segundos}s' : '+${segundos}s',
    );
    _reiniciarTimerControles();
  }

  void _alternarVelocidade() {
    if (_isCanalTv) return;
    int idx = _velocidadesDisponiveis.indexWhere((v) => (v - _velocidade).abs() < 0.01);
    final prox = _velocidadesDisponiveis[(idx + 1) % _velocidadesDisponiveis.length];
    setState(() => _velocidade = prox);
    try { _player.setRate(prox); } catch (_) {}
    final label = prox == prox.roundToDouble() ? '${prox.toInt()}x' : '${prox}x';
    _mostrarOsd(Icons.speed, 'Velocidade $label');
    _reiniciarTimerControles();
  }

  void _alternarAspecto() {
    final prox = (_modoAspecto + 1) % _nomesAspecto.length;
    setState(() => _modoAspecto = prox);
    if (_player.platform is NativePlayer) {
      final np = _player.platform as NativePlayer;
      if (prox == 2) {
        try { np.setProperty('video-aspect-override', '16:9'); } catch (_) {}
      } else if (prox == 3) {
        try { np.setProperty('video-aspect-override', '4:3'); } catch (_) {}
      } else {
        try { np.setProperty('video-aspect-override', '-1'); } catch (_) {}
      }
    }
    SharedPreferences.getInstance().then((sp) => sp.setInt('player_aspecto_v1', prox)).catchError((_) => false);
    _mostrarOsd(Icons.aspect_ratio, _nomesAspecto[prox]);
    _reiniciarTimerControles();
  }

  BoxFit get _boxFitAtual {
    if (_modoAspecto == 1) return BoxFit.cover;
    if (_modoAspecto == 2 || _modoAspecto == 3) return BoxFit.fill;
    return BoxFit.contain;
  }

  double get _escalaVideoAtual => _modoAspecto == 4 ? 1.22 : 1.0;

  void _ajustarAtrasoLegenda(double delta, {bool absoluto = false}) {
    final novo = absoluto ? delta : (_atrasoLegenda + delta).clamp(-5.0, 5.0);
    setState(() => _atrasoLegenda = double.parse(novo.toStringAsFixed(1)));
    if (_player.platform is NativePlayer) {
      try {
        (_player.platform as NativePlayer).setProperty('sub-delay', _atrasoLegenda.toStringAsFixed(1));
      } catch (_) {}
    }
    final sinal = _atrasoLegenda >= 0 ? '+' : '';
    _mostrarOsd(Icons.subtitles, 'Legenda $sinal${_atrasoLegenda.toStringAsFixed(1)}s');
  }

  void _alternarTravaTela() {
    setState(() {
      _telaTravada = !_telaTravada;
      if (_telaTravada) { _controlesVisiveis = false; _arrastandoBarra = false; }
    });
    _mostrarOsd(_telaTravada ? Icons.lock : Icons.lock_open, _telaTravada ? 'Tela bloqueada' : 'Tela desbloqueada');
  }

  bool _isConfirmKey(LogicalKeyboardKey k) {
    return k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.accept ||
        k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.space;
  }


  void _aplicarPropsImagem() {
    if (_player.platform is NativePlayer) {
      final np = _player.platform as NativePlayer;
      np.setProperty('sharpen', _imgSharpen.toStringAsFixed(1));
      np.setProperty('brightness', _imgBrightness.round().toString());
      np.setProperty('contrast', _imgContrast.round().toString());
      np.setProperty('saturation', _imgSaturation.round().toString());
      np.setProperty('gamma', _imgGamma.round().toString());
      np.setProperty('hue', _imgHue.round().toString());
      np.setProperty('deband', _imgDeband ? 'yes' : 'no');
    }
  }

  void _aplicarPresetImagem(int idx) {
    setState(() {
      _perfilImagem = idx;
      if (idx == 0) {
        _imgSharpen = 0; _imgBrightness = 0; _imgContrast = 0; _imgSaturation = 0; _imgGamma = 0; _imgHue = 0; _imgDeband = false;
      } else if (idx == 1) {
        _imgSharpen = 0.8; _imgBrightness = 0; _imgContrast = 4; _imgSaturation = 6; _imgGamma = 0; _imgHue = 0; _imgDeband = true;
      } else if (idx == 2) {
        _imgSharpen = 0.3; _imgBrightness = -2; _imgContrast = 8; _imgSaturation = 4; _imgGamma = 4; _imgHue = 0; _imgDeband = true;
      } else if (idx == 3) {
        _imgSharpen = 0.6; _imgBrightness = 2; _imgContrast = 6; _imgSaturation = 14; _imgGamma = 2; _imgHue = 0; _imgDeband = true;
      } else if (idx == 4) {
        _imgSharpen = 0.2; _imgBrightness = 6; _imgContrast = -2; _imgSaturation = -4; _imgGamma = 8; _imgHue = 0; _imgDeband = true;
      }
    });
    _aplicarPropsImagem();
  }

  void _alternarPerfilImagem() {
    if (!mounted) return;
    setState(() => _modalAberto = true);
    final presets = ['Padrão', 'Nitidez', 'Cinema', 'Vívido', 'Noite'];
    int row = 0; // 0=presets,1..6=sliders,7=deband,8=resetar,9=fechar
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          void adj(int dir) {
            if (row == 0) {
              final np = ((_perfilImagem < 5 ? _perfilImagem : 0) + dir + presets.length) % presets.length;
              _aplicarPresetImagem(np);
            } else if (row == 1) {
              _imgSharpen = (_imgSharpen + dir * 0.1).clamp(0.0, 2.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 2) {
              _imgBrightness = (_imgBrightness + dir * 1.0).clamp(-20.0, 20.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 3) {
              _imgContrast = (_imgContrast + dir * 1.0).clamp(-20.0, 20.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 4) {
              _imgSaturation = (_imgSaturation + dir * 1.0).clamp(-20.0, 25.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 5) {
              _imgGamma = (_imgGamma + dir * 1.0).clamp(-15.0, 15.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 6) {
              _imgHue = (_imgHue + dir * 1.0).clamp(-15.0, 15.0);
              setState(() => _perfilImagem = 5);
              _aplicarPropsImagem();
            } else if (row == 7) {
              setState(() { _imgDeband = !_imgDeband; _perfilImagem = 5; });
              _aplicarPropsImagem();
            }
            setModal(() {});
          }

          BoxDecoration foco(bool ativo) => BoxDecoration(
            color: ativo ? const Color(0x28F5B82E) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: ativo ? const Color(0xFFF5B82E) : Colors.transparent,
              width: 1.5,
            ),
          );

          Widget sliderRow(int idx, String label, double val, double min, double max, int div, String txt, ValueChanged<double> onChanged) {
            final ativo = row == idx;
            return Container(
              margin: const EdgeInsets.symmetric(vertical: 1.5),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: foco(ativo),
              child: Row(
                children: [
                  SizedBox(width: 84, child: Text(label, style: TextStyle(color: ativo ? Colors.white : Colors.white70, fontSize: 12.5, fontWeight: ativo ? FontWeight.w800 : FontWeight.w600))),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(ctx).copyWith(
                        activeTrackColor: const Color(0xFFF5B82E),
                        thumbColor: const Color(0xFFF5B82E),
                        inactiveTrackColor: Colors.white24,
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                      ),
                      child: Slider(
                        value: val.clamp(min, max),
                        min: min,
                        max: max,
                        divisions: div,
                        onChanged: (v) {
                          row = idx;
                          onChanged(v);
                          setState(() => _perfilImagem = 5);
                          _aplicarPropsImagem();
                          setModal(() {});
                        },
                      ),
                    ),
                  ),
                  SizedBox(width: 40, child: Text(txt, textAlign: TextAlign.right, style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 12, fontWeight: FontWeight.w800))),
                ],
              ),
            );
          }

          return Align(
            alignment: Alignment.bottomRight,
            child: Focus(
              autofocus: true,
              onKeyEvent: (_, e) {
                if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
                final k = e.logicalKey;
                if (k == LogicalKeyboardKey.arrowDown) {
                  row = (row + 1) % 10;
                  setModal(() {});
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.arrowUp) {
                  row = (row - 1 + 10) % 10;
                  setModal(() {});
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.arrowRight) {
                  if (row <= 7) adj(1);
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.arrowLeft) {
                  if (row <= 7) adj(-1);
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.space) {
                  if (row == 7) {
                    adj(1);
                  } else if (row == 8) {
                    _aplicarPresetImagem(0);
                    setModal(() {});
                  } else if (row == 9) {
                    Navigator.of(ctx).pop();
                  } else {
                    adj(1);
                  }
                  return KeyEventResult.handled;
                }
                if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
                  Navigator.of(ctx).pop();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Container(
                width: 396,
                margin: const EdgeInsets.all(14),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  color: const Color(0xEB0D111A),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x88F5B82E)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.auto_fix_high, color: Color(0xFFF5B82E), size: 18),
                          SizedBox(width: 6),
                          Text('Editor de Imagem (GPU)', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                          Spacer(),
                          Text('▲▼ Linha  ◀▶ Ajustar', style: TextStyle(color: Colors.white54, fontSize: 10.5)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: foco(row == 0),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: List.generate(presets.length, (i) {
                            final ativo = _perfilImagem == i;
                            return InkWell(
                              onTap: () {
                                row = 0;
                                _aplicarPresetImagem(i);
                                setModal(() {});
                              },
                              borderRadius: BorderRadius.circular(18),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: ativo ? const Color(0xFFF5B82E) : Colors.white12,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Text(presets[i], style: TextStyle(color: ativo ? Colors.black : Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 6),
                      sliderRow(1, 'Nitidez', _imgSharpen, 0, 2, 20, _imgSharpen.toStringAsFixed(1), (v) => _imgSharpen = v),
                      sliderRow(2, 'Brilho', _imgBrightness, -20, 20, 40, '${_imgBrightness.round()}', (v) => _imgBrightness = v),
                      sliderRow(3, 'Contraste', _imgContrast, -20, 20, 40, '${_imgContrast.round()}', (v) => _imgContrast = v),
                      sliderRow(4, 'Saturação', _imgSaturation, -20, 25, 45, '${_imgSaturation.round()}', (v) => _imgSaturation = v),
                      sliderRow(5, 'Luminosid.', _imgGamma, -15, 15, 30, '${_imgGamma.round()}', (v) => _imgGamma = v),
                      sliderRow(6, 'Matiz/Cor', _imgHue, -15, 15, 30, '${_imgHue.round()}', (v) => _imgHue = v),
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: foco(row == 7),
                        child: InkWell(
                          onTap: () { row = 7; adj(1); },
                          child: Row(
                            children: [
                              Text('Reduzir faixas (Deband)', style: TextStyle(color: row == 7 ? Colors.white : Colors.white70, fontSize: 12.5, fontWeight: row == 7 ? FontWeight.w800 : FontWeight.w600)),
                              const Spacer(),
                              Switch(
                                value: _imgDeband,
                                activeColor: const Color(0xFFF5B82E),
                                onChanged: (v) {
                                  row = 7;
                                  setState(() { _imgDeband = v; _perfilImagem = 5; });
                                  _aplicarPropsImagem();
                                  setModal(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () { row = 8; _aplicarPresetImagem(0); setModal(() {}); },
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 7),
                                alignment: Alignment.center,
                                decoration: foco(row == 8),
                                child: Text('Resetar', style: TextStyle(color: row == 8 ? const Color(0xFFF5B82E) : Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.of(ctx).pop(),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 7),
                                alignment: Alignment.center,
                                decoration: foco(row == 9),
                                child: Text('Fechar', style: TextStyle(color: row == 9 ? const Color(0xFFF5B82E) : Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (mounted) setState(() => _modalAberto = false);
      if (mounted) _fnImagem.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final prox = _proximoEpisodio;

    // [BLINDADO - VOLTAR 1X FECHA CONTROLES 2X SAI PLAYER]
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        _processarVoltarUnificado();
      },
      child: Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _fnRoot,
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) return _tratarTeclaDpad(event.logicalKey, isRepeat: false);
          if (event is KeyRepeatEvent) return _tratarTeclaDpad(event.logicalKey, isRepeat: true);
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          onTap: () {
            if (_telaTravada) { _mostrarOsd(Icons.lock, 'Toque no cadeado para liberar'); return; }
            if (_controlesVisiveis && !_carregandoStream && _erroPlayer == null) {
              setState(() => _controlesVisiveis = false);
              _fnRoot.requestFocus();
            } else {
              _mostrarControlesEFocarPlay();
            }
          },
          onDoubleTapDown: (details) {
            if (_telaTravada || _isCanalTv) return;
            final largura = MediaQuery.of(context).size.width;
            if (details.globalPosition.dx < largura * 0.4) {
              _buscarRelativo(-10);
            } else if (details.globalPosition.dx > largura * 0.6) {
              _buscarRelativo(10);
            } else {
              _alternarPlayPause();
            }
          },
          onVerticalDragStart: (details) {
            if (_telaTravada) return;
            final largura = MediaQuery.of(context).size.width;
            _gestoInicialY = details.globalPosition.dy;
            _gestoEhBrilho = details.globalPosition.dx < largura * 0.5;
            _gestoValorInicial = _gestoEhBrilho ? _brilhoOverlay : _volumePlayer;
          },
          onVerticalDragUpdate: (details) {
            if (_telaTravada || _gestoInicialY == null || _gestoValorInicial == null) return;
            final altura = MediaQuery.of(context).size.height.clamp(240.0, 2000.0);
            final deltaNorm = (_gestoInicialY! - details.globalPosition.dy) / (altura * 0.65);
            if (_gestoEhBrilho) {
              final nb = (_gestoValorInicial! + deltaNorm).clamp(0.15, 1.0);
              setState(() => _brilhoOverlay = nb);
              _mostrarOsd(Icons.brightness_6, 'Brilho ${(nb * 100).round()}%');
            } else {
              final nv = (_gestoValorInicial! + deltaNorm * 100.0).clamp(0.0, 100.0);
              _volumePlayer = nv;
              try { _player.setVolume(nv); } catch (_) {}
              _mostrarOsd(nv < 1 ? Icons.volume_off : Icons.volume_up, 'Volume ${nv.round()}%');
            }
          },
          onVerticalDragEnd: (_) { _gestoInicialY = null; _gestoValorInicial = null; },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: _escalaVideoAtual,
                child: Video(
                  controller: _videoCtrl,
                  fit: _boxFitAtual,
                  controls: NoVideoControls,
                  subtitleViewConfiguration: SubtitleViewConfiguration(
                    visible: _legendaAtiva,
                    style: TextStyle(
                      fontSize: _tamanhoLegenda,
                      color: _corLegenda,
                      fontWeight: FontWeight.w700,
                      backgroundColor: Colors.black54,
                    ),
                  ),
                ),
              ),
              if (_brilhoOverlay < 0.99)
                IgnorePointer(
                  child: Container(color: Colors.black.withOpacity((1.0 - _brilhoOverlay).clamp(0.0, 0.85))),
                ),
              if (_telaTravada)
                Positioned(
                  right: 22, top: 22,
                  child: GestureDetector(
                    onTap: _alternarTravaTela,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.75),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFFF5B82E), width: 1.6),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_open, color: Color(0xFFF5B82E), size: 18),
                          SizedBox(width: 6),
                          Text('Destravar', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_carregandoStream)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.82),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFF5B82E).withOpacity(0.5)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: Color(0xFFF5B82E)),
                        const SizedBox(height: 14),
                        Text(
                          _statusCarregamento,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        if (_progressoCarregamento != null) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: 180,
                            child: LinearProgressIndicator(
                              value: _progressoCarregamento,
                              backgroundColor: Colors.white12,
                              valueColor: const AlwaysStoppedAnimation(Color(0xFFF5B82E)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (_osdTexto != null && !_carregandoStream)
                Align(
                  alignment: const Alignment(0, -0.58),
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.78),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFF5B82E), width: 1.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_osdIcone != null) Icon(_osdIcone, color: const Color(0xFFF5B82E), size: 32),
                          const SizedBox(width: 10),
                          Text(
                            _osdTexto!,
                            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_erroPlayer != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(12)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline, color: Colors.redAccent, size: 42),
                        const SizedBox(height: 10),
                        Text(_erroPlayer!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                        const SizedBox(height: 12),
                        CinemaFocusBox(
                          focusNode: _fnRetry,
                          autofocus: true,
                          onTap: () => _iniciarFonte(_fonteAtual),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                            decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                            child: const Text('Tentar novamente', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_mostrarBotaoInicio && _erroPlayer == null)
                Positioned(
                  left: 28,
                  bottom: 92,
                  child: CinemaFocusBox(
                    focusNode: _fnAssistirInicio,
                    borderRadius: 8,
                    onTap: () {
                      _player.seek(Duration.zero);
                      setState(() => _mostrarBotaoInicio = false);
                      _mostrarOsd(Icons.replay, 'Reiniciado do início');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFF5B82E))),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.replay, color: Color(0xFFF5B82E), size: 18),
                          SizedBox(width: 6),
                          Text('Assistir do início', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                        ],
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 28,
                bottom: 92,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<Duration>(
                      valueListenable: _posNotifier,
                      builder: (_, pos, __) {
                        final ativo = widget.obra.isSerie &&
                            _erroPlayer == null &&
                            _introFim > _introInicio + 10 &&
                            pos.inSeconds >= _introInicio &&
                            pos.inSeconds <= (_introFim - 3);
                        if (!ativo) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: CinemaFocusBox(
                            focusNode: _fnPularAbertura,
                            onTap: _pularAbertura,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.fast_forward, color: Colors.black),
                                  const SizedBox(width: 6),
                                  Text('Pular Abertura (${(_introFim - pos.inSeconds).clamp(1, 240)}s)', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    if ((_mostrarBotaoProx40 || _contagemAutoPlay > 0) && prox != null && _erroPlayer == null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CinemaFocusBox(
                            focusNode: _fnCancelProxFloat,
                            borderRadius: 8,
                            onTap: () {
                              _autoPlayTimer?.cancel();
                              _autoPlayTimer = null;
                              setState(() => _contagemAutoPlay = 0);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white30)),
                              child: const Text('Cancelar', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CinemaFocusBox(
                            focusNode: _fnProxFloat,
                            borderRadius: 8,
                            onTap: () {
                              _autoPlayTimer?.cancel();
                              _autoPlayTimer = null;
                              setState(() => _contagemAutoPlay = 0);
                              _iniciarFonte(prox);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                              decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(8)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.skip_next, color: Colors.black),
                                  const SizedBox(width: 6),
                                  Text(_contagemAutoPlay > 0 ? 'Próximo (${prox.etiquetaEpisodio}) em ${_contagemAutoPlay}s' : 'Próximo Episódio (${prox.etiquetaEpisodio})', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (_controlesVisiveis && !_carregandoStream && _erroPlayer == null)
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent, Colors.transparent, Colors.black87],
                    ),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Row(
                          children: [
                            CinemaFocusBox(
                              focusNode: _fnVoltar,
                              borderRadius: 24,
                              onTap: _sairDoPlayer, // [BLINDADO - VOLTAR TOPO SALVA PROGRESSO]
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(Icons.arrow_back, color: Colors.white, size: 26),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                    widget.obra.titulo,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                                  ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (widget.obra.isTvAoVivo)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: ActionChip(
                                            avatar: const Icon(Icons.live_tv, size: 15, color: Colors.black),
                                            label: const Text('Canais', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 11)),
                                            backgroundColor: const Color(0xFFF5B82E),
                                            onPressed: _abrirMiniGuiaCanais,
                                          ),
                                        ),
                                      // [BLINDADO - OCULTA TRANSMITIR MODO TV]
                                    if (!(_modoTvForcado ?? false) && MediaQuery.of(context).size.width < 780 && MediaQuery.of(context).size.shortestSide < 650)
                                      ActionChip(
                                        avatar: const Icon(Icons.cast, size: 15, color: Colors.white),
                                        label: const Text('Transmitir', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11)),
                                        backgroundColor: Colors.white12,
                                        onPressed: _abrirModalTransmitirTv,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    _isCanalTv
                                        ? (_epgAgora.isNotEmpty ? 'AGORA: $_epgAgora${_epgProximo.isNotEmpty ? "  •  A SEGUIR: $_epgProximo" : ""}' : 'AO VIVO • ${_fonteAtual.resolucao}')
                                        : '${_fonteAtual.etiquetaEpisodio} ${_fonteAtual.badgeResumo}${_viaAtual == 'cdn' ? ' • TORRENT CDN' : (_viaAtual == 'p2p' ? ' • TORRENT P2P' : (_viaAtual == 'direto' ? ' • M3U HTTP' : ''))}'.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 12.5, fontWeight: FontWeight.w700),
                                  ),
                                  if (_isCanalTv && _epgSinopse.isNotEmpty)
                                    Text(
                                      _epgSinopse,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Center(
                        child: CinemaFocusBox(
                          focusNode: _fnPlayPause,
                          autofocus: true,
                          borderRadius: 36,
                          scaleOnFocus: 1.12,
                          onTap: _alternarPlayPause,
                          child: CircleAvatar(
                            radius: 30,
                            backgroundColor: const Color(0xFFF5B82E),
                            child: Icon(_tocando ? Icons.pause : Icons.play_arrow, size: 34, color: Colors.black),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_isCanalTv)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: ValueListenableBuilder<Duration>(
                                  valueListenable: _posNotifier,
                                  builder: (_, posVal, __) {
                                    final durVal = _durNotifier.value;
                                    final tempoRef = _arrastandoBarra ? _posicaoPreview : posVal;
                                    final ratio = durVal.inMilliseconds > 0
                                        ? (tempoRef.inMilliseconds / durVal.inMilliseconds).clamp(0.0, 1.0)
                                        : 0.0;
                                    final imgFallback = widget.obra.bannerUrl.isNotEmpty
                                        ? widget.obra.bannerUrl
                                        : widget.obra.capaUrl;
                                    return SizedBox(
                                      height: 112,
                                      child: LayoutBuilder(
                                        builder: (ctxBox, constraints) {
                                          const thumbW = 168.0;
                                          final trackLeft = 56.0;
                                          final trackRight = constraints.maxWidth - 56.0;
                                          final trackW = (trackRight - trackLeft).clamp(60.0, constraints.maxWidth);
                                          final rawX = trackLeft + (trackW * ratio) - (thumbW / 2);
                                          final leftPos = rawX.clamp(8.0, (constraints.maxWidth - thumbW - 8).clamp(8.0, constraints.maxWidth));
                                          return Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              Positioned(
                                                left: 4,
                                                bottom: 0,
                                                child: Row(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    ClipRRect(
                                                      borderRadius: BorderRadius.circular(8),
                                                      child: Container(
                                                        width: 66,
                                                        height: 98,
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFF141822),
                                                          border: Border.all(color: const Color(0xFFF5B82E), width: 1.5),
                                                          borderRadius: BorderRadius.circular(8),
                                                        ),
                                                        child: imgFallback.isNotEmpty
                                                            ? Image.network(VpsRamService.imgProxy(widget.obra.capaUrl.isNotEmpty ? widget.obra.capaUrl : widget.obra.bannerUrl), fit: BoxFit.cover, cacheWidth: 240, gaplessPlayback: true)
                                                            : const Icon(Icons.movie, color: Color(0xFFF5B82E), size: 30),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black.withOpacity(0.75),
                                                        borderRadius: BorderRadius.circular(8),
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          Text(
                                                            _formatarTempo(tempoRef),
                                                            style: const TextStyle(color: Color(0xFFF5B82E), fontSize: 13, fontWeight: FontWeight.w900),
                                                          ),
                                                          const SizedBox(height: 2),
                                                          ConstrainedBox(
                                                            constraints: const BoxConstraints(maxWidth: 230),
                                                            child: Text(
                                                              widget.obra.titulo,
                                                              maxLines: 1,
                                                              overflow: TextOverflow.ellipsis,
                                                              style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (_arrastandoBarra && _spriteUrl.isEmpty)
                                                Positioned(
                                                  left: leftPos,
                                                  bottom: 0,
                                                  child: Container(
                                                    width: thumbW,
                                                    decoration: BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius: BorderRadius.circular(8),
                                                      border: Border.all(color: const Color(0xFFF5B82E), width: 1.8),
                                                      boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10)],
                                                    ),
                                                    child: Column(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        if (imgFallback.isNotEmpty)
                                                          ClipRRect(
                                                            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                                            child: SizedBox(
                                                              width: thumbW,
                                                              height: 78,
                                                              child: Image.network(
                                                                VpsRamService.imgProxy(imgFallback),
                                                                fit: BoxFit.cover,
                                                                cacheWidth: 320,
                                                                gaplessPlayback: true,
                                                              ),
                                                            ),
                                                          ),
                                                        Padding(
                                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                                          child: Text(
                                                            _formatarTempo(tempoRef),
                                                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              if (_arrastandoBarra && _spriteUrl.isNotEmpty)
                                                Positioned(
                                                  left: leftPos,
                                                  bottom: 0,
                                                  child: Container(
                                                    width: thumbW,
                                                    decoration: BoxDecoration(
                                                      color: Colors.black,
                                                      borderRadius: BorderRadius.circular(8),
                                                      border: Border.all(color: const Color(0xFFF5B82E), width: 1.8),
                                                      boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10)],
                                                    ),
                                                    child: Column(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        ClipRRect(
                                                          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                                          child: SizedBox(
                                                            width: thumbW,
                                                            height: 86,
                                                            child: Stack(
                                                              fit: StackFit.expand,
                                                              children: [
                                                                if (_spriteUrl.isNotEmpty && !_isCanalTv)
                                                                  LayoutBuilder(
                                                                    builder: (_, sc) {
                                                                      final tileIdx = (tempoRef.inSeconds ~/ _spriteStepSeg)
                                                                          .clamp(0, (_spriteCols * _spriteRows) - 1);
                                                                      final col = tileIdx % _spriteCols;
                                                                      final row = tileIdx ~/ _spriteCols;
                                                                      final sheetW = sc.maxWidth * _spriteCols;
                                                                      final sheetH = sc.maxHeight * _spriteRows;
                                                                      return ClipRect(
                                                                        child: OverflowBox(
                                                                          alignment: Alignment.topLeft,
                                                                          minWidth: sheetW,
                                                                          maxWidth: sheetW,
                                                                          minHeight: sheetH,
                                                                          maxHeight: sheetH,
                                                                          child: Transform.translate(
                                                                            offset: Offset(-col * sc.maxWidth, -row * sc.maxHeight),
                                                                            child: Image.network(
                                                                              _spriteUrl,
                                                                              width: sheetW,
                                                                              height: sheetH,
                                                                              fit: BoxFit.fill,
                                                                              gaplessPlayback: true,
                                                                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                                                            ),
                                                                          ),
                                                                        ),
                                                                      );
                                                                    },
                                                                  )
                                                                else if (imgFallback.isNotEmpty)
                                                                  Image.network(
                                                                    VpsRamService.imgProxy(imgFallback),
                                                                    fit: BoxFit.cover,
                                                                    cacheWidth: 320,
                                                                    gaplessPlayback: true,
                                                                    errorBuilder: (_, __, ___) => Container(color: const Color(0xFF161A23)),
                                                                  )
                                                                else
                                                                  Container(color: const Color(0xFF161A23)),

                                                              ],
                                                            ),
                                                          ),
                                                        ),
                                                        Container(
                                                          width: double.infinity,
                                                          padding: const EdgeInsets.symmetric(vertical: 3),
                                                          color: Colors.black87,
                                                          alignment: Alignment.center,
                                                          child: Text(
                                                            _formatarTempo(tempoRef),
                                                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          );
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                            Focus(
                              focusNode: _fnSlider,
                              child: Builder(
                                builder: (fCtx) {
                                  final focado = Focus.of(fCtx).hasFocus;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: focado ? const Color(0xFFF5B82E) : Colors.transparent,
                                        width: 2.2,
                                      ),
                                      color: focado ? const Color(0xFFF5B82E).withOpacity(0.16) : Colors.transparent,
                                    ),
                                    child: ValueListenableBuilder<Duration>(
                                      valueListenable: _posNotifier,
                                      builder: (_, pos, __) {
                                        final dur = _durNotifier.value;
                                        return Row(
                                          children: [
                                            Text(_formatarTempo(pos), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                            Expanded(
                                              child: Slider(
                                                focusNode: _fnSliderDummy,
                                                value: dur.inMilliseconds > 0 ? pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble() : 0,
                                                max: dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1,
                                                activeColor: const Color(0xFFF5B82E),
                                                inactiveColor: Colors.white24,
                                                onChangeEnd: (v) {
                                                  final dAlvo = Duration(milliseconds: v.toInt());
                                                  _seekDebounceTimer?.cancel();
                                                  _scrubHideTimer?.cancel();
                                                  _posicao = dAlvo;
                                                  _posNotifier.value = dAlvo;
                                                  _segundosTravado = 0;
                                                  if (mounted) setState(() => _arrastandoBarra = false);
                                                  _mpvSeekAbsoluto(dAlvo);
                                                  _reiniciarTimerControles();
                                                },
                                                onChanged: (v) {
                                                  final dAlvo = Duration(milliseconds: v.toInt());
                                                  _posNotifier.value = dAlvo;
                                                  _atualizarScrubPreview(dAlvo, _urlFinalAberta);
                                                  _reiniciarTimerControles();
                                                },
                                              ),
                                            ),
                                            Text(_formatarTempo(dur), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                          ],
                                        );
                                      },
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 6),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                              children: [
                                if (prox != null)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 10),
                                    child: CinemaFocusBox(
                                      focusNode: _fnProxEp,
                                      borderRadius: 8,
                                      onTap: () => _iniciarFonte(prox),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.skip_next, color: Color(0xFFF5B82E), size: 20),
                                            const SizedBox(width: 4),
                                            Text('Próximo (${prox.etiquetaEpisodio})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (widget.listaEpisodios.isNotEmpty)
                                  CinemaFocusBox(
                                    focusNode: _fnEpisodios,
                                    borderRadius: 8,
                                    onTap: _abrirModalEpisodios,
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.list, color: Colors.white, size: 20),
                                          SizedBox(width: 4),
                                          Text('Episódios', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                        ],
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 14),
                                CinemaFocusBox(
                                  focusNode: _fnFontes,
                                  borderRadius: 8,
                                  onTap: _abrirModalFontes,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.hd, color: Color(0xFFF5B82E), size: 20),
                                        const SizedBox(width: 4),
                                        Text(_fonteAtual.resolucao, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                      ],
                                    ),
                                  ),
                                ),
                                if (_fonteTorrentManual != null) ...[
                                  const SizedBox(width: 10),
                                  CinemaFocusBox(
                                    focusNode: _fnTorrent,
                                    borderRadius: 8,
                                    onTap: () { final m = _fonteTorrentManual; if (m != null) { if (_posicao.inSeconds > 2) _ultimaPosicaoBoa = _posicao; _mostrarOsd(Icons.downloading, 'Abrindo Torrent...'); _iniciarFonte(m, limparHistoricoTentativas: false); } },
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.downloading, color: Color(0xFFF5B82E), size: 19), SizedBox(width: 4), Text('Torrent', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))]),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 10),
                                CinemaFocusBox(
                                  focusNode: _fnLegendas,
                                  borderRadius: 8,
                                  onTap: _abrirModalLegendas,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.subtitles, color: Color(0xFFF5B82E), size: 20),
                                        SizedBox(width: 4),
                                        Text('Legendas', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                      ],
                                    ),
                                  ),
                                ),
const SizedBox(width: 10),
if (!_isCanalTv) ...[
  CinemaFocusBox(
    focusNode: _fnVelocidade,
    borderRadius: 8,
    onTap: _alternarVelocidade,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.speed, color: Color(0xFFF5B82E), size: 19),
          const SizedBox(width: 4),
          Text(
            _velocidade == _velocidade.roundToDouble() ? '${_velocidade.toInt()}x' : '${_velocidade}x',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  ),
  const SizedBox(width: 10),
],
CinemaFocusBox(
  focusNode: _fnAspecto,
  borderRadius: 8,
  onTap: _alternarAspecto,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.aspect_ratio, color: Color(0xFFF5B82E), size: 19),
        const SizedBox(width: 4),
        Text(_nomesAspecto[_modoAspecto], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ],
    ),
  ),
),
const SizedBox(width: 10),
CinemaFocusBox(
  focusNode: _fnImagem,
  borderRadius: 8,
  onTap: _alternarPerfilImagem,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.auto_fix_high, color: Color(0xFFF5B82E), size: 19),
        const SizedBox(width: 4),
        Text(
          const ['Imagem', 'Nitidez', 'Cinema', 'Vívido', 'Noite', 'Custom'][_perfilImagem.clamp(0, 5)],
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  ),
),
const SizedBox(width: 10),
CinemaFocusBox(
  focusNode: _fnTravar,
  borderRadius: 8,
  onTap: _alternarTravaTela,
  child: const Padding(
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline, color: Color(0xFFF5B82E), size: 19),
        SizedBox(width: 4),
        Text('Travar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ],
    ),
  ),
),
const SizedBox(width: 10),
CinemaFocusBox(
  focusNode: _fnMaxPlayer,
  borderRadius: 8,
  onTap: () {
    MaxAssistantService.instance.definirObraEmVisualizacao(widget.obra);
    MaxAssistantService.instance.definirContextoTela(tela: 'player');
    MaxAssistantModal.abrir(context);
  },
  child: const Padding(
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.mic_rounded, color: Color(0xFFF5B82E), size: 19),
        SizedBox(width: 4),
        Text('Max', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ],
    ),
  ),
),
                              ],
                            ),
                            ),
                          ],
                        ),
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
  }
}


// [BLINDADO - RELAY HTTPS OVH] [BLINDADO - SEM SEGREDO HARDCODED RELAY] [BLINDADO - CONVERTER RELAY V2]
// Modularizado em lib/screens/player/player_relay.dart
String _converterParaRelay(String urlOriginal, {bool forcarAoVivo = false}) =>
    converterParaRelay(urlOriginal, forcarAoVivo: forcarAoVivo);
