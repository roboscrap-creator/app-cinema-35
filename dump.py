import os, pathlib

PROJ = pathlib.Path.home() / "app-cinema-35"
OUT = pathlib.Path.home() / "storage" / "downloads" / "cinemax_codigo"

IGNORE_DIRS = {"node_modules", ".git", "build", "dist", ".expo", ".next",
               "vendor", "__pycache__", "venv", ".venv", "env", ".dart_tool",
               ".gradle", "Pods", "ios", "android"}

EXTS = {".js", ".jsx", ".ts", ".tsx", ".json", ".html", ".css", ".py", ".php",
        ".java", ".kt", ".dart", ".sh", ".md", ".sql", ".txt", ".xml",
        ".gradle", ".yml", ".yaml", ".env"}

def keep(p):
    for part in p.relative_to(PROJ).parts[:-1]:
        if part in IGNORE_DIRS:
            return False
    if p.name.startswith(".env"):
        return True
    return p.suffix.lower() in EXTS

def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for f in OUT.glob("cinemax_parte_*.txt"):
        f.unlink()

    files = sorted(p for p in PROJ.rglob("*") if p.is_file() and keep(p))
    print("Arquivos encontrados:", len(files))

    part, lines_in_part, n = [], 0, 0
    parts = []

    def flush():
        nonlocal part, lines_in_part, n
        if not part:
            return
        n += 1
        path = OUT / f"cinemax_parte_{n:02d}.txt"
        path.write_text("\n".join(part), encoding="utf-8", errors="replace")
        parts.append(path)
        part, lines_in_part = [], 0

    for p in files:
        rel = p.relative_to(PROJ)
        try:
            txt = p.read_text(encoding="utf-8", errors="replace")
        except Exception as e:
            txt = f"(erro ao ler: {e})"
        block = [f"===== {rel} ====="] + txt.splitlines() + [""]
        part.extend(block)
        lines_in_part += len(block)
        if lines_in_part >= 1200:
            flush()
    flush()

    for p in parts:
        print(p, p.stat().st_size, "bytes")
    print("Total de partes:", len(parts))

main()
