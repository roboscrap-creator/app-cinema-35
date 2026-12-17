# CEREBRO DE MEMORIAS & DNA DO CINEMAX (`app-cinema-35`)

> **ESTE ARQUIVO E O DNA PERMANENTE DO APLICATIVO.**
> Toda nova aba de IA (Gemini, Claude ou qualquer engenheiro) DEVE ler este arquivo junto com `GEMINI_MANUAL.md`, `HANDOFF_GEMINI.md` e `scripts/blindagem_irrevogavel.json` ANTES de propor ou alterar qualquer linha de codigo.

## 1. REGRAS INEGOCIAVEIS (DNA DO PROJETO)

1. **SO INCREMENTAR, MELHORAR E EVOLUIR — NUNCA REGREDIR:**
   - Jamais remover, desfazer, enfraquecer ou contornar qualquer contrato marcado com `// [BLINDADO - ...]` ou listado em `scripts/blindagem_irrevogavel.json`.
   - Toda alteracao deve passar por `python3 scripts/selar_blindagem.py && python3 scripts/verificar_blindagem.py && python3 scripts/gerar_handoff.py` antes do commit.
2. **NAO ALTERAR LAYOUT NEM ESTRUTURA VISUAL SEM PEDIDO EXPLICITO:**
   - Melhorias de performance, memoria, rede, player, foco e seguranca devem ser estritamente INTERNAS, preservando a identidade visual do app.
3. **PARIDADE OBRIGATORIA TV (TCL ANDROID TV) <-> CELULAR:**
   - Toda melhoria, correcao ou recurso novo deve funcionar com a mesma qualidade no Modo TV/Cinema (controle remoto D-pad + voz) e no Modo Celular.
4. **FILOSOFIA NUVEM-PRIMEIRO (APP ULTRA-LEVE NOS APARELHOS):**
   - Empurrar o maximo possivel de carga, paginacao, views materializadas, EPG, tendencias e cache para a nuvem (Supabase, Backend FastAPI no Render, OVH VPS Relay, Gcore CDN) para rodar liso em TVs modestas.
5. **NUNCA MOSTRAR "EM BREVE" SE EXISTE LINK REAL NO CATALOGO:**
   - Tendencias TMDB (Hoje/Semana) entram no topo, mas o app SEMPRE pesquisa todos os links reais (M3U, MP4, CDN, Torrent/Magnet) em `catalogo_midia` antes de exibir "Em Breve".
6. **COMANDOS TERMUX SEGUROS:**
   - Sempre usar comandos de 1 linha (`zlib+base64`, <= 1.6 KB, zero `<` ou `>`, zero `/tmp`, zero colagem multi-linha).
7. **DIARIO CONTINUO:**
   - Toda correcao — por menor que seja — deve ser registrada neste `DIARIO_DNA_CINEMAX.md` (via `python3 scripts/registrar_diario.py "titulo" "detalhe"`) e sincronizada no `HANDOFF_GEMINI.md`.

## 2. INFRAESTRUTURA OFICIAL DO ECOSSISTEMA

- **App CineMAX (TV + Celular):** `~/app-cinema-35` | Repo: `roboscrap-creator/app-cinema-35` (APK via GitHub Actions)
- **Backend RoboScrap (FastAPI/Render):** `~/roboscrap-backend` | `https://roboscrap-backend-l9t8.onrender.com`
- **Admin RoboScrap 3.5:** `~/roboscrap` (Flutter Android com busca TMDB e detector de duplicidade)
- **Supabase PostgreSQL:** `https://kuziampmbltqdqkqyrlb.supabase.co` (`catalogo_midia`, `catalogo_agrupado_mat`, `contas_pareamento`, `comandos_tv`)
- **VPS OVHcloud (Relay HTTPS/Caddy):** `https://vps-e2db130e.vps.ovh.ca` (IP `51.161.161.190`, user `ubuntu`)
- **CDN Gcore:** `https://my-site-j3onbxy9.gcorecdn.com`
- **Blindagem HMAC:** Chave local `~/.cinemax_blindagem.key` + GitHub Secret `BLINDAGEM_MASTER_KEY`

## 3. DIARIO CRONOLOGICO DE EVOLUCAO & CORRECOES

- **Blocos 11-23:** Espelho leve 3000, microfone nativo TCL, timeout 7s + fallback relay OVH, pareamento 6 digitos TV<->Celular (`contas_pareamento`), botao Atualizar OTA, paridade TV<->Celular, selagem HMAC irrevogavel nos 3 repositorios.
- **Bloco 24 (EPG Dia Todo Rigoroso):** `get_simple_data_table` no backend (120 canais esportivos, exige ambos os times no mesmo programa + janela +-90 min); app so exibe canal EPG confirmado.
- **Bloco 25 (Tendencias TMDB Hoje/Semana + Auto Em Breve):** Backend `/tmdb/trending` + `/tmdb/sync-tendencias`; app coloca Tendencias Hoje/Semana no topo de Filmes e Series.
- **Blocos 26-28 (Materialized View + Paginacao Infinita 60 em 60):** Criada `public.catalogo_agrupado_mat` + indices + `refresh_catalogo_mat()`; fim do timeout `57014`; scroll infinito 60 em 60 na TV e no Celular.
- **Bloco 29 (D-pad 60fps TV):** `_TvFocusCard` em `tv_home_screen.dart` com `ValueNotifier` isolado, sem `BoxShadow` GPU, scroll `85ms`; `tv_aux_screens.dart` preservado com `CinemaFocusBox`.
- **Bloco 30 (Player Hardware Turbo TV):** `enableHardwareAcceleration: true`, `hwdec=auto`, `vd-lavc-fast=yes`, `framedrop=vo`, `video-sync=audio`, buffers separados (Ao Vivo `12 MB / 4s / 0.5s`; VOD `24 MB / 12s`).
- **Bloco 31 (Boot Instantaneo):** Cache local da vitrine em `SharedPreferences` com refresh silencioso em segundo plano.
- **Bloco 32 (CineMAX Connect):** Celular como controle remoto/voz/cast para a TV via `public.comandos_tv` + botao "Enviar p/ TV" e icone Cast no celular.
- **Bloco 33 (Zapping Canal +/- & Mini-Guia no Player):** Teclas `CH+/CH-` (`PageUp/PageDown`) e `Guide/Menu` + chip "Canais" no player (`CinemaPlayerScreen` + `SupabaseService.canaisTvEmMemoria`); `Pular Abertura` ja existente preservado.
- **Bloco 34 (Backend Refresh Mat):** Endpoint `POST /catalog/refresh-mat` no `roboscrap-backend` para atualizar `catalogo_agrupado_mat`.
- **Fix 2026-12-03 A (`[BLINDADO - CHAVE GRUPO UNICA SEM COLISAO]`):** Corrigida colisao de `chaveGrupo` vazia nas Tendencias TMDB em `_mesclarTendenciasEmBreve`, `_obraFromViewRow` e `enriquecerComTmdb`.
- **Fix 2026-12-03 B (`[BLINDADO - CACHE VITRINE COM TV E SPORTS]` + `[BLINDADO - TENDENCIAS SEMPRE GARANTIDAS NA NUVEM]`):** Cache de boot instantaneo atualizado para `v2` incluindo 80 VOD + 120 canais TV/Sports, recusando cache sem TV, e garantindo `/tmdb/trending` carregado antes de montar Filmes/Series.
- **Fix 2026-12-03 C (`[BLINDADO - BUSCA FONTES REAIS IGNORA EM BREVE]` + `[BLINDADO - TENDENCIA PRESERVA LINKS REAIS]` + `[BLINDADO - VERIFICA LINKS REAIS ANTES DE EM BREVE]`):** App sempre busca links reais (M3U/Torrent/CDN) em todo o catalogo por `tmdb_id` e por titulo/prefixo antes de exibir "Em Breve".

## 4. ROADMAP APROVADO (AUDITORIA CLAUDE — 46 BLOCOS, NOTA 7,2 -> META 9,5+/10)

- **Bloco 35 (Performance & Leveza Interna):** Cache em memoria de `getAnonKey()`; throttle 6h no `sync-notas`; trava anti-empilhamento no scroll D-pad (`85ms`); `_agruparDados` em `compute()`; backoff progressivo no CineMAX Connect (`2,5s -> 8s`).
- **Bloco 36 (Corte Radical de RAM no Player & Max):** `_previewPlayer` sob demanda apenas durante arrasto da barra; auto-descarte do player extra da voz da Max apos 2 min ocioso (cancelando subscription).
- **Bloco 37 (OTA Seguro & Build Reproduzivel):** SHA-256 + tamanho no `version.json` e `app_updater_service.dart`; timeout 30s + Cancelar + throttle progresso; TorrServer com tag fixa + SHA-256 no `build_apk.yml`.
- **Bloco 38 (Seguranca Maxima & Nuvem-Primeiro):** `RELAY_KEY` exclusivo via GitHub Secret; pareamento 6 digitos via RPC com TTL e uso unico; notas IMDb embutidas na `catalogo_agrupado_mat` via `LEFT JOIN` (conferindo `COUNT(*)`); chamadas TMDB/elenco via Render com cache.

## 5. REGISTROS RECENTES (APPEND-ONLY)
- **[2026-12-03 22:43] Bloco 35 - Performance e Leveza Interna:** Cache em memoria de getAnonKey, throttle 6h sync-notas, _agruparDados em compute isolate, throttle 85ms scroll D-pad TV e backoff progressivo no CineMAX Connect.
- **[2026-12-03 22:48] Bloco 36 - Corte de RAM no Player e Max:** Auto-descarte do Player libmpv da voz da Max apos 2 min ocioso com cancelamento de StreamSubscription + helper _descartarPreviewPlayer no player_screen.
- **[2026-12-03 23:46] Bloco 37 - OTA Seguro com SHA-256 e Timeout:** Publicacao de sha256 e size_bytes no version.json, timeout 30s por inatividade, throttle UI 1%/250ms e validacao de tamanho + SHA-256 antes do installApk.
- **[2026-12-04 08:51] Bloco 38 - Seguranca Maxima e Busca Materializada:** Removido segredo hardcoded de RELAY_KEY, pareamento 6 digitos via RPC consumir_codigo_pareamento (TTL 10 min e uso unico) e busca migrada de catalogo_agrupado_view para catalogo_agrupado_mat.
- **[2026-12-04 10:15] Bloco 39 - Filtros de Genero e Categorias Reais TV/Sports:** Chip de genero dispara _carregarMaisNuvem(reset: true), generos isolados por aba (sem 24H/Novelas em Filmes/Series/Sports/Animes), e categorias completas de TV/Sports traduzidas na catalogo_agrupado_mat.
- **[2026-12-04 11:06] Bloco 40 - Catalogo Oficial de Plataformas BR na Nuvem:** Integracao com /tmdb/plataforma/{slug} (240 titulos BR cache 6h), cruzamento direto na catalogo_agrupado_mat (32k+ obras), limpeza de (YYYY)/[LEG] no match e ordenacao lancamentos mais recentes primeiro.
- **[2026-12-04 11:36] Fix Hub ESPN na Nuvem:** Conectado hub ESPN direto na catalogo_agrupado_mat (titulo/genero/categoria ilike *espn*) com blindagem [BLINDADO - HUB ESPN NUVEM MAT].
- **[2026-12-04 11:58] Bloco 41 - Transmissao DLNA Universal Sem App na TV:** Criado lib/services/dlna_cast_service.dart (100% Dart puro, descoberta SSDP 2.2s, SOAP SetAVTransportURI + Play/Pause/Stop) e botao Transmitir + Canais na barra superior do player_screen.dart.
- **[2026-12-04 12:27] Bloco 41.2 - DLNA LG webOS Torrent LAN e TS:** Adicionado mapeamento IP LAN para TorrServer 127.0.0.1, MIME video/mp2t para .ts, fallback SetAVTransportURI sem DIDL e ponte HTTP local com headers DLNA.ORG para LG webOS.
- **[2026-12-04 12:55] Fix Stop Local Antes do DLNA:** Encerra _player.stop() + 500ms no celular antes de enviar o video via DLNA para liberar a conexao local (blindado [BLINDADO - STOP LOCAL ANTES DO DLNA]).
- **[2026-12-04 21:32] Fix Banner Rotativo So Lancamentos:** Filtrado banner rotativo da TV (tv_home_screen.dart) e Celular (main.dart) para exibir apenas lancamentos 2025/2026 (ano >= anoAtual - 1).

## [BLINDADO - REGRA MESTRA 1: APP SOMENTE ESPELHO DA NUVEM]
- PROIBIDO baixar, parsear ou manter listas M3U/IPTV completas na RAM do celular/TV.
- Toda lista pessoal deve ser indexada no servidor (Render + Supabase) e consultada item a item sob demanda.
- PROIBIDO Timer.periodic limpando imageCache (usar apenas teto LRU nativo 25MB).
- Toda IA que ler este projeto DEVE alertar o usuario imediatamente se houver violacao.
- **[2026-12-11 09:29] Player Preview, Voltar, Retomada e Favoritos:** Preview scrub 110ms sem cache pesado, saida unica salvando progresso, dialogo Continuar/Inicio com PopScope e favoritos persistidos localmente
- **[2026-12-11 10:51] VPS FTS5, Health Check TV, Relay Contingencia e Cache TMDB/VTT:** VPS atualizada com FTS5, monitor de saude dos canais, /ordenar_fontes, /relay_tv de resgate, cache TMDB e proxy VTT
- **[2026-12-11 12:05] Supabase Somente Leitura:** Cortadas gravacoes de visualizacao, progresso e favoritos no Supabase para aliviar CPU e conexoes
- **[2026-12-11 13:57] Sessao Sempre Ativa, ESPN Home e HBO/TNT Sports:** Mantem sessao sempre ativa com reconexao/reindexacao automatica ate Desconectar, corrige botao ESPN na Home e adiciona HBO/Max e TNT Sports na aba Sports
- **[2026-12-11 14:32] Fix Retomada Botao Voltar e Fallback:** Botao voltar do topo do player passa a salvar progresso via _sairDoPlayer, grava mesmo sem duracao total e detalha le fallback local a partir de 10s
- **[2026-12-11 16:42] Max Sinonimos e Busca VPS FTS5:** Ensina sinonimos de emissoras/canais para a Max, adiciona abertura direta sem verbo e prioriza busca FTS5 na VPS
- **[2026-12-11 17:04] Max Brain na VPS:** Adiciona endpoint /max_brain com FTS5 e sinonimos na VPS e configura o app para consultar a VPS antes do Supabase
- **[2026-12-11 17:36] Max Brain na VPS:** Adiciona endpoint /max_brain com FTS5 e sinonimos na VPS e configura o app para consultar a VPS antes do Supabase
- **[2026-12-11 20:05] Jogos do Dia Fixos e Sem Expirados:** Filtra jogos encerrados/expirados (>2h15), corrige datas HOJE/AMANHA e trava os 3 principais jogos do dia fixos ate acabarem
- **[2026-12-11 20:24] Jogos Fixos, Match M3U e Prioridade M3U/TS:** Trava 3 jogos do dia sem expirados, corrige match multi-variacoes M3U (ex: CB Strike) e prioriza M3U/.ts sobre magnet/torrent
- **[2026-12-11 20:43] Revisao Player: Legendas Fixas e Scrub Rapido:** Salva preferencias de tamanho/cor/estado da legenda no aparelho, evita salto no slider e ativa hr-seek=no no preview

- [BLINDADO - RAM PROVISORIA E IMG PROXY] VPS usa /dev/shm/cinemax_img (300MB, TTL 5m, auto-limpeza 60s), /img-proxy (no-store) e /sessao/limpar. App sem 2o libmpv, imageCache 30/12MB, 2 banners TV Moderno mantidos em 420px.
