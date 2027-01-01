"""Generate Sources/AuraKit/Resources/zonas_aviso.json: the AEMET warning zones that apply to each municipality.

Input is AEMET's zone delimitation (shapefiles, UTM 30N), unzipped into a folder:
https://www.aemet.es/documentos/es/eltiempo/prediccion/avisos/plan_meteoalerta/AEMET-meteoalerta-delimitacion-zonas.zip

    uv run --no-project --with pyshp --with pyproj python scripts/build_warning_zones.py <shapefile folder>

Each municipality gets the land zone containing its coordinates (the nearest one when none does), followed by any
coastal zone of the same community within COAST_KM.
"""
import glob
import json
import math
import pathlib
import sys

import shapefile
from pyproj import Transformer

COAST_KM = 6.0
ROOT = pathlib.Path(__file__).resolve().parent.parent
RESOURCES = ROOT / 'Sources/AuraKit/Resources'


def load_zones(folder):
    to_wgs84 = Transformer.from_crs(32630, 4326, always_xy=True)
    land, coast = {}, {}
    for path in glob.glob(folder + '/*.shp'):
        reader = shapefile.Reader(path, encoding='latin-1')
        names = [field[0] for field in reader.fields[1:]]
        for item in reader.iterShapeRecords():
            code = str(dict(zip(names, item.record))['COD_Z']).strip()
            starts = list(item.shape.parts) + [len(item.shape.points)]
            rings = [[to_wgs84.transform(x, y) for x, y in item.shape.points[a:b]]
                     for a, b in zip(starts, starts[1:])]
            box = (min(p[0] for r in rings for p in r), max(p[0] for r in rings for p in r),
                   min(p[1] for r in rings for p in r), max(p[1] for r in rings for p in r))
            (coast if 'costeras' in path else land)[code] = (box, rings)
    return land, coast


def inside(lon, lat, rings):
    result = False
    for ring in rings:
        for (x1, y1), (x2, y2) in zip(ring, ring[1:] + ring[:1]):
            if (y1 > lat) != (y2 > lat) and lon < (x2 - x1) * (lat - y1) / (y2 - y1) + x1:
                result = not result
    return result


def km_to_outline(lon, lat, box, rings, limit):
    """Distance in km from the point to the nearest edge, or None beyond `limit`."""
    scale_x = 111.32 * math.cos(math.radians(lat))
    if (lon < box[0] - limit / scale_x or lon > box[1] + limit / scale_x
            or lat < box[2] - limit / 110.57 or lat > box[3] + limit / 110.57):
        return None
    best = limit
    for ring in rings:
        for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
            ax, ay = (x1 - lon) * scale_x, (y1 - lat) * 110.57
            bx, by = (x2 - lon) * scale_x, (y2 - lat) * 110.57
            dx, dy = bx - ax, by - ay
            length = dx * dx + dy * dy
            t = 0.0 if length == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / length))
            best = min(best, math.hypot(ax + t * dx, ay + t * dy))
    return best if best < limit else None


def main():
    land, coast = load_zones(sys.argv[1])
    towns = json.loads((RESOURCES / 'municipios.json').read_text())
    table, nearest_used = {}, 0
    for town in towns:
        lon, lat = town['longitude'], town['latitude']
        code = next((c for c, (box, rings) in land.items()
                     if box[0] <= lon <= box[1] and box[2] <= lat <= box[3] and inside(lon, lat, rings)), None)
        if code is None:
            nearest_used += 1
            limit = 50.0
            code = min((d, c) for c, (box, rings) in land.items()
                       if (d := km_to_outline(lon, lat, box, rings, limit)) is not None)[1]
        near = sorted((d, c) for c, (box, rings) in coast.items()
                      if c[:2] == code[:2] and (d := km_to_outline(lon, lat, box, rings, COAST_KM)) is not None)
        table[town['ine']] = [code] + [c for _, c in near]
    out = RESOURCES / 'zonas_aviso.json'
    out.write_text(json.dumps(table, separators=(',', ':'), sort_keys=True) + '\n')
    print(f'{len(table)} municipalities, {len(land)} land and {len(coast)} coastal zones, '
          f'{nearest_used} assigned by nearest outline, '
          f'{sum(len(v) > 1 for v in table.values())} with a coastal zone, {out.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main()
