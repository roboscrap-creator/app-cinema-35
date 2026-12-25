import 'dart:async';
import 'package:flutter/material.dart';
import '../services/max_assistant_service.dart';
import '../services/max_memory_service.dart';

/// Balaozinho discreto de novidades personalizadas por perfil na Home.
/// Nao rouba foco do controle remoto (TV) e respeita nao interromper a navegacao.
class MaxNovidadeBanner {
  static Timer? _timer;
  static OverlayEntry? _entry;
  static DateTime _ultimoAviso = DateTime.fromMillisecondsSinceEpoch(0);
  static int _indice = 0;

  static void agendar(BuildContext context, {Duration atraso = const Duration(seconds: 10)}) {
    _timer?.cancel();
    _timer = Timer(atraso, () {
      if (!context.mounted) return;
      _tentarExibir(context);
    });
  }

  static void cancelar() {
    _timer?.cancel();
    _timer = null;
    try {
      _entry?.remove();
    } catch (_) {}
    _entry = null;
  }

  static Future<void> _tentarExibir(BuildContext context) async {
    final agora = DateTime.now();
    if (agora.difference(_ultimoAviso).inMinutes < 10) return;

    final lista = await MaxAssistantService.buscarNovidadesPerfil(limit: 5);
    if (lista.isEmpty || !context.mounted) return;

    final item = lista[_indice % lista.length];
    _indice++;
    final titulo = (item['titulo'] ?? '').toString().trim();
    if (titulo.isEmpty) return;
    final motivo = (item['motivo_genero'] ?? 'novidade').toString().trim();
    final nome = MaxMemoryService.instance.nomeAtual.trim();
    final saudacao = (nome.isNotEmpty && nome.toLowerCase() != 'geral') ? '$nome, ' : '';
    final textoLinha = motivo == 'novidade'
        ? '${saudacao}novidade no catálogo: $titulo'
        : '${saudacao}novidade de $motivo: $titulo';

    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    _ultimoAviso = agora;
    try {
      _entry?.remove();
    } catch (_) {}

    _entry = OverlayEntry(
      builder: (ctx) => _ToastNovidadeWidget(
        texto: textoLinha,
        onFim: () {
          try {
            _entry?.remove();
          } catch (_) {}
          _entry = null;
        },
      ),
    );
    overlay.insert(_entry!);
  }
}

class _ToastNovidadeWidget extends StatefulWidget {
  final String texto;
  final VoidCallback onFim;
  const _ToastNovidadeWidget({required this.texto, required this.onFim});

  @override
  State<_ToastNovidadeWidget> createState() => _ToastNovidadeWidgetState();
}

class _ToastNovidadeWidgetState extends State<_ToastNovidadeWidget> {
  double _opacidade = 0.0;
  Timer? _tHide;
  Timer? _tRem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _opacidade = 1.0);
    });
    _tHide = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _opacidade = 0.0);
    });
    _tRem = Timer(const Duration(milliseconds: 7600), widget.onFim);
  }

  @override
  void dispose() {
    _tHide?.cancel();
    _tRem?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 22,
      right: 22,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _opacidade,
          duration: const Duration(milliseconds: 450),
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 340),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xE6141418),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xAAF5B82E), width: 1.1),
                boxShadow: const [
                  BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.auto_awesome_rounded, color: Color(0xFFF5B82E), size: 18),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      widget.texto,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
