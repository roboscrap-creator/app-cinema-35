#!/usr/bin/env python3
import sys
from pathlib import Path

repo = Path(__file__).resolve().parent.parent
erros = []

def ler(rel):
    p = repo / rel
    if not p.exists():
        erros.append(f"ARQUIVO AUSENTE: {rel}")
        return ""
    return p.read_text(encoding="utf-8", errors="replace")

# 1) Arquivos blindados da IA MAX
for rel in ["lib/widgets/max_assistant_overlay.dart", "lib/services/max_memory_service.dart"]:
    t = ler(rel)
    if t and "BLINDADO" not in t:
        erros.append(f"REGRESSAO: cabecalho [BLINDADO] ausente em {rel}")

# 2) tv_home_screen.dart
tv = ler("lib/screens/tv_home_screen.dart")
if "[BLINDADO - SEM CRASH FONTES VAZIAS]" not in tv or "obra.fontes.isNotEmpty" not in tv:
    erros.append("REGRESSAO: protecao obra.fontes.isNotEmpty removida de tv_home_screen.dart")
if "[BLINDADO - DISPOSE BUSCA TV]" not in tv or "whenComplete(ctrl.dispose)" not in tv:
    erros.append("REGRESSAO: dispose do TextEditingController removido de tv_home_screen.dart")

# 3) player_screen.dart
pl = ler("lib/screens/player_screen.dart")
if "[BLINDADO - FAILOVER UNICO]" not in pl:
    erros.append("REGRESSAO: correcao de failover duplicado removida de player_screen.dart")
if "[BLINDADO - RELAY TV AO VIVO]" not in pl or "[BLINDADO - CONVERTER RELAY V2]" not in pl:
    erros.append("REGRESSAO: roteamento VPS Relay para TV ao vivo (.m3u8) removido de player_screen.dart")

# 4) supabase_service.dart
sb = ler("lib/services/supabase_service.dart")
if "[BLINDADO - RANKING SEMANA MES ANO IMDB]" not in sb:
    erros.append("REGRESSAO: ranking oficial (Semana -> Mes -> Ano -> IMDb) alterado/removido de supabase_service.dart")
if "[BLINDADO - TV AO VIVO COMPLETO]" not in sb or "TV%20Ao%20Vivo" not in sb:
    erros.append("REGRESSAO: filtro TV Ao Vivo completo removido de supabase_service.dart")
if "criado_em.desc.nullslast" in sb:
    erros.append("REGRESSAO: criado_em.desc.nullslast voltou em supabase_service.dart (causa timeout)")
if "rawRows = >[]" in sb:
    erros.append("REGRESSAO: sintaxe corrompida rawRows = >[] detectada em supabase_service.dart")

# 5) main.dart
mn = ler("lib/main.dart")
if "[BLINDADO - RANKING VITRINE MOBILE]" not in mn:
    erros.append("REGRESSAO: ranking oficial da vitrine mobile removido de main.dart")
if "[BLINDADO - MAX FILTRO SPORTS TV MOBILE]" not in mn:
    erros.append("REGRESSAO: filtro Sports/TV da IA MAX no mobile removido de main.dart")


# 6) IA MAX V4 (voz rapida 1.4s + controle 1-clique na TV)
mx_svc = ler("lib/services/max_assistant_service.dart")
if "[BLINDADO - CAPTACAO RAPIDA 1.4S]" not in mx_svc or "Duration(milliseconds: 1400)" not in mx_svc:
    erros.append("REGRESSAO: captacao rapida 1.4s removida de max_assistant_service.dart")
if "[BLINDADO - MAX COMANDOS V4]" not in mx_svc:
    erros.append("REGRESSAO: comandos V4 (EPG, jogos, episodios) removidos de max_assistant_service.dart")
mx_ov = ler("lib/widgets/max_assistant_overlay.dart")
if "[BLINDADO - MAX AUTO ESCUTA TV]" not in mx_ov or "iniciarEscuta()" not in mx_ov:
    erros.append("REGRESSAO: controle 1-clique com auto-escuta removido de max_assistant_overlay.dart")


# 7) Capas fallback TMDB + Filtro Filmes nas Plataformas
cw_t = ler("lib/widgets/cinema_widgets.dart")
if "[BLINDADO - POSTER FALLBACK TMDB]" not in cw_t or "class CinemaPosterImage" not in cw_t:
    erros.append("REGRESSAO: CinemaPosterImage (fallback banner/TMDB) removido de cinema_widgets.dart")
aux_t = ler("lib/screens/tv_aux_screens.dart")
if "[BLINDADO - FILTRO PLATAFORMA FILMES]" not in aux_t or "[BLINDADO - CHIPS SEM DUPLICAR]" not in aux_t:
    erros.append("REGRESSAO: correcao de filtro Filmes nas plataformas removida de tv_aux_screens.dart")


# 8) Canais TV (sem EM BREVE) + Fallback direto sem Relay + Capas TMDB via Render
md_t = ler("lib/models/midia_model.dart")
if "[BLINDADO - DISPONIVEL TV E VIEW]" not in md_t or "[BLINDADO - COPYWITH CAPA BANNER]" not in md_t:
    erros.append("REGRESSAO: protecoes de disponibilidade TV e copyWith de capas removidas de midia_model.dart")
if "[BLINDADO - FONTES CURINGA COMPLETO]" not in sb or "[BLINDADO - CAPA LEVE TV W342]" not in sb or "[BLINDADO - TMDB POSTER COPY]" not in sb:
    erros.append("REGRESSAO: protecoes de busca curinga, capas w342 e poster TMDB removidas de supabase_service.dart")
if "[BLINDADO - FALLBACK DIRETO SEM RELAY]" not in pl or "[BLINDADO - RELAY COM FALLBACK]" not in pl:
    erros.append("REGRESSAO: fallback direto sem VPS Relay removido de player_screen.dart")

# 9) Turbo Modo TV + Foco visivel em 100% das telas
if "[BLINDADO - CACHE SPORTS HOME TV]" not in tv or "[BLINDADO - TV FOCUS CARD LEVE]" not in tv or "[BLINDADO - SEM FOCO DUPLO BANNER]" not in tv:
    erros.append("REGRESSAO: otimizacoes de velocidade/foco removidas de tv_home_screen.dart")
if "[BLINDADO - FOCUS BOX LEVE TV]" not in cw_t or "[BLINDADO - THROTTLE TMDB]" not in cw_t:
    erros.append("REGRESSAO: CinemaFocusBox leve ou throttle TMDB removido de cinema_widgets.dart")
if "[BLINDADO - FOCO GRADE FILTRO TV]" not in aux_t or "[BLINDADO - FOCO CHIPS GENERO TV]" not in aux_t or "[BLINDADO - FOCO TOPBAR FILTRO TV]" not in aux_t:
    erros.append("REGRESSAO: CinemaFocusBox na tela de filtro/busca removido de tv_aux_screens.dart")

# 10) IA MAX estavel na TV + episodio exato
if "[BLINDADO - SEM LOOP MICROFONE TV]" not in mx_svc:
    erros.append("REGRESSAO: protecao contra loop do microfone na TV removida de max_assistant_service.dart")
if "[BLINDADO - MAX TV ESTAVEL]" not in mx_ov or "[BLINDADO - CAMPO VOZ CONTROLE TV]" not in mx_ov:
    erros.append("REGRESSAO: correcao do controle de voz da MAX na TV removida de max_assistant_overlay.dart")
if "[BLINDADO - MAX EPISODIO EXATO]" not in mn:
    erros.append("REGRESSAO: abertura de episodio exato por voz removida de main.dart")


# 11) Modo Espelho Leve (3000 itens + canais TV) + Otimizacoes Etapa 1
if "[BLINDADO - ESPELHO LEVE 3000]" not in sb or "[BLINDADO - GARANTE CANAIS TV VIEW]" not in sb:
    erros.append("REGRESSAO: modo espelho leve 3000 removido de supabase_service.dart")
if "[BLINDADO - SCROLL SEM DISPARO INFINITO]" not in aux_t:
    erros.append("REGRESSAO: trava de scroll infinito removida de tv_aux_screens.dart")
det_t = ler("lib/screens/detalhe_obra_screen.dart")
if "[BLINDADO - DETALHES EM PARALELO]" not in det_t or "[BLINDADO - CACHE RELACIONADOS DETALHE]" not in det_t:
    erros.append("REGRESSAO: carregamento paralelo/cache de relacionados removido de detalhe_obra_screen.dart")
if "[BLINDADO - DISPOSE SCRUB TIMER]" not in pl:
    erros.append("REGRESSAO: _scrubHideTimer?.cancel() removido de player_screen.dart")


# 12) Voz Nativa Android TV (RecognizerIntent + queries Android 11+ para Mic e TTS)
wf_t = ler(".github/workflows/build_apk.yml")
if "android.speech.RecognitionService" not in wf_t or "android.intent.action.TTS_SERVICE" not in wf_t or "capturarVozNativa" not in wf_t:
    erros.append("REGRESSAO: queries de voz/TTS ou RecognizerIntent nativo removidos de build_apk.yml")
if "[BLINDADO - VOZ NATIVA ANDROID TV]" not in mx_svc or "iniciarEscutaNativaTv" not in mx_svc:
    erros.append("REGRESSAO: iniciarEscutaNativaTv removido de max_assistant_service.dart")
if "[BLINDADO - BOTAO MIC NATIVO TV]" not in mx_ov:
    erros.append("REGRESSAO: botao microfone nativo TV removido de max_assistant_overlay.dart")


# 13) Bloco 13 - Polimento final TV (mapa sports, cache imagens 360px, normalizacao generos, keepAlive scroll, OTA 24h)
tv13 = ler("lib/screens/tv_home_screen.dart")
if "[BLINDADO - MAPA RAPIDO CANAIS SPORTS]" not in tv13:
    erros.append("REGRESSAO: mapa rapido de canais esportivos removido de tv_home_screen.dart")
cw13 = ler("lib/widgets/cinema_widgets.dart")
if "[BLINDADO - CACHE IMAGEM LEVE TV]" not in cw13:
    erros.append("REGRESSAO: cache de imagem leve (360px) removido de cinema_widgets.dart")
aux13 = ler("lib/screens/tv_aux_screens.dart")
if "[BLINDADO - CACHE NORMALIZACAO GENEROS]" not in aux13:
    erros.append("REGRESSAO: cache de normalizacao de generos removido de tv_aux_screens.dart")
if "[BLINDADO - KEEP ALIVE SCROLL TV]" not in aux13:
    erros.append("REGRESSAO: AutomaticKeepAliveClientMixin removido de tv_aux_screens.dart")
up13 = ler("lib/services/app_updater_service.dart")
if "[BLINDADO - OTA ADIAR 24H]" not in up13:
    erros.append("REGRESSAO: adiamento 24h da atualizacao OTA removido de app_updater_service.dart")


# 14) Bloco 14 - Fallback automatico para link direto em caso de timeout do VPS Relay
pl14 = ler("lib/screens/player_screen.dart")
if "[BLINDADO - TIMEOUT FALLBACK RELAY TV]" not in pl14 or "_relayTimeoutTimer" not in pl14:
    erros.append("REGRESSAO: timeout fallback do VPS Relay removido de player_screen.dart")


# 15) Bloco 15 - Fontes TV com eq indexado (sem timeout 57014) + pular hosts de capa mortos (onixtv.top)
sb15 = ler("lib/services/supabase_service.dart")
if "[BLINDADO - FONTES TV INDICE EQ]" not in sb15 or "titulo=eq." not in sb15:
    erros.append("REGRESSAO: busca indexada titulo=eq em carregarFontesDaObra removida de supabase_service.dart")
cw15 = ler("lib/widgets/cinema_widgets.dart")
if "[BLINDADO - IGNORA CAPA HOST MORTO]" not in cw15 or "onixtv.top" not in cw15:
    erros.append("REGRESSAO: filtro de host de capa morto (onixtv.top) removido de cinema_widgets.dart")


# 16) Bloco 16 - Auditoria (sem chave TMDB literal, guarda erro player, seek debounce 320ms, RegExp estatico, episodios deduplicados)
pl16 = ler("lib/screens/player_screen.dart")
if "15d2ea6d0dc1d476efbca3eba2b9bbfb" in pl16:
    erros.append("REGRESSAO: chave TMDB literal voltou em player_screen.dart")
if "[BLINDADO - GUARDA ERRO PLAYER]" not in pl16 or "[BLINDADO - SEEK DEBOUNCE 320MS]" not in pl16:
    erros.append("REGRESSAO: guarda de erro ou seek debounce removidos de player_screen.dart")
sb16 = ler("lib/services/supabase_service.dart")
if "[BLINDADO - REGEXP ESTATICO CPU]" not in sb16:
    erros.append("REGRESSAO: RegExp estatico removido de supabase_service.dart")
mm16 = ler("lib/models/midia_model.dart")
if "[BLINDADO - REGEXP ESTATICO CPU]" not in mm16:
    erros.append("REGRESSAO: RegExp estatico removido de midia_model.dart")
det16 = ler("lib/screens/detalhe_obra_screen.dart")
if "[BLINDADO - EPISODIOS DEDUPLICADOS PLAYER]" not in det16:
    erros.append("REGRESSAO: deduplicacao de episodios no player removida de detalhe_obra_screen.dart")


# 17) Bloco 17 - Carrossel TV pausa no foco, didUpdateWidget Favoritos/Top100, debounce busca, MAX fala sem corte, Kids seguro
tv17 = ler("lib/screens/tv_home_screen.dart")
if "[BLINDADO - CARROSSEL PAUSA NO FOCO]" not in tv17:
    erros.append("REGRESSAO: pausa do carrossel no foco removida de tv_home_screen.dart")
aux17 = ler("lib/screens/tv_aux_screens.dart")
if "[BLINDADO - FILTRO DIDUPDATEWIDGET]" not in aux17 or "[BLINDADO - BUSCA DEBOUNCE TOKEN]" not in aux17:
    erros.append("REGRESSAO: didUpdateWidget ou debounce de busca removidos de tv_aux_screens.dart")
mx17 = ler("lib/services/max_assistant_service.dart")
if "[BLINDADO - MAX FALA SEM CORTE PLAYER UNICO]" not in mx17 or "pararEscutaSemCortarFala" not in mx17:
    erros.append("REGRESSAO: protecao de fala/player unico removida de max_assistant_service.dart")
mn17 = ler("lib/main.dart")
if "[BLINDADO - KIDS FILTRO DETALHE E MAX]" not in mn17:
    erros.append("REGRESSAO: filtro Kids no Detalhe/MAX removido de main.dart")


# 18) Bloco 18 - Sem GITHUB_PEDIDOS_TOKEN no APK, diagnostico falha CDN e guarda global de erros no main
ca18 = ler("lib/services/catalog_audit_service.dart")
if "GITHUB_PEDIDOS_TOKEN" in ca18 or "[BLINDADO - SEM GITHUB TOKEN NO APK]" not in ca18:
    erros.append("REGRESSAO: GITHUB_PEDIDOS_TOKEN voltou em catalog_audit_service.dart")
cdn18 = ler("lib/services/cdn_stream_service.dart")
if "[BLINDADO - DIAGNOSTICO FALHA CDN]" not in cdn18:
    erros.append("REGRESSAO: diagnostico de falha CDN removido de cdn_stream_service.dart")
mn18 = ler("lib/main.dart")
if "[BLINDADO - GUARDA ERROS GLOBAL MAIN]" not in mn18:
    erros.append("REGRESSAO: guarda global de erros no main removida de main.dart")


# 19) Bloco 19 - Pareamento de 6 digitos TV <-> Celular
sb19 = ler("lib/services/supabase_service.dart")
if "[BLINDADO - PAREAMENTO 6 DIGITOS TV CELULAR]" not in sb19 or "aplicarCodigoPareamento" not in sb19:
    erros.append("REGRESSAO: pareamento 6 digitos removido de supabase_service.dart")
pf19 = ler("lib/widgets/perfis_usuario_screen.dart")
if "[BLINDADO - PAREAMENTO 6 DIGITOS TV CELULAR]" not in pf19 or "_abrirDialogoPareamento" not in pf19:
    erros.append("REGRESSAO: dialogo de pareamento 6 digitos removido de perfis_usuario_screen.dart")


# 20) Bloco 20 - VPS Relay em HTTPS (vps-e2db130e.vps.ovh.ca) + RELAY_KEY via dart-define
pl20 = ler("lib/screens/player_screen.dart")
if "[BLINDADO - RELAY HTTPS OVH]" not in pl20 or "https://vps-e2db130e.vps.ovh.ca" not in pl20:
    erros.append("REGRESSAO: VPS Relay HTTPS (vps-e2db130e.vps.ovh.ca) removido de player_screen.dart")
if "http://51.161.161.190:8080" in pl20:
    erros.append("REGRESSAO: URL HTTP antiga da VPS voltou em player_screen.dart")


# 21) Bloco 21 - Fila TMDB sem desistir de capas + filtro de hosts http://.../images/ mortos
cw21 = ler("lib/widgets/cinema_widgets.dart")
if "[BLINDADO - FILA CAPAS TMDB SEM DESISTIR]" not in cw21 or "while (_tmdbEmAndamento.length >= 4" not in cw21:
    erros.append("REGRESSAO: fila de capas TMDB sem desistir removida de cinema_widgets.dart")


# 22) Bloco 22 - Botao manual Atualizar App no Modo Celular e no Modo TV
mn22 = ler("lib/main.dart")
if "[BLINDADO - BOTAO ATUALIZAR APP]" not in mn22:
    erros.append("REGRESSAO: botao Atualizar App removido do Modo Celular em lib/main.dart")
tv22 = ler("lib/screens/tv_home_screen.dart")
if "[BLINDADO - BOTAO ATUALIZAR APP]" not in tv22:
    erros.append("REGRESSAO: botao Atualizar App removido do Modo TV em lib/screens/tv_home_screen.dart")


# 23) Bloco 23 - Unificacao total TV <-> Celular (regras series/filmes, busca nuvem, plataformas oficiais e leveza mobile)
sb23 = ler("lib/services/supabase_service.dart")
if "[BLINDADO - REGRAS UNIFICADAS TV CELULAR]" not in sb23 or "ehSerieCatalogo" not in sb23:
    erros.append("REGRESSAO: regras unificadas ehSerieCatalogo/ehFilmeCatalogo removidas de supabase_service.dart")
tv23 = ler("lib/screens/tv_home_screen.dart")
if "[BLINDADO - BUSCA NUVEM UNIFICADA TV]" not in tv23 or "TvBuscaScreen(" not in tv23:
    erros.append("REGRESSAO: busca na nuvem unificada (TvBuscaScreen) removida de tv_home_screen.dart")
aux23 = ler("lib/screens/tv_aux_screens.dart")
if "[BLINDADO - REGRAS UNIFICADAS TV CELULAR]" not in aux23:
    erros.append("REGRESSAO: regras unificadas removidas de tv_aux_screens.dart")
mn23 = ler("lib/main.dart")
if "[BLINDADO - UNIFICACAO E LEVEZA CELULAR]" not in mn23 or ".take(25)" not in mn23:
    erros.append("REGRESSAO: unificacao e otimizacao do Modo Celular removidas de lib/main.dart")

if erros:
    print("BLINDAGEM ANTI-REGRESSAO BLOQUEOU O COMMIT/BUILD:")
    for e in erros:
        print(" - " + e)
    sys.exit(1)

print("OK: Todas as blindagens do CineMAX estao intactas!")
