import "package:flutter_test/flutter_test.dart";
import "package:app_cinema/models/midia_model.dart";
import "package:app_cinema/services/supabase_service.dart";

void main() {
  test("Blindagem 1: ranking prioriza semana, depois mes, depois IMDb e ano", () {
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

  test("Blindagem 2: UFC e lutas nao contaminam a aba Filmes", () {
    final ufc = ObraAgrupada(
      chaveGrupo: "filme_ufc",
      titulo: "UFC 300: Pereira vs Hill",
      categoria: "Filme",
      genero: "Lutas, UFC",
    );
    final filmeNormal = ObraAgrupada(
      chaveGrupo: "filme_acao",
      titulo: "Duna: Parte Dois",
      categoria: "Filme",
      genero: "Ficção Científica, Aventura",
    );

    expect(SupabaseService.ehEventoEsportivo(ufc), isTrue);
    expect(SupabaseService.ehEventoEsportivo(filmeNormal), isFalse);
  });

  test("Blindagem 3: backdropUrl faz fallback para capaUrl quando banner vazio", () {
    final obra = ObraAgrupada(
      chaveGrupo: "filme_img",
      titulo: "Teste Imagem",
      capaUrl: "https://image.tmdb.org/t/p/w780/capa.jpg",
      bannerUrl: "",
    );
    expect(obra.backdropUrl, "https://image.tmdb.org/t/p/w780/capa.jpg");
  });
}
