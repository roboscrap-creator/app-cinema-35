import "package:flutter_test/flutter_test.dart";
import "package:app_cinema_35/models/midia_model.dart";
import "package:app_cinema_35/services/supabase_service.dart";

void main() {
  test("Blindagem: ranking prioriza semana, depois mes, depois nota IMDb e ano", () {
    final antigoNotaAlta = ObraAgrupada(
      chaveGrupo: "filme_a",
      titulo: "Classico Antigo",
      ano: "1994",
      notaImdb: 9.2,
      tags: const [],
    );
    final destaqueMes = ObraAgrupada(
      chaveGrupo: "filme_b",
      titulo: "Sucesso do Mes",
      ano: "2025",
      notaImdb: 7.8,
      tags: const ["trending"],
    );
    final destaqueSemana = ObraAgrupada(
      chaveGrupo: "filme_c",
      titulo: "Hit da Semana",
      ano: "2024",
      notaImdb: 7.1,
      tags: const ["trending_week"],
    );

    final lista = [antigoNotaAlta, destaqueMes, destaqueSemana]
      ..sort(SupabaseService.compararRelevanciaCatalogo);

    expect(lista.first.titulo, "Hit da Semana");
    expect(lista[1].titulo, "Sucesso do Mes");
    expect(lista[2].titulo, "Classico Antigo");
  });
}
