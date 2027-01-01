"""Builds Sources/AuraKit/Resources/stations.json, the table the keyless app uses to find the weather
station nearest to a place.

Usage: python3 scripts/build_stations.py

Both inputs are public www.aemet.es files, read here at build time only:
coordinates come from the bulk observation archive, names from the latest-data page.
"""

import io
import json
import re
import tarfile
import time
import urllib.request
from pathlib import Path

HOST = "https://www.aemet.es"
PAGE = "/es/eltiempo/observacion/ultimosdatos"
OUTPUT = Path(__file__).resolve().parent.parent / "Sources/AuraKit/Resources/stations.json"


def get(path):
    request = urllib.request.Request(HOST + path, headers={"User-Agent": "research-client"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def main():
    page = get(PAGE).decode("latin-1")
    names = dict(re.findall(r'\{id: "([0-9A-Z]+)", nombre: "([^"]+)"\}', page))
    archive_path = re.search(r"/es/geojson/download/udat/udat_descarga_\d+\.tar\.gz", page).group(0)
    time.sleep(6)
    coordinates = {}
    with tarfile.open(fileobj=io.BytesIO(get(archive_path)), mode="r:gz") as archive:
        for member in archive.getmembers():
            if not member.isfile() or not member.name.endswith(".geojson"):
                continue
            for feature in json.load(archive.extractfile(member))["features"]:
                code = feature["properties"].get("IDEMA")
                if code:
                    longitude, latitude = feature["geometry"]["coordinates"][:2]
                    coordinates[code] = (round(latitude, 5), round(longitude, 5))
    # Only stations with a name are in the per-station service the app asks.
    stations = [[code, names[code], *coordinates[code]] for code in sorted(coordinates) if code in names]
    if len(stations) < 600:
        raise SystemExit(f"only {len(stations)} stations, refusing to overwrite {OUTPUT.name}")
    OUTPUT.write_text(json.dumps(stations, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"{len(stations)} stations ({len(coordinates)} with coordinates, {len(names)} names)")


if __name__ == "__main__":
    main()
