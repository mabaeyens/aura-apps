"""Builds Sources/AuraKit/Resources/playas.json, the table of the beaches AEMET forecasts.

Usage: python3 scripts/build_beaches.py

The input is AEMET's public list of beaches, read here at build time only. Each row of the output is
[beach id, name, municipality INE code, latitude, longitude].
"""

import csv
import io
import json
import re
import urllib.request
from pathlib import Path

URL = "https://www.aemet.es/documentos/es/eltiempo/prediccion/playas/Playas_codigos.csv"
OUTPUT = Path(__file__).resolve().parent.parent / "Sources/AuraKit/Resources/playas.json"


def degrees(text):
    """'43º 22' 14"' to decimal degrees; west and south are negative."""
    d, m, s = (int(part) for part in re.findall(r"\d+", text)[:3])
    return round((d + m / 60 + s / 3600) * (-1 if text.strip().startswith("-") else 1), 4)


def main():
    request = urllib.request.Request(URL, headers={"User-Agent": "research-client"})
    with urllib.request.urlopen(request, timeout=120) as response:
        text = response.read().decode("latin-1")
    rows = [[row["ID_PLAYA"].strip(), row["NOMBRE_PLAYA"].strip(), row["ID_MUNICIPIO"].strip(),
             degrees(row["LATITUD"]), degrees(row["LONGITUD"])]
            for row in csv.DictReader(io.StringIO(text), delimiter=";")]
    if len(rows) < 500 or not all(r[0].isdigit() and len(r[0]) == 7 and len(r[2]) == 5 and r[1] for r in rows):
        raise SystemExit(f"unexpected beach list ({len(rows)} rows); nothing written")
    OUTPUT.write_text(json.dumps(rows, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(rows)} beaches in {len({r[2] for r in rows})} towns")


if __name__ == "__main__":
    main()
