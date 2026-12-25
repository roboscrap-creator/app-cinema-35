// [BLINDADO - IA MAX V3.5] NAO ALTERAR ESTE ARQUIVO SEM AUTORIZACAO EXPRESSA DO PROPRIETARIO.
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'supabase_service.dart';

class MaxPerfilUsuario {
  final String nome;
  final bool infantil;
  final String avatarId;
  final String? ultimaSerie;
  final int ultimaTemporada;
  final int ultimoEpisodio;
  final List<String> historicoRecente;
  final List<String> preferenciasAprendidas;
  final Map<String, dynamic> legendaPrefs;

  const MaxPerfilUsuario({
    required this.nome,
    this.infantil = false,
    this.avatarId = 'geral_pipoca',
    this.ultimaSerie,
    this.ultimaTemporada = 1,
    this.ultimoEpisodio = 1,
    this.historicoRecente = const [],
    this.preferenciasAprendidas = const [],
    this.legendaPrefs = const {},
  });

  MaxPerfilUsuario copyWith({
    String? nome,
    bool? infantil,
    String? avatarId,
    String? ultimaSerie,
    int? ultimaTemporada,
    int? ultimoEpisodio,
    List<String>? historicoRecente,
    List<String>? preferenciasAprendidas,
    Map<String, dynamic>? legendaPrefs,
  }) {
    return MaxPerfilUsuario(
      nome: nome ?? this.nome,
      infantil: infantil ?? this.infantil,
      avatarId: avatarId ?? this.avatarId,
      ultimaSerie: ultimaSerie ?? this.ultimaSerie,
      ultimaTemporada: ultimaTemporada ?? this.ultimaTemporada,
      ultimoEpisodio: ultimoEpisodio ?? this.ultimoEpisodio,
      historicoRecente: historicoRecente ?? this.historicoRecente,
      preferenciasAprendidas: preferenciasAprendidas ?? this.preferenciasAprendidas,
      legendaPrefs: legendaPrefs ?? this.legendaPrefs,
    );
  }

  Map<String, dynamic> toJson() => {
        'nome': nome,
        'infantil': infantil,
        'avatarId': avatarId,
        'ultimaSerie': ultimaSerie,
        'ultimaTemporada': ultimaTemporada,
        'ultimoEpisodio': ultimoEpisodio,
        'historicoRecente': historicoRecente,
        'preferenciasAprendidas': preferenciasAprendidas,
        'legendaPrefs': legendaPrefs,
      };

  factory MaxPerfilUsuario.fromJson(Map<String, dynamic> json) {
    return MaxPerfilUsuario(
      nome: (json['nome'] ?? 'Geral').toString(),
      infantil: json['infantil'] == true,
      avatarId: (json['avatarId'] ?? (json['infantil'] == true ? 'desenho_estrela' : 'geral_pipoca')).toString(),
      ultimaSerie: json['ultimaSerie']?.toString(),
      ultimaTemporada: (json['ultimaTemporada'] is int) ? json['ultimaTemporada'] : 1,
      ultimoEpisodio: (json['ultimoEpisodio'] is int) ? json['ultimoEpisodio'] : 1,
      historicoRecente: (json['historicoRecente'] is List)
          ? List<String>.from(json['historicoRecente'].map((e) => e.toString()))
          : const [],
      preferenciasAprendidas: (json['preferenciasAprendidas'] is List)
          ? List<String>.from(json['preferenciasAprendidas'].map((e) => e.toString()))
          : const [],
      legendaPrefs: (json['legendaPrefs'] is Map)
          ? Map<String, dynamic>.from(json['legendaPrefs'] as Map)
          : const {},
    );
  }
}

class MaxMemoryService {
  static const String _kPerfisKey = 'cinemax_max_perfis_v2';
  static const String _kPerfilAtivoKey = 'cinemax_max_perfil_ativo_v2';
  static const String _kAprendizadoAppKey = 'cinemax_max_aprendizado_v2';
  static const String _kApelidosVozKey = 'cinemax_max_apelidos_voz_v1';
  static const String _kCacheRespostasKey = 'cinemax_max_cache_respostas_v1';

  static final MaxMemoryService instance = MaxMemoryService._();
  MaxMemoryService._();

  final Map<String, MaxPerfilUsuario> _perfis = {};
  String _perfilAtivo = '';
  List<String> _catalogoConhecido = [];
  List<String> _fatosAprendidos = [];
  Map<String, String> _apelidosVoz = {};
  Map<String, String> _cacheRespostas = {};
  bool _carregado = false;

  Future<void> inicializar() async {
    if (_carregado) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kPerfisKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        decoded.forEach((key, value) {
          if (value is Map<String, dynamic>) {
            _perfis[key] = MaxPerfilUsuario.fromJson(value);
          }
        });
      } catch (_) {}
    }

    if (!_perfis.containsKey('geral')) {
      _perfis['geral'] = const MaxPerfilUsuario(
        nome: 'Geral',
        infantil: false,
        avatarId: 'geral_pipoca',
      );
    }

    _perfilAtivo = prefs.getString(_kPerfilAtivoKey) ?? 'Geral';
    _fatosAprendidos = prefs.getStringList(_kAprendizadoAppKey) ?? [];

    try {
      final rawApelidos = prefs.getString(_kApelidosVozKey);
      if (rawApelidos != null) _apelidosVoz = Map<String, String>.from(jsonDecode(rawApelidos) as Map);
    } catch (_) {}

    try {
      final rawCache = prefs.getString(_kCacheRespostasKey);
      if (rawCache != null) _cacheRespostas = Map<String, String>.from(jsonDecode(rawCache) as Map);
    } catch (_) {}

    _carregado = true;
    await _carregarPerfisDaNuvem();
    _deduplicarPerfis();
    await _salvar();
    _sincronizarCerebroGlobalSupabase();
  }

  static const int maxPerfisPorConta = 4;

  String _chaveNormPerfil(String nome) {
    return SupabaseService.normalizarTexto(nome.trim()).replaceAll(RegExp(r'\s+'), ' ');
  }

  void _deduplicarPerfis() {
    final mapaLimpo = <String, MaxPerfilUsuario>{};
    for (final p in _perfis.values) {
      final nomeLimpo = p.nome.trim();
      if (nomeLimpo.isEmpty) continue;
      final ch = _chaveNormPerfil(nomeLimpo);
      if (ch.isEmpty) continue;
      final atual = mapaLimpo[ch];
      final scoreNovo = p.historicoRecente.length * 10 + p.preferenciasAprendidas.length + (p.avatarId != 'geral_pipoca' ? 5 : 0);
      final scoreAtual = atual == null ? -1 : (atual.historicoRecente.length * 10 + atual.preferenciasAprendidas.length + (atual.avatarId != 'geral_pipoca' ? 5 : 0));
      if (atual == null || scoreNovo > scoreAtual) {
        mapaLimpo[ch] = p.copyWith(nome: ch == 'geral' ? 'Geral' : nomeLimpo);
      }
    }
    if (!mapaLimpo.containsKey('geral')) {
      mapaLimpo['geral'] = const MaxPerfilUsuario(nome: 'Geral', infantil: false, avatarId: 'geral_pipoca');
    }
    if (mapaLimpo.length > maxPerfisPorConta) {
      final ordenados = mapaLimpo.entries.toList()
        ..sort((a, b) {
          if (a.key == 'geral') return -1;
          if (b.key == 'geral') return 1;
          final sa = a.value.historicoRecente.length * 10 + a.value.preferenciasAprendidas.length;
          final sb = b.value.historicoRecente.length * 10 + b.value.preferenciasAprendidas.length;
          return sb.compareTo(sa);
        });
      mapaLimpo
        ..clear()
        ..addEntries(ordenados.take(maxPerfisPorConta));
    }
    _perfis
      ..clear()
      ..addAll(mapaLimpo);
  }

  Future<void> recarregarDaNuvem() async {
    _carregado = true;
    await _carregarPerfisDaNuvem();
    _deduplicarPerfis();
    await _salvar();
  }

  List<MaxPerfilUsuario> get perfis {
    _deduplicarPerfis();
    final lista = _perfis.values.toList();
    lista.sort((a, b) {
      if (a.nome.toLowerCase() == 'geral') return -1;
      if (b.nome.toLowerCase() == 'geral') return 1;
      return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
    });
    return lista;
  }

  MaxPerfilUsuario? get perfilAtual {
    if (_perfilAtivo.isEmpty) return _perfis['geral'];
    return _perfis[_perfilAtivo.toLowerCase()] ?? _perfis['geral'];
  }

  String get nomeAtual => perfilAtual?.nome ?? 'Geral';
  bool get modoKidsAtivo => perfilAtual?.infantil == true;

  void atualizarConhecimentoCatalogo(List<String> resumosTitulos) {
    _catalogoConhecido = resumosTitulos.take(80).toList();
  }

  Future<void> definirPerfilAtivo(String nome, {bool? infantil, String? avatarId}) async {
    await inicializar();
    final limpo = nome.trim();
    if (limpo.isEmpty) return;
    final chave = _chaveNormPerfil(limpo);
    final existente = _perfis[chave];
    if (existente == null && _perfis.length >= maxPerfisPorConta) return;
    _perfis[chave] = (existente ?? MaxPerfilUsuario(nome: limpo)).copyWith(
      nome: limpo,
      infantil: infantil ?? existente?.infantil ?? false,
      avatarId: avatarId ?? existente?.avatarId ?? ((infantil == true) ? 'desenho_estrela' : 'geral_pipoca'),
    );
    _perfilAtivo = limpo;
    await _salvar();
    _enviarPerfilSupabase(_perfis[chave]!);
  }

  Future<void> editarPerfil({
    required String nomeAntigo,
    required String novoNome,
    required bool infantil,
    required String avatarId,
  }) async {
    await inicializar();
    final limpoNovo = novoNome.trim();
    if (limpoNovo.isEmpty) return;
    final chAntiga = nomeAntigo.trim().toLowerCase();
    final chNova = limpoNovo.toLowerCase();
    final existente = _perfis[chAntiga] ?? MaxPerfilUsuario(nome: limpoNovo);

    if (chAntiga != chNova && chAntiga != 'geral') {
      _perfis.remove(chAntiga);
      _removerPerfilSupabase(chAntiga);
    }

    _perfis[chNova] = existente.copyWith(
      nome: chAntiga == 'geral' ? 'Geral' : limpoNovo,
      infantil: infantil,
      avatarId: avatarId,
    );

    if (_perfilAtivo.toLowerCase() == chAntiga) {
      _perfilAtivo = _perfis[chNova]!.nome;
    }
    await _salvar();
    _enviarPerfilSupabase(_perfis[chNova]!);
  }

  Future<void> excluirPerfil(String nome) async {
    await inicializar();
    final ch = nome.trim().toLowerCase();
    if (ch.isEmpty || ch == 'geral') return;
    _perfis.remove(ch);
    if (_perfilAtivo.toLowerCase() == ch) {
      _perfilAtivo = 'Geral';
    }
    await _salvar();
    await _removerPerfilSupabase(ch);
  }

  Future<void> _removerPerfilSupabase(String chavePerfil) async {
    try {
      final dev = await SupabaseService.getContaIdSync();
      final full = '${dev}_$chavePerfil';
      await http.delete(
        Uri.parse('${SupabaseService.vpsDbUrl}/kv/max_perfis_usuario?nome_chave=${Uri.encodeComponent(full)}'),
        headers: SupabaseService.vpsHeaders,
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Map<String, dynamic> get legendaPrefsAtual =>
      Map<String, dynamic>.from(perfilAtual?.legendaPrefs ?? const {});

  Future<void> salvarLegendaPrefsPerfil(Map<String, dynamic> prefsLeg) async {
    await inicializar();
    final chave = _chaveNormPerfil(_perfilAtivo.isEmpty ? 'geral' : _perfilAtivo);
    final atual = _perfis[chave] ?? MaxPerfilUsuario(nome: _perfilAtivo.isEmpty ? 'Geral' : _perfilAtivo);
    _perfis[chave] = atual.copyWith(legendaPrefs: Map<String, dynamic>.from(prefsLeg));
    await _salvar();
    _enviarPerfilSupabase(_perfis[chave]!);
  }

  Future<void> registrarAprendizado(String fato) async {
    await inicializar();
    final limpo = fato.trim();
    if (limpo.isEmpty) return;
    _fatosAprendidos.remove(limpo);
    _fatosAprendidos.insert(0, limpo);
    if (_fatosAprendidos.length > 30) _fatosAprendidos = _fatosAprendidos.sublist(0, 30);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kAprendizadoAppKey, _fatosAprendidos);
  }

  String? buscarApelidoVoz(String termoFalado) {
    return _apelidosVoz[SupabaseService.normalizarTexto(termoFalado.trim())];
  }

  Future<void> registrarApelidoVoz(String termoFalado, String tituloReal) async {
    await inicializar();
    final norm = SupabaseService.normalizarTexto(termoFalado.trim());
    if (norm.isEmpty || tituloReal.trim().isEmpty) return;
    _apelidosVoz[norm] = tituloReal.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApelidosVozKey, jsonEncode(_apelidosVoz));
    _gravarConhecimentoGlobal('apelido_voz', norm, tituloReal.trim());
  }

  String? buscarCacheResposta(String pergunta) {
    return _cacheRespostas[SupabaseService.normalizarTexto(pergunta.trim())];
  }

  Future<void> salvarCacheResposta(String pergunta, String jsonResposta) async {
    await inicializar();
    final norm = SupabaseService.normalizarTexto(pergunta.trim());
    if (norm.isEmpty) return;
    _cacheRespostas[norm] = jsonResposta;
    if (_cacheRespostas.length > 80) _cacheRespostas.remove(_cacheRespostas.keys.first);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCacheRespostasKey, jsonEncode(_cacheRespostas));
    _gravarConhecimentoGlobal('cache_ia', norm, jsonResposta);
  }

  Future<void> registrarVisualizacao({
    required String titulo,
    bool ehSerie = false,
    int? temporada,
    int? episodio,
    String? preferenciaNota,
    String? genero,
    String? tipoAudio,
  }) async {
    await inicializar();
    final chave = (_perfilAtivo.isEmpty ? 'geral' : _perfilAtivo.toLowerCase());
    final atual = _perfis[chave] ?? MaxPerfilUsuario(nome: _perfilAtivo.isEmpty ? 'Geral' : _perfilAtivo);
    final lista = List<String>.from(atual.historicoRecente)
      ..removeWhere((e) => e.toLowerCase() == titulo.toLowerCase())
      ..insert(0, titulo);
    if (lista.length > 15) lista.removeRange(15, lista.length);

    final prefsAprendidas = List<String>.from(atual.preferenciasAprendidas);
    if (preferenciaNota != null && preferenciaNota.trim().isNotEmpty) {
      prefsAprendidas.remove(preferenciaNota.trim());
      prefsAprendidas.insert(0, preferenciaNota.trim());
      if (prefsAprendidas.length > 12) prefsAprendidas.removeRange(12, prefsAprendidas.length);
    }
    for (final _tag in [
      if (genero != null && genero.trim().isNotEmpty) 'gosta de ${genero.trim()}',
      if (tipoAudio != null && tipoAudio.trim().isNotEmpty) 'prefere ${tipoAudio.trim()}',
    ]) {
      prefsAprendidas.remove(_tag);
      prefsAprendidas.insert(0, _tag);
    }
    if (prefsAprendidas.length > 12) prefsAprendidas.removeRange(12, prefsAprendidas.length);

    _perfis[chave] = atual.copyWith(
      ultimaSerie: ehSerie ? titulo : atual.ultimaSerie,
      ultimaTemporada: ehSerie ? (temporada ?? atual.ultimaTemporada) : atual.ultimaTemporada,
      ultimoEpisodio: ehSerie ? (episodio ?? atual.ultimoEpisodio) : atual.ultimoEpisodio,
      historicoRecente: lista,
      preferenciasAprendidas: prefsAprendidas,
    );
    await _salvar();
    _enviarPerfilSupabase(_perfis[chave]!);
  }

  String montarResumoContextoIA() {
    final buf = StringBuffer();
    if (_perfilAtivo.isNotEmpty) buf.writeln('Usuário falando agora: $_perfilAtivo (Kids: $modoKidsAtivo).');
    for (final p in _perfis.values) {
      buf.write('- Perfil "${p.nome}" (${p.infantil ? "Infantil" : "Geral"}): ');
      if (p.ultimaSerie != null) buf.write('parou em "${p.ultimaSerie}" T${p.ultimaTemporada}:E${p.ultimoEpisodio}; ');
      if (p.historicoRecente.isNotEmpty) buf.write('viu: ${p.historicoRecente.take(5).join(", ")}; ');
      if (p.preferenciasAprendidas.isNotEmpty) buf.write('gostos: ${p.preferenciasAprendidas.take(4).join(", ")}.');
      buf.writeln();
    }
    if (_fatosAprendidos.isNotEmpty) buf.writeln('Aprendizados: ${_fatosAprendidos.take(10).join(" | ")}');
    if (_catalogoConhecido.isNotEmpty) buf.writeln('Catálogo CineMax: ${_catalogoConhecido.join(" ; ")}');
    return buf.toString();
  }


  Future<void> _carregarPerfisDaNuvem() async {
    try {
      final dev = (await SupabaseService.getContaIdSync()).toLowerCase();
      _perfis.removeWhere((k, _) => k.startsWith('dev_')); // [BLINDADO - ISOLAMENTO PERFIS POR CONTA DEVICE]
      final uri = Uri.parse('${SupabaseService.vpsDbUrl}/kv/max_perfis_usuario?device_id=${Uri.encodeQueryComponent(dev)}');
      final resp = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final encontradosNuvem = <String>{};
        for (final row in (jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>)) {
          if (row is Map && row['dados'] is Map) {
            final full = (row['nome_chave'] ?? '').toString().toLowerCase();
            if (!full.startsWith('${dev}_')) continue;
            final ch = _chaveNormPerfil(full.substring(dev.length + 1));
            if (ch.isNotEmpty) {
              _perfis[ch] = MaxPerfilUsuario.fromJson(Map<String, dynamic>.from(row['dados'] as Map));
              encontradosNuvem.add(ch);
            }
          }
        }
        if (dev.startsWith('cod_')) {
          for (final entry in _perfis.entries) {
            if (!encontradosNuvem.contains(entry.key)) {
              _enviarPerfilSupabase(entry.value);
            }
          }
        }
        await _salvar();
      }
    } catch (_) {}
  }

  Future<void> _sincronizarCerebroGlobalSupabase() async {
    try {
      final uri = Uri.parse('${SupabaseService.vpsDbUrl}/kv/max_cerebro_global');
      final resp = await http.get(uri, headers: SupabaseService.vpsHeaders).timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        for (final row in (jsonDecode(utf8.decode(resp.bodyBytes)) as List<dynamic>)) {
          if (row is Map) {
            final tipo = (row['tipo'] ?? '').toString();
            final ch = (row['chave'] ?? '').toString();
            final val = (row['valor'] ?? '').toString();
            if (tipo == 'apelido_voz' && ch.isNotEmpty && val.isNotEmpty) _apelidosVoz[ch] = val;
            if (tipo == 'cache_ia' && ch.isNotEmpty && val.isNotEmpty) _cacheRespostas[ch] = val;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _gravarConhecimentoGlobal(String tipo, String chave, String valor) async {
    try {
      await http.post(
        Uri.parse('${SupabaseService.vpsDbUrl}/kv/max_cerebro_global'),
        headers: SupabaseService.vpsHeaders,
        body: jsonEncode({'tipo': tipo, 'chave': chave, 'valor': valor, 'atualizado_em': DateTime.now().toIso8601String()}),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Future<void> _enviarPerfilSupabase(MaxPerfilUsuario perfil) async {
    try {
      await http.post(
        Uri.parse('${SupabaseService.vpsDbUrl}/kv/max_perfis_usuario'),
        headers: SupabaseService.vpsHeaders,
        body: jsonEncode({'device_id': (await SupabaseService.getContaIdSync()).toLowerCase(), 'nome_chave': '${(await SupabaseService.getContaIdSync()).toLowerCase()}_${_chaveNormPerfil(perfil.nome)}', 'dados': perfil.toJson(), 'atualizado_em': DateTime.now().toIso8601String()}),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Future<void> _salvar() async {
    final prefs = await SharedPreferences.getInstance();
    final map = <String, dynamic>{};
    _perfis.forEach((k, v) => map[k] = v.toJson());
    await prefs.setString(_kPerfisKey, jsonEncode(map));
    await prefs.setString(_kPerfilAtivoKey, _perfilAtivo);
  }
}
