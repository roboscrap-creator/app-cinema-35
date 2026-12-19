import '../services/vps_ram_service.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/midia_model.dart';
import '../services/supabase_service.dart';

class CinemaLogoWidget extends StatelessWidget {
  final double height;
  final double width;

  const CinemaLogoWidget({
    super.key,
    this.height = 40,
    this.width = 152,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1D2230),
            Color(0xFF0D1017),
          ],
        ),
        border: Border.all(
          color: const Color(0xFFF5B82E).withOpacity(0.55),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF5B82E).withOpacity(0.16),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: height * 0.64,
            height: height * 0.64,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFDF73), Color(0xFFF5B82E), Color(0xFFC98A12)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF5B82E).withOpacity(0.45),
                  blurRadius: 8,
                ),
              ],
            ),
            child: Icon(
              Icons.play_arrow_rounded,
              color: const Color(0xFF0B0D12),
              size: height * 0.48,
            ),
          ),
          const SizedBox(width: 8),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: 'Cine',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: height * 0.48,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
                TextSpan(
                  text: 'MAX',
                  style: TextStyle(
                    color: const Color(0xFFF5B82E),
                    fontSize: height * 0.48,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class TopIconeComTooltip extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const TopIconeComTooltip({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  State<TopIconeComTooltip> createState() => _TopIconeComTooltipState();
}

class _TopIconeComTooltipState extends State<TopIconeComTooltip> {
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;
  bool _focado = false;
  Timer? _timer;

  void _removerOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _mostrarOverlay() {
    _removerOverlay();
    _timer?.cancel();
    if (!mounted) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _overlayEntry = OverlayEntry(
      builder: (_) => Positioned(
        width: 190,
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.bottomCenter,
          followerAnchor: Alignment.topCenter,
          offset: const Offset(0, 6),
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141821).withOpacity(0.98),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFF5B82E).withOpacity(0.85)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 4)),
                    ],
                  ),
                  child: Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_overlayEntry!);
    _timer = Timer(const Duration(seconds: 2), () {
      if (mounted) _removerOverlay();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _removerOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: CinemaFocusBox(
        onTap: widget.onPressed,
        borderRadius: 24,
        scaleOnFocus: 1.12,
        onFocusChanged: (hasFocus) {
          if (mounted) setState(() => _focado = hasFocus);
          if (hasFocus) {
            _mostrarOverlay();
          } else {
            _removerOverlay();
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: _focado
                ? const Color(0xFFF5B82E).withOpacity(0.24)
                : Colors.white.withOpacity(0.08),
            shape: BoxShape.circle,
          ),
          child: Icon(
            widget.icon,
            size: 20,
            color: _focado ? const Color(0xFFF5B82E) : Colors.white,
          ),
        ),
      ),
    );
  }
}

class TvPosterCard extends StatefulWidget {
  final ObraAgrupada obra;
  final VoidCallback onTap;
  final double width;
  final double height;
  final int? rankNumero;
  final double? progresso;
  final bool selecionadoEdicao;
  final bool modoEdicao;
  final VoidCallback? onFocused;

  const TvPosterCard({
    super.key,
    required this.obra,
    required this.onTap,
    this.width = 148,
    this.height = 216,
    this.rankNumero,
    this.progresso,
    this.selecionadoEdicao = false,
    this.modoEdicao = false,
    this.onFocused,
  });

  @override
  State<TvPosterCard> createState() => _TvPosterCardState();
}

class _TvPosterCardState extends State<TvPosterCard> {
  bool _focado = false;

  @override
  Widget build(BuildContext context) {
    final o = widget.obra;
    final img = o.capaUrl.isNotEmpty ? o.capaUrl : o.bannerUrl;

    return CinemaFocusBox(
      onTap: widget.onTap,
      borderRadius: 10,
      scaleOnFocus: 1.05,
      onFocusChanged: (v) {
        if (mounted) setState(() => _focado = v);
        if (v) widget.onFocused?.call();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final usarFlex = constraints.hasBoundedHeight && constraints.maxHeight < (widget.height + 28);
          final cardW = constraints.hasBoundedWidth && constraints.maxWidth < widget.width ? constraints.maxWidth : widget.width;
          final posterH = usarFlex ? (constraints.maxHeight - 24).clamp(110.0, widget.height) : widget.height;
          return SizedBox(
            width: cardW,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: posterH,
                  width: cardW,
              decoration: BoxDecoration(
                color: const Color(0xFF161A23),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.selecionadoEdicao
                      ? Colors.redAccent
                      : (_focado ? const Color(0xFFF5B82E) : Colors.white10),
                  width: (_focado || widget.selecionadoEdicao) ? 2.2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CinemaPosterImage(obra: o, memCacheWidth: 360, iconSize: 36),
                  if (widget.modoEdicao)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: widget.selecionadoEdicao ? Colors.redAccent : Colors.black54,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          widget.selecionadoEdicao ? Icons.check : Icons.circle_outlined,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                    ),
                  if (widget.rankNumero != null)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: widget.rankNumero! <= 3
                              ? const Color(0xFFF5B82E)
                              : Colors.black.withOpacity(0.78),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '#${widget.rankNumero}',
                          style: TextStyle(
                            color: widget.rankNumero! <= 3 ? Colors.black : Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 6,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (o.notaImdb > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.75),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              o.notaImdb.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Color(0xFFF5B82E),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )
                        else
                          const SizedBox.shrink(),
                        if (o.badgePoster.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.75),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              o.badgePoster,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.progresso != null && widget.progresso! > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: widget.progresso,
                        minHeight: 3.5,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFF5B82E)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              o.titulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _focado ? const Color(0xFFF5B82E) : Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
      }),
    );
  }
}

class CinemaFocusBox extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final double scaleOnFocus;
  final bool autofocus;
  final EdgeInsetsGeometry padding;
  final ValueChanged<bool>? onFocusChanged;
  final FocusNode? focusNode;

  const CinemaFocusBox({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 12,
    this.scaleOnFocus = 1.045,
    this.autofocus = false,
    this.padding = EdgeInsets.zero,
    this.onFocusChanged,
    this.focusNode,
  });

  @override
  State<CinemaFocusBox> createState() => _CinemaFocusBoxState();
}

class _CinemaFocusBoxState extends State<CinemaFocusBox> {
  bool _focused = false;
  bool _hovered = false;
  DateTime _ultimoAcionamento = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _ativo => _focused || _hovered;

  void _acionar() {
    if (widget.onTap == null) return;
    final agora = DateTime.now();
    if (agora.difference(_ultimoAcionamento).inMilliseconds < 280) return;
    _ultimoAcionamento = agora;
    widget.onTap!();
  }

  bool _isConfirmKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.accept ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space;
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) { if (mounted) setState(() => _hovered = true); },
      onExit: (_) { if (mounted) setState(() => _hovered = false); },
      child: Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _acionar();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              _acionar();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          // [BLINDADO - FOCUS BOX LEVE TV] Foco rapido sem animacao pesada + scroll automatico na TV.
          onFocusChange: (f) {
            if (mounted) setState(() => _focused = f);
            widget.onFocusChanged?.call(f);
            if (f) {
              Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 90));
            }
          },
          onKeyEvent: (node, event) {
            if (_isConfirmKey(event.logicalKey)) {
              if (event is KeyDownEvent) {
                _acionar();
              }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: GestureDetector(
            onTap: _acionar,
            child: Container(
              padding: widget.padding,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.borderRadius),
                border: Border.all(
                  color: _ativo ? const Color(0xFFF5B82E) : Colors.transparent,
                  width: 3.0,
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}


// [BLINDADO - POSTER FALLBACK TMDB] Fallback automatico capaUrl -> bannerUrl -> TMDB para nao deixar cards sem imagem.
class CinemaPosterImage extends StatefulWidget {
  final ObraAgrupada obra;
  final int memCacheWidth;
  final double iconSize;

  const CinemaPosterImage({
    super.key,
    required this.obra,
    // [BLINDADO - CACHE IMAGEM LEVE TV] Padrao 360px em RAM + limite de disco 720px para TV Box 1-2GB.
    this.memCacheWidth = 360,
    this.iconSize = 36,
  });

  @override
  State<CinemaPosterImage> createState() => _CinemaPosterImageState();
}

class _CinemaPosterImageState extends State<CinemaPosterImage> {
  static final Map<String, String> _tmdbPosterCache = {};
  static final Set<String> _tmdbEmAndamento = {};
  static int _buscasAtivas = 0; // [BLINDADO - LIMITE BUSCA TMDB]

  bool _capaFalhou = false;
  bool _bannerFalhou = false;
  String? _urlTmdbRecuperada;

  @override
  void initState() {
    super.initState();
    _urlTmdbRecuperada = _tmdbPosterCache[widget.obra.chaveGrupo];
    if (_precisaBuscarTmdb()) {
      _buscarPosterTmdb();
    }
  }

  @override
  void didUpdateWidget(covariant CinemaPosterImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.obra.chaveGrupo != widget.obra.chaveGrupo) {
      _capaFalhou = false;
      _bannerFalhou = false;
      _urlTmdbRecuperada = _tmdbPosterCache[widget.obra.chaveGrupo];
      if (_precisaBuscarTmdb()) {
        _buscarPosterTmdb();
      }
    }
  }

  bool _precisaBuscarTmdb() {
    if (widget.obra.isTvAoVivo) return false;
    if ((_urlTmdbRecuperada ?? '').isNotEmpty) return false;
    final cLow = widget.obra.capaUrl.trim().toLowerCase();
    final bLow = widget.obra.bannerUrl.trim().toLowerCase();
    final temCapa = cLow.contains('tmdb.org') && !_capaFalhou;
    final temBanner = bLow.startsWith('http') && !bLow.contains('onixtv.top') && !_bannerFalhou;
    return !temCapa && !temBanner;
  }

  Future<void> _buscarPosterTmdb() async {
    // [BLINDADO - THROTTLE TMDB] Limite de 4 buscas simultaneas em fila.
    // [BLINDADO - FILA CAPAS TMDB SEM DESISTIR] Aguarda vaga na fila em vez de desistir do card; nunca fica vazio.
    final key = widget.obra.chaveGrupo;
    if (key.isEmpty || _tmdbPosterCache.containsKey(key) || _tmdbEmAndamento.contains(key)) return;
    int espera = 0;
    while (_tmdbEmAndamento.length >= 8 && espera < 20) {
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      if (_tmdbPosterCache.containsKey(key)) {
        final cached = _tmdbPosterCache[key] ?? '';
        if (cached.isNotEmpty) setState(() => _urlTmdbRecuperada = cached);
        return;
      }
      espera++;
    }
    if (_tmdbEmAndamento.contains(key)) return;
    _tmdbEmAndamento.add(key);
    try {
      final enr = await SupabaseService.enriquecerComTmdb(widget.obra);
      final url = enr.capaUrl.trim().isNotEmpty ? enr.capaUrl.trim() : enr.bannerUrl.trim();
      if (url.isNotEmpty) { if (_tmdbPosterCache.length >= 40) _tmdbPosterCache.remove(_tmdbPosterCache.keys.first); _tmdbPosterCache[key] = url; }
      if (mounted && url.isNotEmpty) {
        setState(() => _urlTmdbRecuperada = url);
      }
    } catch (_) {
    } finally {
      _tmdbEmAndamento.remove(key);
    }
  }

  Widget _placeholder()=>Container(color:const Color(0xFF141821),alignment:Alignment.center,padding:const EdgeInsets.all(6),child:widget.obra.isTvAoVivo?Text(widget.obra.titulo,maxLines:2,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white60,fontSize:11)):Icon(Icons.movie_outlined,color:Colors.white24,size:widget.iconSize));

  @override
  Widget build(BuildContext context) {
    // [BLINDADO - IGNORA CAPA HOST MORTO] Pula hosts mortos (ex: onixtv.top) direto para banner TMDB ou busca TMDB.
    final capaRaw = widget.obra.capaUrl.trim();
    final capaLow = capaRaw.toLowerCase();
    final capaMorta = capaLow.contains('onixtv.top') || !capaLow.startsWith('http');
    final capa = capaMorta ? '' : capaRaw;
    final bannerRaw = widget.obra.bannerUrl.trim();
    final bannerLow = bannerRaw.toLowerCase();
    final banner = (bannerLow.contains('onixtv.top') || !bannerLow.startsWith('http')) ? '' : bannerRaw;
    final tmdb = (_urlTmdbRecuperada ?? '').trim();

    if (tmdb.isNotEmpty) { return CachedNetworkImage(imageUrl: VpsRamService.imgProxy(tmdb, w: 280), fit: BoxFit.cover, httpHeaders: const {'User-Agent': 'Mozilla/5.0'}, memCacheWidth: widget.memCacheWidth ?? 240, maxWidthDiskCache: 320, fadeInDuration: Duration.zero, placeholder:(_,__)=>_placeholder(), errorWidget: (_, __, ___) => _placeholder()); }
    if (capa.isNotEmpty && !_capaFalhou) {
      return CachedNetworkImage(
        imageUrl: VpsRamService.imgProxy(capa),
        fit: BoxFit.cover,
        httpHeaders: const {'User-Agent': 'Mozilla/5.0'},
        memCacheWidth: widget.memCacheWidth ?? 240,
        maxWidthDiskCache: 320,
        fadeInDuration: Duration.zero, placeholder:(_,__)=>_placeholder(),
        errorWidget: (_, __, ___) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _capaFalhou) return;
            setState(() => _capaFalhou = true);
            if (_precisaBuscarTmdb()) _buscarPosterTmdb();
          });
          return _placeholder();
        },
      );
    }

    if (banner.isNotEmpty && banner != capa && !_bannerFalhou) {
      return CachedNetworkImage(
        imageUrl: VpsRamService.imgProxy(banner),
        fit: BoxFit.cover,
        httpHeaders: const {'User-Agent': 'Mozilla/5.0'},
        memCacheWidth: widget.memCacheWidth ?? 240,
        maxWidthDiskCache: 320,
        fadeInDuration: Duration.zero, placeholder:(_,__)=>_placeholder(),
        errorWidget: (_, __, ___) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _bannerFalhou) return;
            setState(() => _bannerFalhou = true);
            if (_precisaBuscarTmdb()) _buscarPosterTmdb();
          });
          return _placeholder();
        },
      );
    }

    if (tmdb.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: VpsRamService.imgProxy(tmdb),
        fit: BoxFit.cover,
        httpHeaders: const {'User-Agent': 'Mozilla/5.0'},
        memCacheWidth: widget.memCacheWidth ?? 240,
        maxWidthDiskCache: 320,
        fadeInDuration: Duration.zero, placeholder:(_,__)=>_placeholder(),
        errorWidget: (_, __, ___) => _placeholder(),
      );
    }

    return _placeholder();
  }
}
