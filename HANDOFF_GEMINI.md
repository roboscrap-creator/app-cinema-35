# PASSAGEM DE BASTAO — app-cinema-35
Gerado em: 2026-12-11 20:43:04

# MANUAL DE CONTINUIDADE PARA A GEMINI — CineMAX (App Flutter TV + Celular)

> **LEITURA OBRIGATORIA ANTES DE EDITAR QUALQUER CODIGO:**
> Este manual foi criado para garantir que qualquer nova aba da Gemini mantenha a mesma eficiencia sem reescrever, estragar ou desfazer o que ja esta funcionando.

## 1. Regras de Ouro (Inviolaveis)
1. **EDICOES CIRURGICAS APENAS:** Nunca reescreva arquivos inteiros do zero. Faca alteracoes pontuais e preserve 100% do layout visual existente (salvo pedido explicito do usuario).
2. **BLINDAGEM IRREVOGAVEL (COM CHAVE MESTRA):** Todo bloco marcado com `[BLINDADO - ...]` e selado em `scripts/blindagem_irrevogavel.json` **NUNCA pode ser desfeito ou removido**. Pode ser adaptado ou melhorado, mantendo o contrato intacto.
3. **SEMPRE SELAR E VERIFICAR:** Ao criar qualquer nova melhoria:
   - Adicione `[BLINDADO - DESCRICAO CURTA]` no trecho alterado;
   - Rode `python3 scripts/selar_blindagem.py` (adiciona e assina com `~/.cinemax_blindagem.key`);
   - Rode `python3 scripts/verificar_blindagem.py` (valida assinatura HMAC e contratos).
4. **PARIDADE TOTAL MODO TV <-> MODO CELULAR (CineMAX):** O CineMAX e um unico app. Toda melhoria funcional (busca, catalogo, esportes, EPG, cache, botoes, filtros) deve funcionar identica na TV e no Celular — so muda o layout.
5. **REGRAS DE TERMUX (ANDROID):**
   - **NUNCA** use sinais de redirecionamento (`menor-que` ou `maior-que`) em comandos de copia/cola.
   - Sempre empacote patches em comando Python `zlib+base64` com quebra de 72 caracteres por linha e teste idempotencia.
   - Nunca coloque chaves/tokens secretos direto no codigo-fonte.

## 2. Mapa da Infraestrutura
- **CineMAX (`~/app-cinema-35`):** Flutter/Dart (Celular + TCL Android TV), build via GitHub Actions (`roboscrap-creator/app-cinema-35`).
- **Backend (`~/roboscrap-backend`):** Python/FastAPI no Render (`https://roboscrap-backend-l9t8.onrender.com`).
- **Admin (`~/roboscrap`):** Flutter/Dart para curadoria e edicao de midias com busca TMDB.
- **Supabase:** PostgreSQL (`catalogo_midia`, `catalogo_agrupado_view`, `contas_pareamento`, RLS ativo + indices B-tree).
- **VPS OVH + CDN Gcore:** Relay e videos em `https://vps-e2db130e.vps.ovh.ca` + `https://my-site-j3onbxy9.gcorecdn.com`.

## 3. O Que Ja Foi Feito e Blindado (NAO REFAZER DO ZERO)
- **Blocos 11-18:** Espelho leve RAM (`3000` obras + `1000` canais TV), microfone nativo TCL Android TV, mapa O(1) esportes, cache leve de imagens, relay timeout 7s + fallback, `titulo=eq.` indexado, seguranca (sem chave TMDB/GitHub no codigo), guarda global de erros.
- **Bloco 19:** Pareamento 6 digitos TV <-> Celular (`contas_pareamento`).
- **Bloco 20:** VPS Relay em `https://vps-e2db130e.vps.ovh.ca` + `--dart-define=RELAY_KEY`.
- **Bloco 21:** Fila TMDB (max 4 concorrentes) + filtro de URLs quebradas.
- **Bloco 22:** Botao manual **Atualizar** (OTA) nos dois modos (TV e Celular).
- **Bloco 23:** Unificacao total TV <-> Celular (`ehSerieCatalogo`/`ehFilmeCatalogo`, busca nuvem na TV, plataformas oficiais no Celular, `.take(25)` mobile).
- **Bloco 24 + Backend EPG:** EPG do dia todo (`get_simple_data_table`), cruzamento rigoroso de 2 times + horario, app vinculando jogo apenas com canal confirmado no EPG (`EPG ✓`), sem chutes na TV ou Celular.
- **Admin RoboScrap:** Busca TMDB integrada no modal de editar midia.

## [BLINDADO - REGRA MESTRA 1: APP SOMENTE ESPELHO DA NUVEM]
- PROIBIDO baixar, parsear ou manter listas M3U/IPTV completas na RAM do celular/TV.
- Toda lista pessoal deve ser indexada no servidor (Render + Supabase) e consultada item a item sob demanda.
- PROIBIDO Timer.periodic limpando imageCache (usar apenas teto LRU nativo 25MB).
- Toda IA que ler este projeto DEVE alertar o usuario imediatamente se houver violacao.


## Contratos Irrevogaveis Ativos (PROIBIDO REMOVER OU DESFAZER)

- `.github/workflows/build_apk.yml` -> `[BLINDADO - OTA SHA256 VERSION JSON]`
- `lib/main.dart` -> `[BLINDADO - BANNER MOBILE SO LANCAMENTOS RECENTES]`
- `lib/main.dart` -> `[BLINDADO - BOTAO ACESSO MOBILE]`
- `lib/main.dart` -> `[BLINDADO - BOTAO ATUALIZAR APP]`
- `lib/main.dart` -> `[BLINDADO - GUARDA ERROS GLOBAL MAIN]`
- `lib/main.dart` -> `[BLINDADO - KIDS FILTRO DETALHE E MAX]`
- `lib/main.dart` -> `[BLINDADO - LIMPEZA RAM CACHE 15S]`
- `lib/main.dart` -> `[BLINDADO - MAX EPISODIO EXATO]`
- `lib/main.dart` -> `[BLINDADO - MAX FILTRO SPORTS TV MOBILE]`
- `lib/main.dart` -> `[BLINDADO - MAX REPASSA EPISODIO]`
- `lib/main.dart` -> `[BLINDADO - ORIENTACAO MODO TV HORIZONTAL CELULAR LIVRE]`
- `lib/main.dart` -> `[BLINDADO - PARIDADE CATALOGO NUVEM MOBILE]`
- `lib/main.dart` -> `[BLINDADO - RANKING VITRINE MOBILE]`
- `lib/main.dart` -> `[BLINDADO - UNIFICACAO E LEVEZA CELULAR]`
- `lib/models/midia_model.dart` -> `[BLINDADO - ANO REAL COPYWITH]`
- `lib/models/midia_model.dart` -> `[BLINDADO - COPYWITH CAPA BANNER]`
- `lib/models/midia_model.dart` -> `[BLINDADO - DISPONIVEL TV E VIEW]`
- `lib/models/midia_model.dart` -> `[BLINDADO - EXTRAI ANO REAL DO TITULO]`
- `lib/models/midia_model.dart` -> `[BLINDADO - REGEXP ESTATICO CPU]`
- `lib/models/midia_model.dart` -> `[BLINDADO - SEM ANO 2026 FALSO SEM IMDB]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - BOTAO ENVIAR PARA TV]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - CACHE RELACIONADOS DETALHE]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - DETALHES EM PARALELO]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - EPISODIOS DEDUPLICADOS PLAYER]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - FALLBACK PROG LOCAL DETALHE]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - GUARD VOLTAR PLAYER]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - INIT CACHE RELACIONADOS]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - METODO RELACIONADOS CACHE]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - PLAYER PRIORIZA M3U/TS SOBRE MAGNET]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - REPRODUZIR TV SEMPRE]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - RETORNO LEVE PLAYER]`
- `lib/screens/detalhe_obra_screen.dart` -> `[BLINDADO - VERIFICA LINKS REAIS ANTES DE EM BREVE]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - AVISO EXPIRACAO PLAYER]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - BOTAO TRANSMITIR DLNA PLAYER]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - CONVERTER RELAY V2]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - DISPOSE SCRUB TIMER]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - FAILOVER UNICO]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - FALLBACK DIRETO SEM RELAY]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - FALLBACK PLAY SEM SUFIXO TS]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - FLAG FALLBACK RELAY]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - GUARDA ERRO PLAYER]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - IPTV TS DIRETO VLC UA]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - PAUSE AUTO OCULTA 3S]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - PLAYER HARDWARE TURBO TV]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - PREFERENCIAS LEGENDA E SCRUB RAPIDO]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - PREVIEW CENAS REAIS NO SCRUB]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - PREVIEW SCRUB SOB DEMANDA]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RELAY COM FALLBACK]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RELAY HTTPS OVH]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RELAY TV AO VIVO]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RELAY VPS CONTINGENCIA]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RESET FALLBACK RELAY]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - RETOMADA EXATA POSICAO SALVA]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - SEEK DEBOUNCE 320MS]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - SEM CHAVE TMDB LITERAL]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - SEM SEGREDO HARDCODED RELAY]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - STOP LOCAL ANTES DO DLNA]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - TIMEOUT FALLBACK RELAY TV]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - VOLTAR 1X FECHA CONTROLES 2X SAI PLAYER]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - VOLTAR TOPO SALVA PROGRESSO]`
- `lib/screens/player_screen.dart` -> `[BLINDADO - ZAPPING E MINI GUIA PLAYER]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - ABA SPORTS CRUZAMENTO LISTA PESSOAL]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - BUSCA DEBOUNCE TOKEN]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - CACHE NORMALIZACAO GENEROS]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - CHIP GENERO RECARREGA NUVEM]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - CHIPS SEM DUPLICAR]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FILTRO DIDUPDATEWIDGET]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FILTRO PLATAFORMA FILMES]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FOCO BUSCA TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FOCO CHIPS GENERO TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FOCO GRADE FILTRO TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FOCO SORT CHIPS TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - FOCO TOPBAR FILTRO TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - GENEROS ISOLADOS POR ABA]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - JANELA DESLIZANTE NUVEM E LIMPEZA RAM 15S]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - KEEP ALIVE SCROLL TV]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - NUNCA TRAVA FIM NUVEM POR DEDUP]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - REGRAS UNIFICADAS TV CELULAR]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - SCROLL INFINITO NUVEM TVFILTRO]`
- `lib/screens/tv_aux_screens.dart` -> `[BLINDADO - SCROLL SEM DISPARO INFINITO]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - BANNER TV SO LANCAMENTOS RECENTES]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - BOTAO ACESSO TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - BOTAO ATUALIZAR APP]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - BUSCA NUVEM UNIFICADA TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - CACHE SPORTS HOME TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - CARROSSEL PAUSA NO FOCO]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - DISPOSE BUSCA TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - DPAD FLUIDO 60FPS TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - ESCUTA CINEMAX CONNECT TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - MAPA RAPIDO CANAIS SPORTS]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - MEMCACHE LEVE BANNER]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - PLATAFORMA ESPN NUVEM]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - POPULA CACHE SPORTS]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - SEM CRASH FONTES VAZIAS]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - SEM FOCO DUPLO BANNER]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - SPORTS CRUZAMENTO LISTA PESSOAL E CATALOGO]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - THROTTLE SCROLL FOCO TV]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - TV FOCUS CARD LEVE]`
- `lib/screens/tv_home_screen.dart` -> `[BLINDADO - USA CACHE SPORTS]`
- `lib/services/app_updater_service.dart` -> `[BLINDADO - OTA ADIAR 24H]`
- `lib/services/app_updater_service.dart` -> `[BLINDADO - OTA INTEGRIDADE SHA256 E TIMEOUT]`
- `lib/services/app_updater_service.dart` -> `[BLINDADO - TIMEOUT GETPATHS]`
- `lib/services/app_updater_service.dart` -> `[BLINDADO - TIMEOUT INSTALLAPK]`
- `lib/services/catalog_audit_service.dart` -> `[BLINDADO - SEM GITHUB TOKEN NO APK]`
- `lib/services/cdn_stream_service.dart` -> `[BLINDADO - DIAGNOSTICO FALHA CDN]`
- `lib/services/dlna_cast_service.dart` -> `[BLINDADO - DLNA CAST UNIVERSAL REDE LOCAL]`
- `lib/services/dlna_cast_service.dart` -> `[BLINDADO - DLNA LG WEBOS TORRENT E TS]`
- `lib/services/live_sports_service.dart` -> `[BLINDADO - JOGO SO COM CANAL EPG CONFIRMADO]`
- `lib/services/live_sports_service.dart` -> `[BLINDADO - JOGOS DO DIA FIXOS E SEM EXPIRADOS]`
- `lib/services/live_sports_service.dart` -> `[BLINDADO - MATCH CANAL SPORTS EXATO E EMISSORA]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - AUTO DESCARTE PLAYER MAX OCIOSO]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - CAPTACAO RAPIDA 1.4S]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - CAPTURA NATIVA TV]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - MAX COMANDOS V4]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - MAX FALA SEM CORTE PLAYER UNICO]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - MAX_BRAIN VPS PRIMEIRO]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - SEM LOOP MICROFONE TV]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - SINONIMOS CANAIS E BUSCA VPS FTS5]`
- `lib/services/max_assistant_service.dart` -> `[BLINDADO - VOZ NATIVA ANDROID TV]`
- `lib/services/max_memory_service.dart` -> `[BLINDADO - IA MAX V3.5]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - AGRUPAMENTO EM COMPUTE ISOLATE]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - ANO REAL VIEW MAT]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BOOT INSTANTANEO CACHE VITRINE]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BOOT RAPIDO SEM VIEW 57014]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BUSCA FONTES REAIS IGNORA EM BREVE]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BUSCA NA VIEW MATERIALIZADA]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BUSCA ORIGINAL VPS E LISTA M3U]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - BUSCA RAPIDA VPS FTS5]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CACHE MEMORIA ANON KEY]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CACHE TMDB COM CAPA]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CACHE TMDB VAZIA SEM REDE]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CACHE VITRINE COM TV E SPORTS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CANAIS TV ZAPPING]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CAPA LEVE TV W342]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CATALOGO DUPLO SUPABASE VPS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CATALOGO PLATAFORMAS TMDB BR NUVEM]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CHAVE GRUPO UNICA SEM COLISAO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - CLASSIFICACAO ESPELHO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - ESPELHO LEVE 3000]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - ESPORTES SEM FILMES E HUB ESPN VPS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - FALLBACK COMPLETO 341K]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - FILTRO GENERO E TV NUVEM]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - FONTES CURINGA COMPLETO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - FONTES GLOBAIS E LISTAS ISOLADAS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - FONTES TV INDICE EQ]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - GARANTE CANAIS TV VIEW]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - HUB ESPN NUVEM MAT]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - LANCAMENTOS PLATAFORMA NO TOPO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - NUVEM SEM COUNT EXACT 500]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PAGINACAO INFINITA NUVEM MAT]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PAREAMENTO 6 DIGITOS TV CELULAR]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PAREAMENTO RPC TTL USO UNICO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PLATAFORMAS OFICIAIS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PRESERVA FONTES PESSOAIS CANAIS AO VIVO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - PRIORIDADE M3U/TS SOBRE MAGNET]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - RANKING SEMANA MES ANO IMDB]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - REGEXP ESTATICO CPU]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - REGRAS UNIFICADAS TV CELULAR]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - SEM ORDER BY PESADO NA VIEW]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - SUPABASE SOMENTE LEITURA]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TENDENCIA PRESERVA LINKS REAIS]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TENDENCIAS HOJE E SEMANA NO TOPO]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TENDENCIAS SEMPRE GARANTIDAS NA NUVEM]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TENDENCIAS TMDB TOPO FILMES E SERIES]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - THROTTLE SYNC NOTAS 6H]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TMDB CAPA VIA RENDER]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TMDB POSTER COPY]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TMDB POSTER EXTRACT]`
- `lib/services/supabase_service.dart` -> `[BLINDADO - TV AO VIVO COMPLETO]`
- `lib/services/tv_connect_service.dart` -> `[BLINDADO - BACKOFF PROGRESSIVO CONNECT]`
- `lib/services/tv_connect_service.dart` -> `[BLINDADO - CINEMAX CONNECT SERVICO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - ACESSO PERSISTENTE 1 DISPOSITIVO POR CODIGO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - ACESSO USUARIO 12H TOTAL E LISTAS ISOLADAS]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - AVISO EXPIRACAO PLAYER]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - BUSCA CANAL SPORTS NA LISTA USUARIO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - BUSCA MULTI VARIACOES M3U]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - BUSCA NUVEM SEM CACHE VAZIO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - JOGO PELO NOME TIMES PRIMEIRO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - MATCH CANAIS CURTOS TV M3U]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - NORMALIZACAO CANAIS E ESPORTES M3U]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - PARSE M3U ISOLATE ZERO ANR]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - PLATAFORMA ESPN NUVEM PESSOAL]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - REGEXP ESTATICO USUARIO]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - REGRA MESTRA 1: APP SOMENTE ESPELHO DA NUVEM]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - SESSAO SEMPRE ATIVA]`
- `lib/services/usuario_acesso_service.dart` -> `[BLINDADO - SYNC NUVEM RESILIENTE COLD START]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - CACHE IMAGEM LEVE TV]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - FILA CAPAS TMDB SEM DESISTIR]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - FOCUS BOX LEVE TV]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - IGNORA CAPA HOST MORTO]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - LIMITE BUSCA TMDB]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - POSTER FALLBACK TMDB]`
- `lib/widgets/cinema_widgets.dart` -> `[BLINDADO - THROTTLE TMDB]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - BOTAO MIC NATIVO TV]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - CAMPO VOZ CONTROLE TV]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - IA MAX V3.5]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - MAX AUTO ESCUTA TV]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - MAX FALA SEM CORTE PLAYER UNICO]`
- `lib/widgets/max_assistant_overlay.dart` -> `[BLINDADO - MAX TV ESTAVEL]`
- `lib/widgets/perfis_usuario_screen.dart` -> `[BLINDADO - PAREAMENTO 6 DIGITOS TV CELULAR]`

## Regressoes Proibidas (NUNCA REINTRODUZIR)

- `lib/services/supabase_service.dart` -> PROIBIDO `criado_em.desc.nullslast` (Timeout 57014 Supabase)
- `lib/services/supabase_service.dart` -> PROIBIDO `rawRows = >[]` (Sintaxe corrompida)
- `lib/services/live_sports_service.dart` -> PROIBIDO `return canaisSports.first;` (Chute canal esportivo aleatorio (Bloco 24))
- `lib/screens/tv_home_screen.dart` -> PROIBIDO `?? _resolverCanalAoVivoParaJogo(jogo)` (Fallback aleatorio na TV (Bloco 24))

## Ultimos 12 Commits
```
e2b1515 fix: trocar isSerie por isSerieFlag em ObraAgrupada
4c3b642 Build: adiciona mirror oficial Google Maven Central para evitar erro 429
cb5dc09 Sports fixos, match M3U completo e prioridade M3U/TS sobre torrent
59d56f1 Sports: trava os 3 jogos principais do dia e remove encerrados
301ce8f Build: nova versao para atualizacao dos aplicativos
7453424 Max: endpoint /max_brain na VPS com fallback Supabase
bbb5d7d Max: endpoint /max_brain na VPS com fallback Supabase
c3ed3d6 Max: sinonimos de canais, abertura direta e busca VPS FTS5
a0a7568 Salva progresso no botao voltar do topo e adiciona fallback local 10s
5c218b5 Sessao sempre ativa, corrige botao ESPN e adiciona HBO/Max e TNT Sports
15415b7 Congela gravacoes no Supabase mantendo apenas leitura
ebfd2b0 Integra VPS FTS5, health check de canais, relay de resgate e cache TMDB/VTT
```

