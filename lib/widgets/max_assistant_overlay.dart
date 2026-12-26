import 'package:flutter/services.dart';
// [BLINDADO - IA MAX V3.5] NAO ALTERAR ESTE ARQUIVO SEM AUTORIZACAO EXPRESSA DO PROPRIETARIO.
import 'package:flutter/material.dart';
import 'cinema_widgets.dart';
import '../services/max_assistant_service.dart';
import '../services/max_memory_service.dart';
import '../services/pedidos_scrape_service.dart';

class MaxMicButton extends StatefulWidget {
  final VoidCallback onPressed;
  const MaxMicButton({super.key, required this.onPressed});

  @override
  State<MaxMicButton> createState() => _MaxMicButtonState();
}

class _MaxMicButtonState extends State<MaxMicButton> {
  bool _focado = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: MaxAssistantService.instance,
      builder: (context, _) {
        final max = MaxAssistantService.instance;
        final ativo = max.ouvindo || max.falando || max.processando;
        return CinemaFocusBox(
          onTap: widget.onPressed,
          borderRadius: 24,
          scaleOnFocus: 1.06,
          onFocusChanged: (f) { if (mounted) setState(() => _focado = f); },
          child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: ativo || _focado
                      ? const [Color(0xFFFFDF73), Color(0xFFF5B82E)]
                      : const [Color(0xFF232838), Color(0xFF151822)],
                ),
                border: Border.all(
                  color: _focado ? Colors.white : const Color(0xFFF5B82E),
                  width: _focado ? 2.2 : 1.2,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    max.ouvindo ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                    size: 18,
                    color: ativo || _focado ? const Color(0xFF0B0D12) : const Color(0xFFF5B82E),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Max',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: ativo || _focado ? const Color(0xFF0B0D12) : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          );
      },
    );
  }
}

class PedidosScreenModal extends StatefulWidget {
  const PedidosScreenModal({super.key});

  static Future<void> abrir(BuildContext context) async {
    await PedidosScrapeService.instance.inicializar();
    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const PedidosScreenModal(),
    );
  }

  @override
  State<PedidosScreenModal> createState() => _PedidosScreenModalState();
}

class _PedidosScreenModalState extends State<PedidosScreenModal> {
  final TextEditingController _tituloCtrl = TextEditingController();
  final FocusNode _fnTituloPedido = FocusNode(onKeyEvent: (n, e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) { n.unfocus(); if (!n.focusInDirection(TraversalDirection.down)) n.nextFocus(); return KeyEventResult.handled; }
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) { n.unfocus(); if (!n.focusInDirection(TraversalDirection.up)) n.previousFocus(); return KeyEventResult.handled; }
    return KeyEventResult.ignored;
  });
  String _tipoSelecionado = 'Filme';
  bool _enviando = false;

  @override
  void dispose() {
    _fnTituloPedido.dispose();
    _tituloCtrl.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) return;
    setState(() => _enviando = true);
    final remotoOk = await PedidosScrapeService.instance.enviarPedido(titulo: titulo, tipo: _tipoSelecionado);
    _tituloCtrl.clear();
    if (mounted) {
      setState(() => _enviando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF1D2230),
          content: Text(
            remotoOk ? 'Pedido "$titulo" enviado para adição ao catálogo do CineMax!' : 'Pedido "$titulo" salvo na lista!',
            style: const TextStyle(color: Color(0xFFFFDF73), fontWeight: FontWeight.w700),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PedidosScrapeService.instance,
      builder: (context, _) {
        final lista = PedidosScrapeService.instance.pedidos;
        return Container(
          height: MediaQuery.of(context).size.height * 0.78,
          margin: const EdgeInsets.all(14),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF10131C),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFF5B82E), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.playlist_add_check_circle_rounded, color: Color(0xFFF5B82E), size: 28),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('Pedidos de Filmes & Séries',
                        style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                  ),
                  CinemaFocusBox(
                    borderRadius: 20,
                    onTap: () => Navigator.pop(context),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(Icons.close_rounded, color: Colors.white70),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tituloCtrl,
                      focusNode: _fnTituloPedido,
                      textInputAction: TextInputAction.send,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: 'Nome do filme, série ou anime...',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF1A1F2E),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      onSubmitted: (_) => _enviar(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButton<String>(
                    value: _tipoSelecionado,
                    dropdownColor: const Color(0xFF1A1F2E),
                    style: const TextStyle(color: Color(0xFFF5B82E), fontWeight: FontWeight.w700),
                    items: const [
                      DropdownMenuItem(value: 'Filme', child: Text('Filme')),
                      DropdownMenuItem(value: 'Série', child: Text('Série')),
                      DropdownMenuItem(value: 'Anime', child: Text('Anime')),
                    ],
                    onChanged: (v) { if (v != null) setState(() => _tipoSelecionado = v); },
                  ),
                  const SizedBox(width: 10),
                  CinemaFocusBox(
                    borderRadius: 10,
                    onTap: _enviando ? null : _enviar,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(color: const Color(0xFFF5B82E), borderRadius: BorderRadius.circular(10)),
                      child: const Text('Pedir', style: TextStyle(color: Color(0xFF0B0D12), fontWeight: FontWeight.w900)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: lista.isEmpty
                    ? const Center(child: Text('Nenhum pedido feito ainda.', style: TextStyle(color: Colors.white54)))
                    : ListView.separated(
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = lista[idx];
                          return ListTile(
                            tileColor: const Color(0xFF171B26),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            leading: const Icon(Icons.movie_filter_rounded, color: Color(0xFFF5B82E)),
                            title: Text(item.titulo, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                            subtitle: Text('${item.tipo} • ${item.solicitadoPor} (${item.dataHora})',
                                style: const TextStyle(color: Colors.white54, fontSize: 11)),
                            trailing: Text(
                              item.enviadoParaScrape ? 'Na fila' : 'Salvo',
                              style: TextStyle(
                                color: item.enviadoParaScrape ? Colors.greenAccent : Colors.amberAccent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// [BLINDADO - MAX AUTO ESCUTA TV] Controle 1-clique limpo na TV: abre ouvindo direto e fecha ao executar acao.
class MaxAssistantModal extends StatefulWidget {
  const MaxAssistantModal({super.key});

  static Future<void> abrir(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const MaxAssistantModal(),
    );
  }

  @override
  State<MaxAssistantModal> createState() => _MaxAssistantModalState();
}

// [BLINDADO - MAX CAMPO TEXTO CONTROLE TV] Foco visivel D-pad e botao enviar compativel com controle TV.
class _MaxAssistantModalState extends State<MaxAssistantModal> {
  final TextEditingController _textoCtrl = TextEditingController();
  final FocusNode _textoFocus = FocusNode(onKeyEvent: (n, e) {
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
    if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.goBack) {
      n.unfocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  });
  bool _textoFocado = false;

  void _syncVozTexto() {
    if (!mounted) return;
    final max = MaxAssistantService.instance;
    final txt = max.textoReconhecido.trim();
    if ((max.ouvindo || max.processando) && txt.isNotEmpty && _textoCtrl.text != txt) {
      _textoCtrl.value = TextEditingValue(text: txt, selection: TextSelection.collapsed(offset: txt.length));
    } else if (!max.ouvindo && !max.processando && txt.isEmpty && _textoCtrl.text.isNotEmpty && !_textoFocado) {
      _textoCtrl.clear();
    }
  }


  @override
  void initState() {
    super.initState();
    _textoFocus.addListener(() {
      if (mounted) setState(() => _textoFocado = _textoFocus.hasFocus);
    });
    MaxAssistantService.instance.addListener(_syncVozTexto); // [BLINDADO - MIC DIGITA NA CAIXA IA MAX]
    MaxAssistantService.instance.onFecharModal = () {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    };
    // [BLINDADO - MAX TV ESTAVEL] Auto-escuta imediata no celular; na TV evita loop de microfone e libera ditado do controle.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && MediaQuery.of(context).size.width < 700) {
        MaxAssistantService.instance.iniciarEscuta();
      }
    });
  }

  @override
  void dispose() {
    MaxAssistantService.instance.onFecharModal = null;
    // [BLINDADO - MAX FALA SEM CORTE PLAYER UNICO] Nao corta fala em andamento ao fechar modal.
    MaxAssistantService.instance.pararEscutaSemCortarFala();
    MaxAssistantService.instance.removeListener(_syncVozTexto);
    _textoFocus.dispose();
    _textoCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ehCelular = MediaQuery.of(context).size.width < 700;
    return AnimatedBuilder(
      animation: MaxAssistantService.instance,
      builder: (context, _) {
        final max = MaxAssistantService.instance;
        final statusTxt = max.ouvindo
            ? 'Ouvindo...'
            : max.processando
                ? 'Pensando...'
                : max.falando
                    ? 'Falando...'
                    : 'Toque OK para falar';
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: Container(
            margin: const EdgeInsets.all(14),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF10141F),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: max.ouvindo ? const Color(0xFFFFDF73) : const Color(0xFFF5B82E),
                width: max.ouvindo ? 2.2 : 1.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CinemaFocusBox(
                      autofocus: true,
                      borderRadius: 28,
                      scaleOnFocus: 1.08,
                      onTap: () {
                        if (max.processando) return;
                        // [BLINDADO - BOTAO MIC NATIVO TV] Na TV usa RecognizerIntent nativo do controle remoto.
                        if (!ehCelular) {
                          max.iniciarOuPararEscutaWhisperTv();
                        } else if (max.ouvindo) {
                          max.pararTudo();
                        } else {
                          max.iniciarEscuta();
                        }
                      },
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: max.ouvindo ? const Color(0xFFE50914) : const Color(0xFFF5B82E),
                        ),
                        child: Icon(
                          max.ouvindo ? Icons.graphic_eq_rounded : Icons.mic_rounded,
                          color: max.ouvindo ? Colors.white : const Color(0xFF0B0D12),
                          size: 26,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Max • $statusTxt',
                            style: const TextStyle(
                              color: Color(0xFFF5B82E),
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            max.textoReconhecido.isNotEmpty
                                ? '"${max.textoReconhecido}"'
                                : max.ultimaFalaMax,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFFFF4D2),
                              fontSize: 14.5,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (max.processando)
                      const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Color(0xFFF5B82E)),
                        ),
                      ),
                  ],
                ),
                if (max.historicoRecente.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141926),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final msg in max.historicoRecente)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Align(
                              alignment: msg['role'] == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 420),
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                decoration: BoxDecoration(
                                  color: msg['role'] == 'user'
                                      ? const Color(0xFF2B2414)
                                      : const Color(0xFF1B2233),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  msg['content'] ?? '',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: msg['role'] == 'user' ? const Color(0xFFFFDF73) : Colors.white70,
                                    fontSize: 11.5,
                                    height: 1.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                // [BLINDADO - CAMPO VOZ CONTROLE TV] Campo acessivel tambem na TV para o botao de voz nativo do controle remoto.
                ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A1F2E),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _textoFocado ? const Color(0xFFFFDF73) : Colors.white12,
                              width: _textoFocado ? 2.2 : 1.0,
                            ),
                          ),
                          child: TextField(
                            controller: _textoCtrl,
                            focusNode: _textoFocus,
                            textInputAction: TextInputAction.send,
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                            decoration: InputDecoration(
                              hintText: ehCelular ? 'Ou digite para a Max...' : 'Selecione aqui para digitar ou usar voz...',
                              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: InputBorder.none,
                            ),
                            onSubmitted: (v) {
                              if (v.trim().isNotEmpty) {
                                _textoCtrl.clear();
                                _textoFocus.unfocus();
                                max.processarComando(v.trim());
                              }
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CinemaFocusBox(
                        borderRadius: 12,
                        scaleOnFocus: 1.08,
                        onTap: () {
                          final v = _textoCtrl.text.trim();
                          if (v.isNotEmpty) {
                            _textoCtrl.clear();
                            _textoFocus.unfocus();
                            max.processarComando(v);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5B82E),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.send_rounded, color: Color(0xFF0B0D12), size: 20),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
