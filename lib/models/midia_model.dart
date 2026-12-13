// [BLINDADO - ANO REAL COPYWITH]
// [BLINDADO - COPYWITH CAPA BANNER]
// [BLINDADO - DISPONIVEL TV E VIEW]
// [BLINDADO - EXTRAI ANO REAL DO TITULO]
// [BLINDADO - REGEXP ESTATICO CPU]
// [BLINDADO - SEM ANO 2026 FALSO SEM IMDB]
class ObraAgrupada {
  final String id;
  final String titulo;
  final int ano;
  final String? linkPrincipal;
  final String? linkReservaMagnet;

  ObraAgrupada({
    required this.id,
    required this.titulo,
    required this.ano,
    this.linkPrincipal,
    this.linkReservaMagnet,
  });

  factory ObraAgrupada.fromJson(Map<String, dynamic> json) {
    return ObraAgrupada(
      id: json['id'] ?? '',
      titulo: json['titulo'] ?? '',
      ano: json['ano'] ?? 0,
      linkPrincipal: json['link_principal'],
      linkReservaMagnet: json['link_reserva_magnet'],
    );
  }
}
