#!/usr/bin/env python3
import sys, datetime
p = "DIARIO_DNA_CINEMAX.md"
if len(sys.argv) < 3:
    print('Uso: python3 scripts/registrar_diario.py "Titulo" "Descricao detalhada"')
    raise SystemExit(1)
ts = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
entry = f"- **[{ts}] {sys.argv[1]}:** {sys.argv[2]}\n"
with open(p, "a", encoding="utf-8") as f:
    f.write(entry)
print("OK: Registrado no DIARIO_DNA_CINEMAX.md ->", entry.strip())
