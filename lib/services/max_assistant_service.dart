// [BLINDADO - MAX COMANDOS V4] Captacao rapida (1.4s + debounce), EPG, jogos, episodios e memoria evolutiva.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:record/record.dart';
import '../models/midia_model.dart';
import 'live_sports_service.dart';
import 'max_memory_service.dart';
import 'pedidos_scrape_service.dart';
import 'supabase_service.dart';
import 'usuario_acesso_service.dart';

class MaxAcaoComando {
  final String tipo;
  final String falaResposta;
  final String? titulo;
  final String? tipoObra;
  final String? plataforma;
  final int? temporada;
  final int? episodio;
  final bool autoPlay;
  final String? audioBase64;
  final bool aguardarConfirmacaoAbrir;
  final bool aguardarConfirmacaoPedido;
  final ObraAgrupada? obra;
  final String? comando;
  final dynamic valor;

  const MaxAcaoComando({
    required this.tipo,
    required this.falaResposta,
    this.titulo,
    this.tipoObra,
    this.plataforma,
    this.temporada,
    this.episodio,
    this.autoPlay = false,
    this.audioBase64,
    this.aguardarConfirmacaoAbrir = false,
    this.aguardarConfirmacaoPedido = false,
    this.obra,
    this.comando,
    this.valor,
  });

  factory MaxAcaoComando.fromJson(Map<String, dynamic> json) {
    return MaxAcaoComando(
      tipo: (json['acao'] ?? 'conversa').toString(),
      falaResposta: (json['fala'] ?? 'Pronto.').toString(),
      titulo: json['titulo']?.toString(),
      tipoObra: json['tipo_obra']?.toString(),
      plataforma: (json['plataforma'] ?? json['streaming'])?.toString(),
      temporada: json['temporada'] is int ? json['temporada'] : int.tryParse('${json['temporada'] ?? ''}'),
      episodio: json['episodio'] is int ? json['episodio'] : int.tryParse('${json['episodio'] ?? ''}'),
      autoPlay: json['auto_play'] == true,
      audioBase64: json['audio_base64']?.toString(),
      aguardarConfirmacaoAbrir: json['aguardar_confirmacao_abrir'] == true,
      aguardarConfirmacaoPedido: json['aguardar_confirmacao_pedido'] == true,
      comando: json['comando']?.toString(),
      valor: json['valor'],
    );
  }
}

class MaxAssistantService extends ChangeNotifier {
  static final MaxAssistantService instance = MaxAssistantService._();
  MaxAssistantService._();

  // [BLINDADO - MAX_BRAIN VPS PRIMEIRO] Consulta /max_brain na VPS antes da Edge Function do Supabase.
  static const String _vpsBrainUrl = '${SupabaseService.vpsDbUrl}/max_brain';
  static const MethodChannel _vozNativaChannel = MethodChannel('com.chiavegatti.cinema/torrserver'); // [BLINDADO - VOZ NATIVA ANDROID TV]
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  Player? _audioPlayer;
  // [BLINDADO - AUTO DESCARTE PLAYER MAX OCIOSO] Libera instancia libmpv da Max apos 2 min ocioso.
  StreamSubscription<bool>? _audioCompletedSub;
  Timer? _audioIdleTimer;

  void _agendarDescarteAudioOcioso() {
    _audioIdleTimer?.cancel();
    _audioIdleTimer = Timer(const Duration(minutes: 2), () async {
      if (_falando) return;
      try { await _audioCompletedSub?.cancel(); } catch (_) {}
      _audioCompletedSub = null;
      try { await _audioPlayer?.dispose(); } catch (_) {}
      _audioPlayer = null;
    });
  }

  bool _inicializado = false;
  bool _sttPronto = false;
  bool _ouvindo = false;
  bool _processando = false;
  bool _falando = false;
  final Map<String, String> _ttsNeuralCache = {};
  bool _comandoDisparadoNaEscuta = false;
  Timer? _silencioTimer;

  String _textoReconhecido = '';
  String _ultimoTermoPendente = '';
  String _ultimaFalaMax = 'Pode falar.';
  MaxAcaoComando? _pendenteAbrir;
  MaxAcaoComando? _pendentePedidoCatalogo;
  ObraAgrupada? _obraEmVisualizacao;
  String _telaAtual = 'home';
  String _abaAtual = 'Início';

  void Function(MaxAcaoComando acao)? onExecutarAcao;
  VoidCallback? onFecharModal;
  static void Function(String comando, dynamic valor)? onControlePlayer;

  static Future<List<Map<String, dynamic>>> buscarNovidadesPerfil({int limit = 3}) async {
    try {
      final cod = Uri.encodeComponent(UsuarioAcessoService.codigoAtual);
      final perf = Uri.encodeComponent(MaxMemoryService.instance.nomeAtual);
      final uri = Uri.parse('${SupabaseService.vpsDbUrl}/max_novidades?codigo=$cod&perfil=$perf&limit=$limit');
      final resp = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        if (data['novidades'] is List) {
          return (data['novidades'] as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
        }
      }
    } catch (_) {}
    return [];
  }

  void definirContextoTela({String? tela, String? aba}) {
    if (tela != null) _telaAtual = tela;
    if (aba != null) _abaAtual = aba;
  }

  void definirObraEmVisualizacao(ObraAgrupada? obra) {
    _obraEmVisualizacao = obra;
    _telaAtual = obra != null ? 'detalhe_obra' : 'home';
  }

  ObraAgrupada? get obraEmVisualizacao => _obraEmVisualizacao;

  final List<Map<String, String>> _historicoDialogo = [];
  List<Map<String, String>> get historicoRecente => List.unmodifiable(
    _historicoDialogo.length > 3
        ? _historicoDialogo.sublist(_historicoDialogo.length - 3)
        : _historicoDialogo,
  );

  bool get ouvindo => _ouvindo;
  bool get processando => _processando;
  bool get falando => _falando;
  String get textoReconhecido => _textoReconhecido;
  String get ultimaFalaMax => _ultimaFalaMax;

  List<ObraAgrupada> _catalogoMemoria = [];
  void atualizarCatalogo(List<ObraAgrupada> catalogo) {
    if (catalogo.isNotEmpty) _catalogoMemoria = List<ObraAgrupada>.from(catalogo);
  }

  String _norm(String t) => SupabaseService.normalizarTexto(t);

  String _limparPrefixoMax(String q) {
    return q.replaceFirst(RegExp(r'^(?:ei\s+|oi\s+|ola\s+)?max\s+'), '').trim();
  }

  // [BLINDADO - SINONIMOS CANAIS E BUSCA VPS FTS5] Mapa de sinonimos de emissoras/canais e busca FTS5 na VPS.
  static const Map<String, String> _sinonimosCanais = {
    'rede globo': 'globo',
    'tv globo': 'globo',
    'emissora globo': 'globo',
    'televisao globo': 'globo',
    'canal globo': 'globo',
    'globoplay': 'globo',
    'globo sp': 'globo',
    'globo rj': 'globo',
    'globo mg': 'globo',
    'rede record': 'record',
    'tv record': 'record',
    'emissora record': 'record',
    'televisao record': 'record',
    'canal record': 'record',
    'record tv': 'record',
    'recordtv': 'record',
    'rede sbt': 'sbt',
    'tv sbt': 'sbt',
    'emissora sbt': 'sbt',
    'televisao sbt': 'sbt',
    'canal sbt': 'sbt',
    'sistema brasileiro de televisao': 'sbt',
    'rede band': 'band',
    'tv band': 'band',
    'emissora band': 'band',
    'televisao band': 'band',
    'canal band': 'band',
    'bandeirantes': 'band',
    'tv bandeirantes': 'band',
    'rede bandeirantes': 'band',
    'rede tv': 'redetv',
    'canal redetv': 'redetv',
    'emissora redetv': 'redetv',
    'tv cultura': 'cultura',
    'rede cultura': 'cultura',
    'emissora cultura': 'cultura',
    'canal cultura': 'cultura',
    'caze tv': 'caze',
    'cazetv': 'caze',
    'canal caze': 'caze',
    'tv caze': 'caze',
    'sport tv': 'sportv',
    'spor tv': 'sportv',
    'canal sportv': 'sportv',
    'tv sportv': 'sportv',
    'canal espn': 'espn',
    'tv espn': 'espn',
    'espn brasil': 'espn',
    'tnt sports': 'tnt',
    'tnt esporte': 'tnt',
    'tnt esportes': 'tnt',
    'canal tnt': 'tnt',
    'hbo max': 'hbo',
    'hbomax': 'hbo',
    'hbo sports': 'hbo',
    'max sports': 'hbo',
    'canal premiere': 'premiere',
    'premiere fc': 'premiere',
    'premiere clube': 'premiere',
    'canal combate': 'combate',
    'ufc combate': 'combate',
    'canal telecine': 'telecine',
    'rede telecine': 'telecine',
    'globo news': 'globonews',
    'canal globonews': 'globonews',
    'cnn brasil': 'cnn',
    'canal cnn': 'cnn',
    'tv cnn': 'cnn',
    'tv jovem pan': 'jovem pan',
    'jovem pan news': 'jovem pan',
  };

  static const Set<String> _canaisPreservados = {
    'tv brasil',
    'canal brasil',
    'canal off',
    'rede brasil',
    'record news',
  };

  String _limparSinonimosCanal(String termoBruto) {
    var t = _norm(termoBruto)
        .replaceAll(RegExp(r'\b(ao\s+vivo|hd|fhd|uhd|sd|4k)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (_canaisPreservados.contains(t)) return t;
    if (_sinonimosCanais.containsKey(t)) return _sinonimosCanais[t]!;
    for (final entry in _sinonimosCanais.entries) {
      if (t == entry.key || t.endsWith(' ${entry.key}') || t.startsWith('${entry.key} ')) {
        return entry.value;
      }
    }
    final limpo = t
        .replaceAll(RegExp(r'^(?:o|a|os|as|no|na|nos|nas)\s+'), '')
        .replaceAll(RegExp(r'^(?:canal|emissora|televisao|rede|tv)\s+(?:da\s+|do\s+|de\s+)?'), '')
        .replaceAll(RegExp(r'\s+(?:canal|emissora|televisao)$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (limpo.length >= 2) {
      return _sinonimosCanais[limpo] ?? limpo;
    }
    return t;
  }

  List<String> _expandirSinonimosBusca(String termoBruto) {
    final canon = _limparSinonimosCanal(termoBruto);
    final orig = _norm(termoBruto);
    final out = <String>[];
    void addTerm(String s) {
      final v = s.trim();
      if (v.length >= 2 && !out.contains(v)) out.add(v);
    }
    addTerm(canon);
    if (canon == 'record') addTerm('recordtv');
    if (canon == 'redetv') addTerm('rede tv');
    if (canon == 'caze') addTerm('cazetv');
    if (canon == 'globonews') addTerm('globo news');
    addTerm(orig);
    return out;
  }

  bool _ehAliasCanalOuTv(String q) {
    final n = _norm(q);
    if (_sinonimosCanais.containsKey(n) || _canaisPreservados.contains(n)) return true;
    final canon = _limparSinonimosCanal(n);
    const canaisBase = {
      'globo', 'record', 'recordtv', 'sbt', 'band', 'redetv', 'cultura',
      'espn', 'sportv', 'premiere', 'combate', 'caze', 'tnt', 'hbo',
      'telecine', 'globonews', 'cnn', 'jovem pan',
    };
    if (canaisBase.contains(canon)) return true;
    return RegExp(r'^(?:canal|tv|rede|emissora|televisao)\s+').hasMatch(n) && canon.length >= 3;
  }

  Map<String, dynamic>? _extrairSerieTempEp(String q) {
    var s = q
        .replaceAll('primeira', '1')
        .replaceAll('segunda', '2')
        .replaceAll('terceira', '3')
        .replaceAll('quarta', '4')
        .replaceAll('quinta', '5')
        .replaceAll('sexta', '6')
        .replaceAll('setima', '7')
        .replaceAll('oitava', '8')
        .replaceAll('nona', '9')
        .replaceAll('decima', '10').replaceAll('primeiro', '1').replaceAll('segundo', '2')
        .replaceAll('terceiro', '3').replaceAll('quarto', '4').replaceAll('quinto', '5')
        .replaceAll('sexto', '6').replaceAll('setimo', '7').replaceAll('oitavo', '8')
        .replaceAll('nono', '9').replaceAll('decimo', '10')
        .replaceAll(RegExp(r'\bum\b'), '1').replaceAll(RegExp(r'\bdois\b'), '2')
        .replaceAll(RegExp(r'\btres\b'), '3').replaceAll(RegExp(r'\bquatro\b'), '4')
        .replaceAll(RegExp(r'\bcinco\b'), '5').replaceAll(RegExp(r'\bseis\b'), '6')
        .replaceAll(RegExp(r'\bsete\b'), '7').replaceAll(RegExp(r'\boito\b'), '8')
        .replaceAll(RegExp(r'\bnove\b'), '9').replaceAll(RegExp(r'\bdez\b'), '10');

    final r1 = RegExp(r'(?:temporada|temp|t)\s*(\d{1,2})\s*(?:episodio|capitulo|ep|e)\s*(\d{1,3})');
    final r2 = RegExp(r'(?:episodio|capitulo|ep)\s*(\d{1,3})\s*(?:da\s+|de\s+)?(\d{1,2})\s*(?:temporada|temp)');
    final r3 = RegExp(r'(?:episodio|capitulo|ep)\s*(\d{1,3})\s*(?:da\s+|de\s+)?(?:temporada|temp|t)\s*(\d{1,2})');
    final r4 = RegExp(r's(\d{1,2})\s*e(\d{1,3})');

    int? temp;
    int? ep;
    RegExpMatch? m = r1.firstMatch(s);
    if (m != null) {
      temp = int.tryParse(m!.group(1)!);
      ep = int.tryParse(m!.group(2)!);
    } else if ((m = r2.firstMatch(s)) != null) {
      ep = int.tryParse(m!.group(1)!);
      temp = int.tryParse(m!.group(2)!);
    } else if ((m = r3.firstMatch(s)) != null) {
      ep = int.tryParse(m!.group(1)!);
      temp = int.tryParse(m!.group(2)!);
    } else if ((m = r4.firstMatch(s)) != null) {
      temp = int.tryParse(m!.group(1)!);
      ep = int.tryParse(m!.group(2)!);
    }
    if (temp == null || ep == null || m == null) return null;

    var titulo = s.replaceRange(m.start, m.end, ' ');
    titulo = titulo
        .replaceFirst(RegExp(r'^(?:eu\s+)?(?:quero\s+ver|quero\s+assistir|abr[ae]|coloc[ae]|poe|ponha|bot[ae]|toc[ae]|rod[ae]|inici[ae]|assistir|ver)\s+'), '')
        .replaceFirst(RegExp(r'^(?:a\s+|o\s+)?(?:serie|anime|desenho)\s+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return {'titulo': titulo, 'temporada': temp, 'episodio': ep};
  }

  Future<ObraAgrupada?> _buscarObraNoCatalogoNuvem(String termoBruto, {bool priorizarCanal = false}) async {
    final apelido = MaxMemoryService.instance.buscarApelidoVoz(termoBruto);
    final termoBase = (apelido != null && apelido.isNotEmpty) ? apelido : termoBruto;
    final candidatos = _expandirSinonimosBusca(termoBase);
    if (candidatos.isEmpty) return null;
    final termoCanonico = candidatos.first;

    final lista = priorizarCanal
        ? [..._catalogoMemoria.where((o) => o.isTvAoVivo), ..._catalogoMemoria.where((o) => !o.isTvAoVivo)]
        : _catalogoMemoria;

    for (final cand in candidatos) {
      for (final o in lista) {
        final nt = _norm(o.titulo);
        if (nt.isNotEmpty && nt == cand) return o;
      }
    }
    for (final cand in candidatos) {
      for (final o in lista) {
        final nt = _norm(o.titulo);
        if (nt.length < 2) continue;
        if (nt.contains(cand) || (cand.length >= 4 && nt.length >= 4 && cand.contains(nt))) return o;
      }
    }

    // [BLINDADO - MAX MIC ESTAVEL E ABERTURA DIRETA] Prioriza lista M3U pessoal para canais e garante entrega do objeto ObraAgrupada.
    if (priorizarCanal) {
      try {
        final cn = await UsuarioAcessoService.buscarCanaisNuvemPorTermos(candidatos);
        if (cn.isNotEmpty) {
          for (final cand in candidatos) {
            for (final o in cn) {
              if (_norm(o.titulo) == cand) return o;
            }
          }
          for (final cand in candidatos) {
            for (final o in cn) {
              if (_norm(o.titulo).contains(cand)) return o;
            }
          }
          return cn.first;
        }
      } catch (_) {}
    }

    try {
      var vpsRes = await SupabaseService.buscarRapidoVps(
        termoCanonico,
        aba: priorizarCanal ? 'tv' : '',
        limit: 20,
      );
      if (vpsRes.isEmpty && priorizarCanal) {
        vpsRes = await SupabaseService.buscarRapidoVps(termoCanonico, limit: 20);
      }
      if (vpsRes.isNotEmpty) {
        if (priorizarCanal) {
          for (final o in vpsRes) {
            if (o.isTvAoVivo && _norm(o.titulo) == termoCanonico) return o;
          }
          for (final o in vpsRes) {
            if (o.isTvAoVivo && _norm(o.titulo).contains(termoCanonico)) return o;
          }
          for (final o in vpsRes) {
            if (o.isTvAoVivo) return o;
          }
        }
        for (final o in vpsRes) {
          if (_norm(o.titulo) == termoCanonico) return o;
        }
        return vpsRes.first;
      }
    } catch (_) {}

    try {
      final res = await SupabaseService.buscarComElencoEDiretores(termoCanonico, const []);
      for (final o in res) {
        if (_norm(o.titulo).length >= 2) return o;
      }
    } catch (_) {}

    if (priorizarCanal) {
      final cm = UsuarioAcessoService.buscarCanalEsportivoNaLista(termoCanonico);
      if (cm != null) return cm;
    }
    return null;
  }
  void _aoTerminarFala() {
    _falando = false;
    notifyListeners();
    final _ufLow = ultimaFalaMax.trim().toLowerCase();
    final _ehErro = _ufLow.contains('pode repetir') || _ufLow.contains('tente novamente') || _ufLow.contains('oscilou') || _ufLow.contains('não ouvi');
    final _perguntou = _ufLow.endsWith('?') && !_ehErro;
    // Sem auto-reabertura automatica para evitar loop de microfone na TV.
    if (_pendenteAbrir != null || _pendentePedidoCatalogo != null || _perguntou) {
      notifyListeners();
    }
  }

  Future<void> inicializar() async {
    if (_inicializado) return;
    await MaxMemoryService.instance.inicializar();
    await PedidosScrapeService.instance.inicializar();
    try {
      await _tts.setLanguage('pt-BR');
      await _tts.setPitch(1.04);
      await _tts.setSpeechRate(0.58);
      await _tts.setVolume(1.0);
      _tts.setStartHandler(() { _falando = true; notifyListeners(); });
      _tts.setCompletionHandler(_aoTerminarFala);
      _tts.setErrorHandler((_) { _falando = false; notifyListeners(); });
    } catch (_) {}
    try {
      _sttPronto = await _stt.initialize(
        onStatus: _onSttStatus,
        onError: _onSttError,
      );
    } catch (_) {
      _sttPronto = false;
    }
    _inicializado = true;
  }

  void _onSttStatus(String st) {
    if ((st == 'done' || st == 'notListening') && _ouvindo) {
      _silencioTimer?.cancel();
      _ouvindo = false;
      notifyListeners();
      final captado = _textoReconhecido.trim();
      if (!_comandoDisparadoNaEscuta && captado.isNotEmpty) {
        _comandoDisparadoNaEscuta = true;
        processarComando(captado);
      }
    }
  }

  void _onSttError(dynamic err) {
    final msg = err.errorMsg.toString().toLowerCase();
    _silencioTimer?.cancel();
    _ouvindo = false;
    if (msg.contains('no_match') || msg.contains('speech_timeout')) {
      final captado = _textoReconhecido.trim();
      if (!_comandoDisparadoNaEscuta && captado.isNotEmpty) {
        _comandoDisparadoNaEscuta = true;
        processarComando(captado);
        return;
      }
      _ultimaFalaMax = 'Não ouvi. Clique no microfone e tente de novo.';
      notifyListeners();
      return;
    }
    // [BLINDADO - SEM LOOP MICROFONE TV] Nunca faz retry em loop que fica piscando o botao na Android TV.
    _ultimaFalaMax = 'Microfone indisponível direto. Use o botão de voz do controle no campo abaixo.';
    notifyListeners();
  }

  Future<void> falar(String texto, {String? audioBase64}) async {
    await inicializar();
    final limpo = texto
        .replaceAll(RegExp(r'rob[oô]\s*scrape?', caseSensitive: false), 'catálogo do CineMax')
        .replaceAll(RegExp(r'roboscrap', caseSensitive: false), 'catálogo do CineMax')
        .replaceAll(RegExp(r'[*_#`~]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    _ultimaFalaMax = limpo;
    notifyListeners();
    try {
      // [BLINDADO - MAX FALA SEM CORTE PLAYER UNICO] Reutiliza unica instancia de Player para economizar RAM.
      await _tts.stop();
      try { await _audioPlayer?.stop(); } catch (_) {}
      String? _b64Neural = (audioBase64 != null && audioBase64.isNotEmpty) ? audioBase64 : _ttsNeuralCache[limpo];
      if ((_b64Neural == null || _b64Neural.isEmpty) && limpo.isNotEmpty) {
        try {
          final _tr = await http.post(
            Uri.parse('${SupabaseService.vpsDbUrl}/max_tts'),
            headers: SupabaseService.vpsHeaders,
            body: jsonEncode({'texto': limpo}),
          ).timeout(const Duration(milliseconds: 5000));
          if (_tr.statusCode == 200) {
            final _td = jsonDecode(utf8.decode(_tr.bodyBytes));
            final _got = (_td is Map ? _td['audio_base64'] : null)?.toString() ?? '';
            if (_got.isNotEmpty) {
              if (_ttsNeuralCache.length > 12) _ttsNeuralCache.remove(_ttsNeuralCache.keys.first);
              _ttsNeuralCache[limpo] = _got;
              _b64Neural = _got;
            }
          }
        } catch (_) {}
      }
      if (_b64Neural != null && _b64Neural.isNotEmpty) {
        final bytes = base64Decode(_b64Neural);
        final file = File('${Directory.systemTemp.path}/max_voz_neural.mp3');
        await file.writeAsBytes(bytes, flush: true);
        _audioIdleTimer?.cancel();
        if (_audioPlayer == null) {
          _audioPlayer = Player();
          _audioCompletedSub = _audioPlayer!.stream.completed.listen((done) {
            if (done && _falando) {
              _aoTerminarFala();
              _agendarDescarteAudioOcioso();
            }
          });
        }
        final p = _audioPlayer!;
        _falando = true;
        notifyListeners();
        await p.open(Media(file.uri.toString()), play: true);
        return;
      }
      await _tts.speak(limpo);
    } catch (e) {
      debugPrint('[MaxTTS] fallback local: $e');
      try { await _tts.speak(limpo); } catch (_) { _falando = false; notifyListeners(); }
    }
  }

  Future<void> pararEscutaSemCortarFala() async {
    _silencioTimer?.cancel();
    if (_ouvindo) {
      try { await _stt.stop(); } catch (_) {}
      _ouvindo = false;
    }
    _processando = false;
    notifyListeners();
  }

  Future<void> pararTudo() async {
    _silencioTimer?.cancel();
    _pendenteAbrir = null;
    _pendentePedidoCatalogo = null;
    if (_ouvindo) {
      try { await _stt.stop(); } catch (_) {}
      _ouvindo = false;
    }
    await _tts.stop();
    await _descartarAudioPlayer();
    _falando = false;
    _processando = false;
    notifyListeners();
  }


  // [BLINDADO - WHISPER UNIVERSAL SMART TV] Ignora SpeechRecognizer bugado do Google TV (TCL 6CK etc.).
  AudioRecorder? _recorderTv;
  Timer? _recTvMaxTimer;
  bool _gravandoWhisperTv = false;

  Future<void> iniciarOuPararEscutaWhisperTv() async {
    await inicializar();
    if (_processando) return;
    if (_gravandoWhisperTv) {
      await _finalizarETranscreverWhisperTv();
      return;
    }
    try {
      if (_falando) {
        try { await _tts.stop(); } catch (_) {}
        await _descartarAudioPlayer();
        _falando = false;
      }
      _recorderTv ??= AudioRecorder();
      final permOk = await _recorderTv!.hasPermission();
      if (!permOk) {
        _ouvindo = false;
        _gravandoWhisperTv = false;
        _ultimaFalaMax = 'Sem permissão de microfone na TV. Use a caixa abaixo ou o controle.';
        notifyListeners();
        return;
      }
      final tmpPath = '${Directory.systemTemp.path}/max_tv_voz.wav';
      try {
        final fOld = File(tmpPath);
        if (await fOld.exists()) await fOld.delete();
      } catch (_) {}
      await _recorderTv!.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: tmpPath,
      );
      _gravandoWhisperTv = true;
      _ouvindo = true;
      _textoReconhecido = '';
      _ultimaFalaMax = 'Ouvindo... aperte OK quando terminar de falar.';
      notifyListeners();
      _recTvMaxTimer?.cancel();
      _recTvMaxTimer = Timer(const Duration(seconds: 6), () {
        if (_gravandoWhisperTv) {
          _finalizarETranscreverWhisperTv();
        }
      });
    } catch (_) {
      _gravandoWhisperTv = false;
      _ouvindo = false;
      _ultimaFalaMax = 'Microfone indisponível nesta TV. Use a caixa de texto abaixo.';
      notifyListeners();
    }
  }

  Future<void> _finalizarETranscreverWhisperTv() async {
    _recTvMaxTimer?.cancel();
    _recTvMaxTimer = null;
    if (!_gravandoWhisperTv) return;
    _gravandoWhisperTv = false;
    _ouvindo = false;
    _processando = true;
    _ultimaFalaMax = 'Entendendo sua fala...';
    notifyListeners();
    String? path;
    try {
      path = await _recorderTv?.stop();
      if (path == null || path.isEmpty) {
        _processando = false;
        _ultimaFalaMax = 'Não captei áudio. Tente de novo ou digite abaixo.';
        notifyListeners();
        return;
      }
      final file = File(path);
      if (!await file.exists()) {
        _processando = false;
        _ultimaFalaMax = 'Áudio não gravado. Tente novamente.';
        notifyListeners();
        return;
      }
      final bytes = await file.readAsBytes();
      try { await file.delete(); } catch (_) {}
      if (bytes.length < 400) {
        _processando = false;
        _ultimaFalaMax = 'Fala muito curta. Tente novamente.';
        notifyListeners();
        return;
      }
      final resp = await http.post(
        Uri.parse('${SupabaseService.vpsDbUrl}/max_stt'),
        headers: {'Content-Type': 'application/json', ...SupabaseService.vpsHeaders},
        body: jsonEncode({'audio_base64': base64Encode(bytes), 'ext': 'wav'}),
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final txt = (data['texto'] ?? '').toString().trim();
        if (txt.isNotEmpty) {
          _textoReconhecido = txt;
          notifyListeners();
          await processarComando(txt);
          return;
        }
      }
      _processando = false;
      _ultimaFalaMax = 'Sem fala detectada (${bytes.length}B, HTTP ${resp.statusCode}).'; // diag TV
      notifyListeners();
    } catch (_) {
      _processando = false;
      _ultimaFalaMax = 'Falha ao enviar áudio. Tente novamente.';
      notifyListeners();
    }
  }

  bool _iniciandoEscuta = false;
  DateTime _ultimoCliqueMic = DateTime.fromMillisecondsSinceEpoch(0);
  int _tentativasAudio = 0;

  // [BLINDADO - CAPTURA NATIVA TV] Usa RecognizerIntent oficial do Android TV (funciona com microfone Bluetooth do controle).
  Future<void> iniciarEscutaNativaTv() async {
    await inicializar();
    if (_falando) {
      await _tts.stop();
      await _descartarAudioPlayer();
      _falando = false;
    }
    _textoReconhecido = '';
    _ouvindo = true;
    notifyListeners();
    try {
      final res = await _vozNativaChannel
          .invokeMethod<String>('capturarVozNativa')
          .timeout(const Duration(seconds: 20), onTimeout: () => '');
      _ouvindo = false;
      notifyListeners();
      final texto = (res ?? '').trim();
      if (texto == 'NO_VOICE_ACTIVITY') {
        _ultimaFalaMax = 'Não ouvi. Toque no microfone para falar novamente.';
        notifyListeners();
        return;
      }
      if (texto.isNotEmpty) {
        _textoReconhecido = texto;
        notifyListeners();
        await processarComando(texto);
      } else {
        _ultimaFalaMax = 'Não ouvi. Aperte OK no microfone e fale novamente.';
        notifyListeners();
      }
    } catch (_) {
      _ouvindo = false;
      notifyListeners();
      _ultimaFalaMax = 'Não foi possível abrir o microfone agora. Toque para tentar de novo.';
      notifyListeners();
    }
  }

  Future<void> iniciarEscuta({bool isRetry = false}) async {
    final agoraMic = DateTime.now();
    if (_iniciandoEscuta || agoraMic.difference(_ultimoCliqueMic).inMilliseconds < 1500) return;
    _ultimoCliqueMic = agoraMic;
    _iniciandoEscuta = true;
    try {
      await inicializar();
      if (!isRetry) _tentativasAudio = 0;
      _silencioTimer?.cancel();
      bool interrompeuAudio = false;
      if (_falando) {
        await _tts.stop();
        await _descartarAudioPlayer();
        _falando = false;
        interrompeuAudio = true;
      }
      if (_ouvindo) {
        try { await _stt.stop(); } catch (_) {}
        _ouvindo = false;
        interrompeuAudio = true;
      }
      if (isRetry) {
        await Future.delayed(const Duration(milliseconds: 550));
      } else if (interrompeuAudio) {
        await Future.delayed(const Duration(milliseconds: 120));
      }

      if (!_sttPronto) {
        try {
          _sttPronto = await _stt.initialize(onStatus: _onSttStatus, onError: _onSttError);
        } catch (_) {
          _sttPronto = false;
        }
      }
      if (!_sttPronto) {
        _ouvindo = false;
        _ultimaFalaMax = 'Microfone indisponível. Verifique a permissão de áudio.';
        notifyListeners();
        return;
      }

      _textoReconhecido = '';
      _comandoDisparadoNaEscuta = false;
      _ouvindo = true;
      notifyListeners();

      // [BLINDADO - CAPTACAO RAPIDA 1.4S] Corte rapido de silencio + debounce para resposta imediata na TV.
      await _stt.listen(
        localeId: 'pt_BR',
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: false,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(seconds: 25),
        onResult: (res) async {
          final txt = res.recognizedWords.trim();
          if (txt.isNotEmpty) {
            _textoReconhecido = txt;
            notifyListeners();
          }
          _silencioTimer?.cancel();
          if (res.finalResult && txt.isNotEmpty && !_comandoDisparadoNaEscuta) {
            _comandoDisparadoNaEscuta = true;
            _ouvindo = false;
            notifyListeners();
            await processarComando(txt);
            return;
          }
          if (txt.isNotEmpty && !_comandoDisparadoNaEscuta) {
            _silencioTimer = Timer(const Duration(milliseconds: 1800), () async {
              if (_comandoDisparadoNaEscuta) return;
              final finalTxt = _textoReconhecido.trim();
              if (finalTxt.isEmpty) return;
              _comandoDisparadoNaEscuta = true;
              _ouvindo = false;
              notifyListeners();
              try { await _stt.stop(); } catch (_) {}
              await processarComando(finalTxt);
            });
          }
        },
      );
    } finally {
      _iniciandoEscuta = false;
    }
  }

  Future<MaxAcaoComando?> _tentarAcaoDiretaLocal(String textoLimpo) async {
    // [BLINDADO - SOMENTE IA VPS V40] IA local totalmente desativada: 100% das decisoes vao para /max_brain na VPS.
    return null;
    final q = _limparPrefixoMax(_norm(textoLimpo));
    if (q.isEmpty) return null;

    if (RegExp(r'^(?:fech[ae]|sair|cancel[ae]|silencio|para|parar|tchau)$').hasMatch(q)) {
      return const MaxAcaoComando(tipo: 'fechar_modal', falaResposta: 'Certo.');
    }

    if (_obraEmVisualizacao != null &&
        RegExp(r'^(?:da\s+play|play|rod[ae]|inici[ae]|reproduz[ae]?|assistir|coloc[ae]\s+pra\s+rodar|toca\s+esse)\s*$').hasMatch(q)) {
      return MaxAcaoComando(
        tipo: 'reproduzir_atual',
        falaResposta: '${_obraEmVisualizacao!.titulo} aberto.',
        titulo: _obraEmVisualizacao!.titulo,
        autoPlay: true,
      );
    }

    final mEpg = RegExp(r'(?:que\s+(?:ta|esta)\s+passando|programacao|passando\s+agora)\s+(?:na|no|em)?\s*(?:canal\s+)?(.+)$').firstMatch(q);
    if (mEpg != null) {
      final nomeCanal = (mEpg.group(1) ?? '').replaceAll(RegExp(r'\b(agora|hoje|neste momento)\b'), '').trim();
      if (nomeCanal.length >= 2) {
        final canal = await _buscarObraNoCatalogoNuvem(nomeCanal, priorizarCanal: true);
        if (canal != null) {
          final sin = canal.sinopse.replaceFirst(RegExp(r'^Ao vivo agora:\s*', caseSensitive: false), '').trim();
          if (sin.isNotEmpty) {
            return MaxAcaoComando(tipo: 'conversa', falaResposta: 'Na ${canal.titulo} agora: $sin.');
          }
          return MaxAcaoComando(tipo: 'conversa', falaResposta: '${canal.titulo} está sem grade de programação no momento.');
        }
      }
    }

    final epInfo = _extrairSerieTempEp(q);
    if (epInfo != null) {
      final tit = (epInfo['titulo'] as String);
      final temp = epInfo['temporada'] as int;
      final ep = epInfo['episodio'] as int;
      ObraAgrupada? achada = tit.length >= 2
          ? await _buscarObraNoCatalogoNuvem(tit)
          : _obraEmVisualizacao;
      if (achada != null) {
        MaxMemoryService.instance.registrarVisualizacao(
          titulo: achada.titulo,
          ehSerie: true,
          temporada: temp,
          episodio: ep,
        );
        return MaxAcaoComando(
          tipo: 'abrir_titulo',
          titulo: achada.titulo,
          tipoObra: achada.categoria,
          temporada: temp,
          episodio: ep,
          autoPlay: true,
          obra: achada,
          falaResposta: '${achada.titulo}, T${temp}E$ep aberto.',
        );
      }
    }

    if (q.contains('sinopse') || q.contains('sobre o que e') || q.contains('historia desse') || q.contains('resumo desse')) {
      ObraAgrupada? alvo;
      final mAlvo = RegExp(r'(?:sinopse|sobre o que e|resumo)\s+(?:do|da|de|desse|deste)?\s*(?:filme|serie|anime)?\s*(.+)$').firstMatch(q);
      final termoAlvo = (mAlvo?.group(1) ?? '').trim();
      final ehAtual = termoAlvo.isEmpty || termoAlvo == 'filme' || termoAlvo == 'serie' || termoAlvo.contains('desse') || termoAlvo.contains('deste') || termoAlvo.contains('esse') || termoAlvo.contains('este');
      if (ehAtual && _obraEmVisualizacao != null) {
        alvo = _obraEmVisualizacao;
      } else if (termoAlvo.length >= 2) {
        alvo = await _buscarObraNoCatalogoNuvem(termoAlvo);
      }
      if (alvo != null) {
        if (alvo.sinopse.trim().isEmpty || alvo.sinopse.trim().length < 15) {
          alvo = await SupabaseService.enriquecerComTmdb(alvo);
        }
        final sin = alvo.sinopse.trim();
        if (sin.isNotEmpty) {
          final curta = sin.length > 220 ? '${sin.substring(0, 220)}...' : sin;
          return MaxAcaoComando(tipo: 'conversa', falaResposta: '${alvo.titulo}: $curta Bom filme, aproveite.');
        }
        return MaxAcaoComando(tipo: 'conversa', falaResposta: '${alvo.titulo} ainda não tem sinopse no TMDB.');
      }
    }

    if (q.contains('nesse estilo') || q.contains('parecido') || q.contains('semelhante') || q.contains('outras opcoes') || q.contains('outros filmes') || q.contains('mesmo ator') || q.contains('pode gostar') || q.contains('recomenda')) {
      if (_obraEmVisualizacao != null) {
        final atual = _obraEmVisualizacao!;
        final genPrincipal = atual.generos.isNotEmpty ? _norm(atual.generos.first) : '';
        final atores = atual.elenco.split(',').map((e) => _norm(e)).where((e) => e.length >= 4).toList();
        final porAtor = <ObraAgrupada>[];
        final porGenero = <ObraAgrupada>[];
        for (final o in _catalogoMemoria) {
          if (o.chaveGrupo == atual.chaveGrupo || o.isTvAoVivo || _norm(o.titulo).length < 2) continue;
          final elO = _norm(o.elenco);
          if (atores.isNotEmpty && atores.any((a) => elO.contains(a))) {
            porAtor.add(o);
          } else if (genPrincipal.isNotEmpty && _norm(o.genero).contains(genPrincipal)) {
            porGenero.add(o);
          }
        }
        porAtor.sort(SupabaseService.compararRelevanciaCatalogo);
        porGenero.sort(SupabaseService.compararRelevanciaCatalogo);
        final picks = [...porAtor.take(2), ...porGenero.take(3)].take(3).toList();
        if (picks.isNotEmpty) {
          final primeiro = picks.first;
          final motivo = porAtor.isNotEmpty ? 'com o mesmo elenco' : 'do mesmo estilo';
          final nomes = picks.map((e) => e.titulo).join(', ');
          _pendenteAbrir = MaxAcaoComando(tipo: 'abrir_titulo', falaResposta: '', titulo: primeiro.titulo);
          return MaxAcaoComando(
            tipo: 'conversa',
            falaResposta: 'Você também pode gostar ($motivo): $nomes. Quer abrir ${primeiro.titulo}?',
            aguardarConfirmacaoAbrir: true,
          );
        }
      }
    }

    const platMap = {'netflix': 'Netflix', 'prime video': 'Prime Video', 'amazon prime': 'Prime Video', 'hbo': 'HBO Max', 'disney': 'Disney+', 'telecine': 'Telecine'};
    for (final entry in platMap.entries) {
      if (q.contains(entry.key) && (q.contains('abre') || q.contains('abra') || q.contains('mostr') || q.contains('catalogo') || q.contains('filmes') || q.contains('series') || q == entry.key)) {
        return MaxAcaoComando(tipo: 'filtrar_streaming', plataforma: entry.value, falaResposta: '${entry.value} aberto.');
      }
    }

    final ehComandoAba = q.contains('aba') || q.contains('pagina') || q.contains('secao') ||
        RegExp(r'^(?:abr[ae]|ir\s+para|vai\s+para|mostr[ae]|ver)\s+(?:os\s+|as\s+|o\s+|a\s+)?(?:inicio|home|filmes|series|esportes?|sports|tv|canais|kids|infantil|animes?|favoritos|pedidos|busca|procurar)$').hasMatch(q);
    if (ehComandoAba) {
      if (q.contains('inicio') || q.contains('home')) return const MaxAcaoComando(tipo: 'ir_inicio', falaResposta: 'Início aberto.');
      if (q.contains('esporte') || q.contains('sport')) return const MaxAcaoComando(tipo: 'ir_sports', falaResposta: 'Sports aberto.');
      if (q.contains('tv') || q.contains('canais')) return const MaxAcaoComando(tipo: 'ir_tv', falaResposta: 'TV ao vivo aberto.');
      if (q.contains('kids') || q.contains('infantil')) return const MaxAcaoComando(tipo: 'ir_kids', falaResposta: 'Kids aberto.');
      if (q.contains('anime')) return const MaxAcaoComando(tipo: 'ir_anime', falaResposta: 'Animes aberto.');
      if (q.contains('serie')) return const MaxAcaoComando(tipo: 'ir_series', falaResposta: 'Séries aberto.');
      if (q.contains('filme')) return const MaxAcaoComando(tipo: 'ir_filmes', falaResposta: 'Filmes aberto.');
      if (q.contains('favorito')) return const MaxAcaoComando(tipo: 'abrir_favoritos', falaResposta: 'Favoritos aberto.');
      if (q.contains('pedido')) return const MaxAcaoComando(tipo: 'abrir_pedidos', falaResposta: 'Pedidos aberto.');
      if (q.contains('busca') || q.contains('procurar')) return const MaxAcaoComando(tipo: 'abrir_busca', falaResposta: 'Busca aberta.');
    }

    final mApelido = RegExp(r'^quando\s+eu\s+(?:falar|disser)\s+(.+?)\s+(?:e|eh|significa|abre)\s+(.+)$').firstMatch(q);
    if (mApelido != null) {
      final falado = (mApelido.group(1) ?? '').trim();
      final alvoTxt = (mApelido.group(2) ?? '').trim();
      if (falado.length >= 2 && alvoTxt.length >= 2) {
        final achada = await _buscarObraNoCatalogoNuvem(alvoTxt);
        final titFinal = achada?.titulo ?? alvoTxt;
        await MaxMemoryService.instance.registrarApelidoVoz(falado, titFinal);
        return MaxAcaoComando(tipo: 'conversa', falaResposta: 'Combinado. Quando você falar $falado, eu abro $titFinal.');
      }
    }

    if (q.contains('tabela') || q.contains('classificacao')) {
      return const MaxAcaoComando(tipo: 'abrir_tabelas', falaResposta: 'Tabelas de futebol abertas.');
    }

    if (q.contains('jogo') || q.contains('partida')) {
      final jogos = await LiveSportsService.instance.buscarJogosPrincipais();
      for (final j in jogos) {
        final casa = _norm(j.timeCasa);
        final fora = _norm(j.timeFora);
        if ((casa.length >= 4 && q.contains(casa)) || (fora.length >= 4 && q.contains(fora))) {
          final canaisSports = _catalogoMemoria.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
          final canal = await UsuarioAcessoService.buscarJogoPorTimesNaLista(j.timeCasa, j.timeFora) ?? LiveSportsService.instance.encontrarCanalParaJogo(j, canaisSports) ?? UsuarioAcessoService.buscarCanalEsportivoNaLista(j.emissora);
          if (canal != null) {
            return MaxAcaoComando(tipo: 'abrir_titulo', titulo: canal.titulo, autoPlay: true, falaResposta: '${j.tituloPartida} aberto em ${canal.titulo}.');
          }
          return MaxAcaoComando(tipo: 'ir_sports', falaResposta: '${j.tituloPartida} (${j.statusTexto}). Sports aberto.');
        }
      }
      if (q.contains('hoje') || q.contains('quais') || q.contains('passando')) {
        if (jogos.isEmpty) {
          return const MaxAcaoComando(tipo: 'conversa', falaResposta: 'Não há jogos listados agora.');
        }
        final resumo = jogos.take(4).map((j) => '${j.tituloPartida} (${j.statusTexto})').join(', ');
        return MaxAcaoComando(tipo: 'conversa', falaResposta: 'Jogos de hoje: $resumo.');
      }
    }

    final mAbrir = RegExp(
      r'^(?:por\s+favor\s+)?(abr[ae]|coloc[ae]|poe|ponha|bot[ae]|toc[ae]|rod[ae]|inici[ae]|reproduz[ae]?|assistir|ver|quero\s+ver|quero\s+assistir)\s+(?:no\s+|na\s+|o\s+|a\s+|os\s+|as\s+)?(?:(?:canal|tv|rede|emissora|televisao)\s+(?:da\s+|do\s+|de\s+)?|filme\s+|serie\s+|anime\s+|desenho\s+)?(.+)$',
    ).firstMatch(q);
    if (mAbrir != null) {
      final verbo = mAbrir.group(1) ?? '';
      final termoBruto = (mAbrir.group(2) ?? '').trim();
      final termo = _limparSinonimosCanal(termoBruto);
      final querPlay = RegExp(r'^(rod|toc|reproduz|coloc|poe|ponha|bot|inici)').hasMatch(verbo) ||
          _ehAliasCanalOuTv(termoBruto) ||
          _ehAliasCanalOuTv(q);
      if (termo.length >= 2) {
        final achada = await _buscarObraNoCatalogoNuvem(termoBruto, priorizarCanal: querPlay);
        if (achada != null) {
          MaxMemoryService.instance.registrarVisualizacao(
            titulo: achada.titulo,
            ehSerie: achada.categoria.toLowerCase().contains('série') || achada.categoria.toLowerCase().contains('serie'),
          );
          final label = achada.isTvAoVivo ? 'Canal ${achada.titulo} aberto.' : '${achada.titulo} aberto.';
          return MaxAcaoComando(
            tipo: 'abrir_titulo',
            falaResposta: label,
            titulo: achada.titulo,
            tipoObra: achada.categoria,
            obra: achada,
            autoPlay: querPlay || achada.isTvAoVivo,
          );
        }
      }
    }

    if (_ehAliasCanalOuTv(q)) {
      final achada = await _buscarObraNoCatalogoNuvem(q, priorizarCanal: true);
      if (achada != null) {
        return MaxAcaoComando(
          tipo: 'abrir_titulo',
          falaResposta: 'Canal ${achada.titulo} aberto.',
          titulo: achada.titulo,
          tipoObra: achada.categoria,
          obra: achada,
          autoPlay: true,
        );
      }
    }

    if (!q.contains('?') &&
        q.split(' ').length <= 5 &&
        q.length >= 3 &&
        !RegExp(r'\b(quais|qual|quem|onde|como|porque|por que|tem|algum|alguma|recomenda|indica|melhor|melhores|ajuda|ola|oi|bom dia|boa tarde|boa noite)\b').hasMatch(q)) {
      final achada = await _buscarObraNoCatalogoNuvem(q);
      if (achada != null) {
        final nt = _norm(achada.titulo);
        if (nt == q || (q.length >= 4 && (nt.contains(q) || q.contains(nt)))) {
          return MaxAcaoComando(
            tipo: 'abrir_titulo',
            falaResposta: achada.isTvAoVivo ? 'Canal ${achada.titulo} aberto.' : '${achada.titulo} aberto.',
            titulo: achada.titulo,
            tipoObra: achada.categoria,
            obra: achada,
            autoPlay: achada.isTvAoVivo,
          );
        }
      }
    }
    return null;
  }

  void _dispararAcaoEFecharSePreciso(MaxAcaoComando acao) {
    if (acao.tipo == 'fechar_modal') {
      onFecharModal?.call();
      return;
    }
    if (acao.tipo == 'controle_player') {
      onFecharModal?.call();
      onControlePlayer?.call(acao.comando ?? '', acao.valor);
      return;
    }
    if (!['conversa', 'solicitar_adicao'].contains(acao.tipo)) {
      onFecharModal?.call();
      onExecutarAcao?.call(acao);
    }
  }

  Future<void> processarComando(String falaUsuario) async {
    await inicializar();
    _silencioTimer?.cancel();
    _processando = true;
    notifyListeners();
    try {
      final textoLimpo = falaUsuario.trim();
      final confirmouSim = RegExp(r'^(sim|pode|pedir|pede|envia|manda|coloca|bota|abre|quero|por favor|claro|adiciona)', caseSensitive: false).hasMatch(textoLimpo);

      if (false && _pendentePedidoCatalogo != null) {
        final ped = _pendentePedidoCatalogo!;
        _pendentePedidoCatalogo = null;
        if (confirmouSim && (ped.titulo ?? '').isNotEmpty) {
          await PedidosScrapeService.instance.enviarPedido(titulo: ped.titulo!, tipo: ped.tipoObra ?? 'Filme/Série', observacao: 'Pedido feito por voz para a Max');
          await falar('Pedido de ${ped.titulo} enviado.');
          return;
        }
      }
      if (false && _pendenteAbrir != null) {
        final abr = _pendenteAbrir!;
        final termoOrig = _ultimoTermoPendente;
        _pendenteAbrir = null;
        _ultimoTermoPendente = '';
        if (confirmouSim && (abr.titulo ?? '').isNotEmpty) {
          if (termoOrig.length >= 3 && _norm(termoOrig) != _norm(abr.titulo!)) {
            unawaited(MaxMemoryService.instance.registrarApelidoVoz(termoOrig, abr.titulo!));
          }
          final acaoExec = MaxAcaoComando(
            tipo: 'abrir_titulo',
            falaResposta: '${abr.titulo} aberto.',
            titulo: abr.titulo,
            tipoObra: abr.tipoObra,
            temporada: abr.temporada,
            episodio: abr.episodio,
            autoPlay: abr.autoPlay,
            obra: abr.obra,
          );
          _dispararAcaoEFecharSePreciso(acaoExec);
          unawaited(falar(acaoExec.falaResposta));
          return;
        }
      }

      _historicoDialogo.add({'role': 'user', 'content': textoLimpo});
      if (_historicoDialogo.length > 8) _historicoDialogo.removeRange(0, _historicoDialogo.length - 8);

      final acaoLocal = await _tentarAcaoDiretaLocal(textoLimpo);
      if (acaoLocal != null) {
        _historicoDialogo.add({'role': 'assistant', 'content': acaoLocal.falaResposta});
        _dispararAcaoEFecharSePreciso(acaoLocal);
        if (acaoLocal.tipo != 'fechar_modal') {
          unawaited(falar(acaoLocal.falaResposta));
        }
        return;
      }

      const stops = {'tem','algum','alguma','filme','filmes','serie','series','para','com','sobre','qual','quais','quero','pode','onde','passa','esta','esse','essa','isso','max','voce','uma','uns'};
      final pvs = _norm(textoLimpo).split(' ').where((w) => w.length >= 3 && !stops.contains(w)).toList();
      final rel = <ObraAgrupada>[];
      if (pvs.isNotEmpty) {
        for (final o in _catalogoMemoria) {
          final txt = _norm('${o.titulo} ${o.genero} ${o.elenco} ${o.diretor} ${o.ano}');
          if (pvs.any((w) => txt.contains(w))) rel.add(o);
          if (rel.length >= 20) break;
        }
        if (rel.length < 3 && pvs.isNotEmpty) {
          try { rel.addAll((await SupabaseService.buscarRapidoVps(pvs.take(3).join(' '), limit: 10)).take(8)); } catch (_) {}
        }
      }
      final baseAm = (rel.isNotEmpty ? rel : _catalogoMemoria.take(15)).take(20);
      final amostraEnxuta = baseAm.map((o) => {'titulo': o.titulo, 'categoria': o.categoria, if (o.genero.isNotEmpty) 'genero': o.genero, if (o.tmdbId != null) 'tmdb_id': o.tmdbId}).toList();
      final payloadJson = jsonEncode({
          'mensagem': textoLimpo,
          'perfil': MaxMemoryService.instance.nomeAtual,
          'codigo_acesso': UsuarioAcessoService.codigoAtual,
          'sem_tts': true,
          'kids': MaxMemoryService.instance.modoKidsAtivo,
          'modo_livre': false,
          'estilo': 'curto_e_direto',
          'pesquisa_web_ativa': false,
          'historico': _historicoDialogo,
          'tela_atual': _telaAtual,
          'aba_atual': _abaAtual,
          'mapa_app': 'Abas: Início, Filmes, Séries, Animes, Kids, TV, Sports, Tabelas, Favoritos, Pedidos. Streamings: Netflix, Prime Video, HBO Max, Disney+, Telecine.',
          'contexto_memoria': MaxMemoryService.instance.montarResumoContextoIA(),
          'catalogo_disponivel': amostraEnxuta,
          if (_obraEmVisualizacao != null)
            'obra_atual': {
              'titulo': _obraEmVisualizacao!.titulo,
              'categoria': _obraEmVisualizacao!.categoria,
              'ano': _obraEmVisualizacao!.ano,
              'genero': _obraEmVisualizacao!.genero,
              'nota_imdb': _obraEmVisualizacao!.notaImdb,
              'sinopse': _obraEmVisualizacao!.sinopse,
              'diretor': _obraEmVisualizacao!.diretor,
              'elenco': _obraEmVisualizacao!.elenco,
              if (_obraEmVisualizacao!.tmdbId != null) 'tmdb_id': _obraEmVisualizacao!.tmdbId,
            },
      });
      // Cache rapido apenas para perguntas sem obra em aberto e sem pedido
      final podeUsarCache = _obraEmVisualizacao == null && textoLimpo.length >= 6 && _historicoDialogo.length <= 2;
      if (podeUsarCache) {
        final cached = MaxMemoryService.instance.buscarCacheResposta(textoLimpo);
        if (cached != null && cached.isNotEmpty) {
          try {
            final dataC = jsonDecode(cached) as Map<String, dynamic>;
            final acaoC = MaxAcaoComando.fromJson(dataC);
            if (acaoC.tipo == 'conversa' && acaoC.falaResposta.isNotEmpty) {
              _historicoDialogo.add({'role': 'assistant', 'content': acaoC.falaResposta});
              unawaited(falar(acaoC.falaResposta));
              return;
            }
          } catch (_) {}
        }
      }
      http.Response? resp;
      try {
        final vpsResp = await http.post(
          Uri.parse(_vpsBrainUrl),
          headers: {'Content-Type': 'application/json'},
          body: payloadJson,
        ).timeout(const Duration(seconds: 12));
        if (vpsResp.statusCode == 200) {
          resp = vpsResp;
        }
      } catch (_) {}



      if (resp != null && resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final acao = MaxAcaoComando.fromJson(data);
        _historicoDialogo.add({'role': 'assistant', 'content': acao.falaResposta});
        if ((acao.aguardarConfirmacaoPedido || acao.tipo == 'solicitar_adicao') && (acao.titulo ?? '').isNotEmpty) {
          final achadaNuvem = await _buscarObraNoCatalogoNuvem(acao.titulo!);
          if (achadaNuvem != null) {
            final acaoCorrigida = MaxAcaoComando(tipo: 'abrir_titulo', falaResposta: '${achadaNuvem.titulo} aberto.', titulo: achadaNuvem.titulo, tipoObra: achadaNuvem.categoria, obra: achadaNuvem);
            _historicoDialogo.add({'role': 'assistant', 'content': acaoCorrigida.falaResposta});
            _dispararAcaoEFecharSePreciso(acaoCorrigida);
            unawaited(falar(acaoCorrigida.falaResposta));
            return;
          }
          _pendentePedidoCatalogo = acao;
        }
        if (acao.aguardarConfirmacaoAbrir && (acao.titulo ?? '').isNotEmpty) {
          _pendenteAbrir = acao;
          _ultimoTermoPendente = textoLimpo;
        }
        if (podeUsarCache && acao.tipo == 'conversa' && acao.falaResposta.isNotEmpty && !acao.aguardarConfirmacaoAbrir && !acao.aguardarConfirmacaoPedido) {
          unawaited(MaxMemoryService.instance.salvarCacheResposta(textoLimpo, jsonEncode(data)));
        }
        _dispararAcaoEFecharSePreciso(acao);
        unawaited(falar(acao.falaResposta, audioBase64: acao.audioBase64));
      } else {
        await falar('Sem conexão agora. Tente novamente.');
      }
    } catch (_) {
      await falar('A conexão oscilou. Pode repetir?');
    } finally {
      _processando = false;
      notifyListeners();
    }
  }

  Future<void> _descartarAudioPlayer() async {
    final p = _audioPlayer;
    _audioPlayer = null;
    if (p != null) {
      try { await p.stop(); await p.dispose(); } catch (_) {}
    }
  }
}
