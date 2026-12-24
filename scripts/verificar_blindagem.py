#!/usr/bin/env python3
import os, sys, json, hmac, hashlib
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MANIFEST_PATH = REPO / "scripts" / "blindagem_irrevogavel.json"
KEY_FILE = Path.home() / ".cinemax_blindagem.key"

def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()

def canonical_payload(data: dict) -> bytes:
    clone = {k: v for k, v in data.items() if k != "assinatura_hmac"}
    return json.dumps(clone, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

def get_master_key() -> str:
    k = os.getenv("BLINDAGEM_MASTER_KEY", "").strip()
    if k:
        return k
    return KEY_FILE.read_text(encoding="utf-8").strip() if KEY_FILE.exists() else ""

if not MANIFEST_PATH.exists():
    print("ERRO FATAL: scripts/blindagem_irrevogavel.json ausente!")
    sys.exit(1)

manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
erros = []

hash_esp = manifest.get("verificador_sha256", "")
if hash_esp and sha256_file(Path(__file__).resolve()) != hash_esp:
    erros.append("VIOLACAO CRITICA: scripts/verificar_blindagem.py adulterado sem Chave Mestra!")

chave = get_master_key()
if not chave and os.environ.get("GITHUB_ACTIONS") == "true":
    erros.append("VIOLACAO CRITICA: BLINDAGEM_MASTER_KEY ausente no GitHub Actions!")
ass = manifest.get("assinatura_hmac", "")
if chave:
    esp = hmac.new(chave.encode("utf-8"), canonical_payload(manifest), hashlib.sha256).hexdigest()
    if not hmac.compare_digest(ass, esp):
        erros.append("VIOLACAO CRITICA: assinatura HMAC de blindagem_irrevogavel.json INVALIDA!")
elif len(ass) != 64:
    erros.append("VIOLACAO CRITICA: manifesto sem assinatura HMAC valida.")

for r in manifest.get("obrigatorios", []):
    arq = REPO / r["arquivo"]
    if not arq.exists():
        erros.append(f"REGRESSAO: arquivo ausente -> {r['arquivo']} ({r['padrao']})")
    elif r["padrao"] not in arq.read_text(encoding="utf-8", errors="replace"):
        erros.append(f"REGRESSAO IRREVOGAVEL em {r['arquivo']}: removido -> {r['padrao']}")

for r in manifest.get("proibidos", []):
    arq = REPO / r["arquivo"]
    if arq.exists() and r["padrao"] in arq.read_text(encoding="utf-8", errors="replace"):
        erros.append(f"REGRESSAO PROIBIDA em {r['arquivo']}: voltou -> {r['padrao']} ({r.get('motivo','')})")

if erros:
    print("BLOQUEADO PELA BLINDAGEM IRREVOGAVEL:\n - " + "\n - ".join(erros))
    sys.exit(1)

modo = "HMAC VERIFICADO" if chave else "CI sem Secret"
print(f"BLINDAGEM IRREVOGAVEL OK: {len(manifest.get('obrigatorios',[]))} contratos, {len(manifest.get('proibidos',[]))} bloqueios [{modo}].")


# [BLINDADO - ESPELHO_PURO_VPS]
def _verificar_espelho_puro_vps():
    import os, re, sys
    erros = []
    sb = "lib/services/supabase_service.dart"
    if os.path.exists(sb):
        txt = open(sb, "r", encoding="utf-8").read()
        if re.search(r"registrarVisualizacao\s*\([^)]*\)\s*async\s*\{\s*return\s*;", txt):
            erros.append("VIOLACAO: return; prematuro em registrarVisualizacao (nao sincroniza na VPS).")
        if re.search(r"alternarFavorito\s*\([^)]*\)\s*async\s*\{[\s\S]{0,600}?return\s+adicionado\s*;\s*(?:try\s*\{)?\s*await\s+http\.(?:post|delete)", txt):
            erros.append("VIOLACAO: return adicionado; prematuro em alternarFavorito (nao sincroniza na VPS).")
    api_tv = "cinemax-smart-tv/js/api.js"
    if os.path.exists(api_tv):
        txt = open(api_tv, "r", encoding="utf-8").read()
        if "if (false && obra.tmdbId)" in txt:
            erros.append("VIOLACAO: /episodios da VPS desativado com if (false && obra.tmdbId).")
    if erros:
        print("\n[BLINDAGEM IRREVOGAVEL - FALHA ESPELHO PURO VPS]")
        for e in erros:
            print(" -", e)
        sys.exit(1)

_verificar_espelho_puro_vps()


# [BLINDADO - DIRETRIZ_GLOBAL_ESPELHO]
def _verificar_diretriz_global_espelho():
    import os, re, sys
    erros = []
    main_dart = "lib/main.dart"
    if os.path.exists(main_dart):
        txt = open(main_dart, "r", encoding="utf-8").read()
        if "imageCache.maximumSizeBytes" not in txt:
            erros.append("VIOLACAO: Teto global imageCache.maximumSizeBytes ausente em lib/main.dart.")
    player = "lib/screens/player_screen.dart"
    if os.path.exists(player):
        txt = open(player, "r", encoding="utf-8").read()
        m = re.search(r"bufferSize\s*:\s*(\d+)\s*\*\s*1024\s*\*\s*1024", txt)
        if m and int(m.group(1)) > 12:
            erros.append(f"VIOLACAO: bufferSize muito alto ({m.group(1)} MB) em player_screen.dart. Maximo permitido: 12 MB.")
    if erros:
        print("\n[BLINDAGEM IRREVOGAVEL - FALHA DIRETRIZ GLOBAL ESPELHO]")
        for e in erros:
            print(" -", e)
        sys.exit(1)

_verificar_diretriz_global_espelho()


# [BLINDADO - ROLAGEM_UNIVERSAL_VPS]
def _verificar_rolagem_universal_vps():
    import os, re, sys
    erros = []
    sb = "lib/services/supabase_service.dart"
    if os.path.exists(sb):
        txt = open(sb, "r", encoding="utf-8").read()
        m = re.search(r"int\s+limite\s*=\s*(\d+)\s*,", txt)
        if m and int(m.group(1)) >= 1000:
            erros.append(f"VIOLACAO: limite inicial muito alto ({m.group(1)}) em carregarCatalogoAgrupado. Maximo: 300.")
        if "carregarPaginaCatalogoNuvem" not in txt:
            erros.append("VIOLACAO: carregarPaginaCatalogoNuvem ausente em supabase_service.dart.")
    tv = "lib/screens/tv_aux_screens.dart"
    if os.path.exists(tv):
        txt = open(tv, "r", encoding="utf-8").read()
        if "_carregarMaisNuvem" not in txt:
            erros.append("VIOLACAO: _carregarMaisNuvem ausente em tv_aux_screens.dart.")
    if erros:
        print("\n[BLINDAGEM IRREVOGAVEL - FALHA ROLAGEM UNIVERSAL VPS]")
        for e in erros:
            print(" -", e)
        sys.exit(1)

_verificar_rolagem_universal_vps()


# [BLINDADO - SEM_PRECACHE_LOCAL]
def _verificar_sem_precache_local():
    import os, sys
    erros = []
    tv = "lib/screens/tv_aux_screens.dart"
    if os.path.exists(tv):
        txt = open(tv, "r", encoding="utf-8").read()
        if "precacheImage(" in txt:
            erros.append("VIOLACAO: precacheImage ativo em tv_aux_screens.dart (acumula capas em RAM).")
    md = "lib/main.dart"
    if os.path.exists(md):
        txt = open(md, "r", encoding="utf-8").read()
        if "memCacheWidth: isTvModerno ? 1280" in txt:
            erros.append("VIOLACAO: memCacheWidth 1280 ativo em main.dart (muito pesado).")
    if erros:
        print("\n[BLINDAGEM IRREVOGAVEL - FALHA SEM PRECACHE LOCAL]")
        for e in erros:
            print(" -", e)
        sys.exit(1)

_verificar_sem_precache_local()
