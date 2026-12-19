import 'package:cached_network_image/cached_network_image.dart';
import '../services/vps_ram_service.dart';
import 'package:flutter/material.dart';
import '../models/midia_model.dart';
import '../services/live_sports_service.dart';
import '../services/usuario_acesso_service.dart';

class JogosDoDiaScreen extends StatelessWidget {
  final List<ObraAgrupada> catalogoCompleto;
  final void Function(ObraAgrupada) onAbrirObra;
  const JogosDoDiaScreen({super.key, required this.catalogoCompleto, required this.onAbrirObra});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF12141A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF12141A),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white), onPressed: () => Navigator.of(context).pop()),
        title: const Text('Jogos do Dia', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        actions: [IconButton(tooltip: 'Tabelas', icon: const Icon(Icons.leaderboard_rounded, color: Color(0xFFF5B82E)), onPressed: () => LiveSportsService.abrirModalTabelas(context))],
      ),
      body: JogosDoDiaView(catalogoCompleto: catalogoCompleto, onAbrirObra: onAbrirObra),
    );
  }
}

class JogosDoDiaView extends StatefulWidget {
  final List<ObraAgrupada> catalogoCompleto;
  final void Function(ObraAgrupada) onAbrirObra;
  final List<JogoAoVivoInfo>? jogosIniciais;
  final Future<void> Function()? onRefreshExterno;
  const JogosDoDiaView({super.key, required this.catalogoCompleto, required this.onAbrirObra, this.jogosIniciais, this.onRefreshExterno});

  @override
  State<JogosDoDiaView> createState() => _JogosDoDiaViewState();
}

class _JogosDoDiaViewState extends State<JogosDoDiaView> {
  List<JogoAoVivoInfo> _jogos = [];
  bool _carregando = true;

  @override
  void initState() {
    super.initState();
    if (widget.jogosIniciais != null && widget.jogosIniciais!.isNotEmpty) {
      _jogos = widget.jogosIniciais!; _carregando = false;
    } else { _carregar(); }
  }

  Future<void> _carregar({bool forcar = false}) async {
    try {
      final lista = await LiveSportsService.instance.buscarJogosPrincipais(forcar: forcar);
      if (mounted) setState(() { _jogos = lista; _carregando = false; });
    } catch (_) { if (mounted) setState(() => _carregando = false); }
  }

  Future<void> _abrirJogo(JogoAoVivoInfo jogo) async {
    final cj = await UsuarioAcessoService.buscarJogoPorTimesNaLista(jogo.timeCasa, jogo.timeFora);
    if (!mounted) return;
    if (cj != null) { widget.onAbrirObra(cj); return; }
    final canalM3u = jogo.canalExato.trim().isNotEmpty ? UsuarioAcessoService.buscarCanalEsportivoNaLista(jogo.canalExato) : UsuarioAcessoService.buscarCanalEsportivoNaLista(jogo.emissora);
    final canaisSports = widget.catalogoCompleto.where(LiveSportsService.ehCanalEsportivoAoVivo).toList();
    final canalCat = LiveSportsService.instance.encontrarCanalParaJogo(jogo, canaisSports);
    final canal = (canalCat != null && canalCat.fontes.isNotEmpty) ? canalCat : (canalM3u ?? canalCat);
    if (canal != null) { widget.onAbrirObra(canal); return; }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Canal para ${jogo.timeCasa} x ${jogo.timeFora} (${jogo.emissora}) não encontrado na sua lista M3U.'), backgroundColor: const Color(0xFFE50914)));
  }

  String _dtStr(JogoAoVivoInfo j) {
    final dt = j.dataHora;
    if (dt == null) return j.statusTexto.isNotEmpty ? j.statusTexto : 'HOJE';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}  ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _escudo(String url) {
    final fb = Container(width: 48, height: 48, decoration: const BoxDecoration(color: Color(0xFF2B2F3A), shape: BoxShape.circle), child: const Icon(Icons.sports_soccer_rounded, color: Colors.white38, size: 28));
    if (url.trim().isEmpty) return fb;
    return CachedNetworkImage(imageUrl: VpsRamService.imgProxy(url.trim()), width: 48, height: 48, memCacheWidth: 64, maxWidthDiskCache: 64, fit: BoxFit.contain, errorWidget: (_, __, ___) => fb);
  }

  @override
  Widget build(BuildContext context) {
    if (_carregando) return const Center(child: CircularProgressIndicator(color: Color(0xFFF5B82E)));
    if (_jogos.isEmpty) return Center(child: TextButton(onPressed: () => _carregar(forcar: true), child: const Text('Nenhum jogo hoje. Toque para atualizar', style: TextStyle(color: Color(0xFFF5B82E)))));
    return RefreshIndicator(
      color: const Color(0xFFF5B82E),
      onRefresh: () async { if (widget.onRefreshExterno != null) await widget.onRefreshExterno!(); await _carregar(forcar: true); },
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
        itemCount: _jogos.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (ctx, idx) {
          final j = _jogos[idx];
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            focusColor: const Color(0x33F5B82E),
            onTap: () => _abrirJogo(j),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              decoration: BoxDecoration(color: const Color(0xFF1F222A), borderRadius: BorderRadius.circular(12), border: Border.all(color: j.aoVivo ? const Color(0xFFE50914) : const Color(0xFF2B2F3A), width: j.aoVivo ? 1.2 : 1)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(j.campeonato, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w500))),
                  if (j.aoVivo) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: const Color(0xFFE50914), borderRadius: BorderRadius.circular(6)), child: Text(j.statusTexto.isNotEmpty ? j.statusTexto : 'AO VIVO', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))
                  else if (j.emissora.isNotEmpty && j.emissora != 'Jogos do Dia') Text(j.emissora, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Column(children: [_escudo(j.escudoCasa), const SizedBox(height: 8), Text(j.timeCasa, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13))])),
                  SizedBox(width: 110, child: Column(children: [Text(j.aoVivo ? 'AO VIVO' : _dtStr(j), style: TextStyle(color: j.aoVivo ? const Color(0xFFE50914) : const Color(0xFFD99B26), fontSize: 12.5, fontWeight: FontWeight.w600)), const SizedBox(height: 8), Text(j.aoVivo ? '${j.placarCasa} x ${j.placarFora}' : 'VS', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold))])),
                  Expanded(child: Column(children: [_escudo(j.escudoFora), const SizedBox(height: 8), Text(j.timeFora, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 13))])),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }
}
