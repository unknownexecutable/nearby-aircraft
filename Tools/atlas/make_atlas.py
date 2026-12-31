#!/usr/bin/env python3
"""Creates the atlas, a SQLite database with airports, airlines, aircraft types, cities and map lines.

Usage: make_atlas.py <folder of fetch.sh> <world.sqlite>
"""
import csv
import json
import math
import re
import sqlite3
import sys
import unicodedata
from pathlib import Path

import aircraft_types

SCHEMA = """
-- The most important airports have the smallest numbers.
CREATE TABLE airport(
    id INTEGER PRIMARY KEY, icao TEXT NOT NULL, iata TEXT NOT NULL, name TEXT NOT NULL, city TEXT NOT NULL,
    country TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, elevation REAL NOT NULL,
    kind INTEGER NOT NULL, has_scheduled_service INTEGER NOT NULL, search_text TEXT NOT NULL
);
CREATE INDEX airport_icao ON airport(icao);
CREATE INDEX airport_iata ON airport(iata);
CREATE INDEX airport_latitude ON airport(latitude);

-- The two ends of each runway. The coordinates are missing for some small airports.
-- The displacement is the distance in feet from the end of the runway to the threshold, where the landing begins.
CREATE TABLE runway(
    airport INTEGER NOT NULL REFERENCES airport,
    designator1 TEXT NOT NULL, latitude1 REAL, longitude1 REAL, elevation1 REAL NOT NULL, displacement1 REAL NOT NULL,
    designator2 TEXT NOT NULL, latitude2 REAL, longitude2 REAL, elevation2 REAL NOT NULL, displacement2 REAL NOT NULL,
    length REAL NOT NULL, width REAL NOT NULL, surface INTEGER NOT NULL, is_lighted INTEGER NOT NULL
);
CREATE INDEX runway_airport ON runway(airport);

CREATE TABLE airline(
    icao TEXT PRIMARY KEY, iata TEXT NOT NULL, name TEXT NOT NULL, search_text TEXT NOT NULL
) WITHOUT ROWID;

-- The names of the airframes and shapes are those of the enumerations `Airframe` and `AircraftShape` in the engine. The shape is
-- empty if the type looks like most others of its airframe. The daily count is the number of aircraft that the stations of
-- adsb.lol receive in the whole world on an average day.
CREATE TABLE aircraft_type(
    code TEXT PRIMARY KEY, name TEXT NOT NULL, airframe TEXT NOT NULL, engine_count INTEGER NOT NULL,
    is_military INTEGER NOT NULL, daily_count REAL NOT NULL, shape TEXT NOT NULL, blade_count INTEGER NOT NULL
) WITHOUT ROWID;

-- The most important cities have the smallest numbers.
CREATE TABLE city(
    id INTEGER PRIMARY KEY, name TEXT NOT NULL, country TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL,
    search_text TEXT NOT NULL
);

-- Transponder addresses. A block can contain smaller blocks, which are more precise.
CREATE TABLE address_block(first INTEGER NOT NULL, last INTEGER NOT NULL, country TEXT NOT NULL);

-- Lines are encoded as polylines. They are split into pieces, so that a map only reads what it shows.
CREATE TABLE map_line(
    detail INTEGER NOT NULL, layer INTEGER NOT NULL, is_disputed INTEGER NOT NULL,
    south REAL NOT NULL, north REAL NOT NULL, west REAL NOT NULL, east REAL NOT NULL, points TEXT NOT NULL
);
CREATE INDEX map_line_area ON map_line(detail, south, north, west, east);
"""

# The folder of this script, with the names and numbers that no other source has.
TOOLS = Path(__file__).parent
AIRPORT_KINDS = {"large_airport": 0, "medium_airport": 1, "small_airport": 2, "seaplane_base": 3, "heliport": 4}
UNKNOWN, PAVED, UNPAVED, WATER = range(4)
COAST, LAKE, COUNTRY, STATE = range(4)
WORLD, CONTINENT, REGION = range(3)
# The number of decimals of the encoded points, and the tolerance for simplifying them in degrees.
PRECISION = {WORLD: (2, 0), CONTINENT: (3, 0.004), REGION: (3, 0.0015)}

# Letters that Unicode does not decompose. The engine replaces those in a typed text in the same way.
LETTERS = str.maketrans({"ø": "o", "ł": "l", "đ": "d", "ð": "d", "þ": "th", "æ": "ae", "œ": "oe", "ı": "i", "ħ": "h"})
# How many people write these letters on a keyboard without them.
DIGRAPHS = str.maketrans({"ä": "ae", "ö": "oe", "ü": "ue", "ø": "oe", "å": "aa"})
# What many people write instead of a word.
SYNONYMS = {
    "SAINT": "ST", "ST": "SAINT", "SINT": "ST", "SAINTE": "STE", "STE": "SAINTE",
    "FORT": "FT", "FT": "FORT", "MOUNT": "MT", "MT": "MOUNT",
    "INTERNATIONAL": "INTL", "INTL": "INTERNATIONAL", "AIR FORCE BASE": "AFB", "AFB": "AIR FORCE BASE",
    "AIR RESERVE BASE": "ARB", "NAVAL AIR STATION": "NAS", "MARINE CORPS AIR STATION": "MCAS",
}

SOURCES = [
    (WORLD, COAST, "ne_110m_coastline"),
    (WORLD, LAKE, "ne_110m_lakes"),
    (WORLD, COUNTRY, "ne_110m_admin_0_boundary_lines_land"),
    (CONTINENT, COAST, "ne_50m_coastline"),
    (CONTINENT, LAKE, "ne_50m_lakes"),
    (CONTINENT, COUNTRY, "ne_50m_admin_0_boundary_lines_land"),
    (CONTINENT, STATE, "ne_50m_admin_1_states_provinces_lines"),
    (REGION, COAST, "ne_10m_coastline"),
    (REGION, COAST, "ne_10m_minor_islands_coastline"),
    (REGION, LAKE, "ne_10m_lakes"),
    (REGION, COUNTRY, "ne_10m_admin_0_boundary_lines_land"),
    (REGION, STATE, "ne_50m_admin_1_states_provinces_lines"),
]


def read_csv(path):
    with open(path, encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def number(text, minimum, maximum, default=None):
    try:
        value = float(text)
    except ValueError:
        return default
    return value if minimum <= value <= maximum else default


def clean(name):
    """Removes repeated spaces and invisible characters. A few names were encoded twice."""
    try:
        name = name.encode("cp1252").decode("utf-8")
    except UnicodeError:
        pass
    return "".join(c for c in " ".join(name.split()) if c.isprintable())


def spellings(name):
    """The ways to write a name in capital letters without accents and punctuation."""
    name = unicodedata.normalize("NFC", clean(name).casefold())
    # `Zürich` is `ZURICH` or `ZUERICH`, `O'Hare` is `OHARE` or `O HARE`, and `D.C.` is `DC` or `D C`.
    names = [name.translate(LETTERS), name.translate(LETTERS | DIGRAPHS)]
    for variant in (re.sub("['’‘ʻ`´.]", "", names[0]), names[0], names[1]):
        letters = "".join(c for c in unicodedata.normalize("NFKD", variant) if not unicodedata.combining(c))
        words = " ".join(re.findall("[A-Z0-9]+", letters.upper()))
        yield words
        for word, synonym in SYNONYMS.items():
            yield re.sub(rf"\b{word}\b", synonym, words)


def search_text(*names):
    """All spellings of the names. Each one starts with `|`, and there is a space before and after each word."""
    texts = dict.fromkeys(text for name in names for text in spellings(name) if text)
    return "|" + "|".join(f" {text} " for text in texts)


def surface(text):
    text = text.upper()
    if "WATER" in text or text.startswith("WAT"):
        return WATER
    if text.startswith(("ASP", "CON", "PEM", "BIT", "TAR", "PAV", "CEM", "PCC", "MAC")):
        return PAVED
    return UNPAVED if text and not text.startswith("U") else UNKNOWN


def runways(rows, airport_id, latitude, longitude, elevation):
    def is_near(end):
        """Whether the end of a runway is within nine miles of the airport. Everything else is a mistake."""
        if None in end:
            return False
        east = ((end[1] - longitude + 180) % 360 - 180) * math.cos(math.radians(latitude))
        return math.hypot(east, end[0] - latitude) < 0.15

    for row in sorted(rows, key=lambda row: (-number(row["length_ft"], 0, 65535, 0), row["le_ident"])):
        end1 = number(row["le_latitude_deg"], -90, 90), number(row["le_longitude_deg"], -180, 180)
        end2 = number(row["he_latitude_deg"], -90, 90), number(row["he_longitude_deg"], -180, 180)
        if end1 == end2 or not is_near(end1) or not is_near(end2):
            end1 = end2 = None, None
        length = number(row["length_ft"], 0, 65535, 0)
        yield (
            airport_id,
            row["le_ident"], *end1, number(row["le_elevation_ft"], -2000, 30000, elevation),
            number(row["le_displaced_threshold_ft"], 0, length / 2, 0),
            row["he_ident"], *end2, number(row["he_elevation_ft"], -2000, 30000, elevation),
            number(row["he_displaced_threshold_ft"], 0, length / 2, 0),
            length, number(row["width_ft"], 0, 65535, 0),
            surface(row["surface"]), row["lighted"] == "1",
        )


def public_local_code(row):
    """The code of the FAA, such as `L35` for Big Bear City."""
    return row["local_code"] if row["iso_country"] == "US" and len(row["local_code"]) == 3 else ""


def add_airports(database, folder):
    runway_rows = {}
    for row in read_csv(folder / "runways.csv"):
        if row["closed"] != "1":
            runway_rows.setdefault(row["airport_ref"], []).append(row)

    def is_included(row):
        kind = AIRPORT_KINDS.get(row["type"])
        # The volunteers mark most mistakes in the name, which always has to be in Latin letters. A large airport without a
        # runway is one, too. KR-1113 is an airport in South Korea with a location in Inner Mongolia. IA80 and US-7483 are
        # copies of IA8 and O48.
        is_mistake = (
            re.search(r"duplicate|bogus|\[closed\]", row["name"], re.IGNORECASE)
            or not re.search("[A-Za-z]", row["name"])
            or (kind == 0 and row["id"] not in runway_rows)
            or row["ident"] in ("KR-1113", "IA80", "US-7483")
        )
        if kind is None or is_mistake:
            return False
        # Private airstrips have neither a known code nor scheduled flights. In the United States, their codes have four
        # characters, and those of public airports without an ICAO code have three.
        has_code = row["iata_code"] or row["icao_code"] or (kind < 4 and public_local_code(row))
        return kind < 2 or has_code or row["scheduled_service"] == "yes"

    def importance(row):
        # Nothing tells how many people use an airport, but only the busy ones have many long runways.
        length = sum(number(runway["length_ft"], 0, 65535, 0) for runway in runway_rows.get(row["id"], []))
        return AIRPORT_KINDS[row["type"]], row["scheduled_service"] != "yes", -length, row["ident"]

    rows = sorted(filter(is_included, read_csv(folder / "airports.csv")), key=importance)
    for airport_id, row in enumerate(rows):
        latitude, longitude = float(row["latitude_deg"]), float(row["longitude_deg"])
        elevation = number(row["elevation_ft"], -2000, 30000, 0)
        # Small airports have a national code instead of one from ICAO, or only a number of the source, such as `US-1231`.
        faa = public_local_code(row)
        national = row["gps_code"] if len(row["gps_code"]) == 4 else row["ident"]
        icao = row["icao_code"] or (faa if faa and "-" in national else national)
        database.execute(
            "INSERT INTO airport VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                airport_id, icao, row["iata_code"], clean(row["name"]), clean(row["municipality"]), row["iso_country"],
                latitude, longitude, elevation, AIRPORT_KINDS[row["type"]], row["scheduled_service"] == "yes",
                search_text(
                    row["name"],
                    " ".join([row["municipality"], *dict.fromkeys([row["iata_code"], faa])]),
                    *row["keywords"].split(","),
                ),
            ),
        )
        database.executemany(
            "INSERT INTO runway VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            runways(runway_rows.get(row["id"], []), airport_id, latitude, longitude, elevation),
        )


def add_airlines(database, folder):
    for row in read_csv(folder / "airlines.csv"):
        if len(row["ICAO"]) == 3 and row["ICAO"].isalpha() and row["Name"]:
            database.execute(
                "INSERT OR IGNORE INTO airline VALUES (?, ?, ?, ?)",
                (row["ICAO"], row["IATA"], clean(row["Name"]), search_text(row["Name"])),
            )


def add_aircraft_types(database, folder):
    models = [model for path in sorted(folder.glob("types-*.csv")) for model in read_csv(path)]
    names = aircraft_types.names(models) | {row["code"]: row["name"] for row in read_csv(TOOLS / "type_names.csv")}
    daily_counts = {row["code"]: float(row["count"]) for row in read_csv(TOOLS / "type_counts.csv")}
    engine_counts = aircraft_types.engine_counts(models)
    shapes = {row["code"]: row for row in read_csv(TOOLS / "type_shapes.csv")}
    for code, airframe, is_military in aircraft_types.classified(models):
        shape = shapes.pop(code, {})
        # Most helicopters have four blades.
        blade_count = int(shape.get("blades") or 4) if airframe == "helicopter" else 0
        row = code, names[code], airframe, engine_counts[code], is_military, daily_counts.get(code, 0)
        database.execute(
            "INSERT INTO aircraft_type VALUES (?, ?, ?, ?, ?, ?, ?, ?)", (*row, shape.get("shape", ""), blade_count)
        )
    if shapes:
        sys.exit(f"type_shapes.csv contains unknown types: {', '.join(shapes)}")


def add_address_blocks(database, folder):
    for row in read_csv(folder / "code-blocks.csv"):
        if row["CountryISO2"] not in ("", "ZZ"):
            block = int(row["Start"], 16), int(row["Finish"], 16), row["CountryISO2"]
            database.execute("INSERT INTO address_block VALUES (?, ?, ?)", block)


def features(folder, name):
    with open(folder / f"{name}.geojson", encoding="utf-8") as file:
        return [feature for feature in json.load(file)["features"] if feature["geometry"]]


def add_cities(database, folder):
    cities = features(folder, "ne_10m_populated_places")
    cities.sort(key=lambda city: (city["properties"]["SCALERANK"], -city["properties"]["POP_MAX"], city["properties"]["NAME"]))
    for city_id, city in enumerate(cities):
        properties = city["properties"]
        longitude, latitude = city["geometry"]["coordinates"][:2]
        # Cities in disputed areas have no country.
        country = properties["ISO_A2"] if properties["ISO_A2"].isalpha() else ""
        # The English name has too many mistakes to be shown. The last one is a former or local name. For a station in
        # Antarctica, it is the country that runs it.
        names = [properties["NAME"], properties["NAME_EN"], properties["NAMEALT"]]
        if country != "AQ":
            names.append(properties["NAMEPAR"])
        row = city_id, clean(properties["NAME"]), country, latitude, longitude, search_text(*filter(None, names))
        database.execute("INSERT INTO city VALUES (?, ?, ?, ?, ?, ?)", row)


def lines(geometry):
    kind, coordinates = geometry["type"], geometry["coordinates"]
    if kind == "LineString":
        return [coordinates]
    if kind in ("MultiLineString", "Polygon"):
        return coordinates
    return [ring for polygon in coordinates for ring in polygon]


def simplified(points, tolerance):
    """The algorithm of Douglas and Peucker. Longitudes are scaled to the length of a degree at the latitude."""
    if len(points) < 3 or tolerance == 0:
        return points
    is_kept = [False] * len(points)
    is_kept[0] = is_kept[-1] = True
    stack = [(0, len(points) - 1)]
    if points[0] == points[-1]:
        # A closed line is divided at the point farthest from its start.
        farthest = max(range(len(points)), key=lambda index: math.dist(points[index], points[0]))
        is_kept[farthest] = True
        stack = [(0, farthest), (farthest, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        if last - first < 2:
            continue
        x0, y0 = points[first]
        scale = max(0.05, math.cos(math.radians(y0)))
        dx, dy = (points[last][0] - x0) * scale, points[last][1] - y0
        squared_length = dx * dx + dy * dy
        largest, farthest = tolerance * tolerance, None
        for index in range(first + 1, last):
            x, y = (points[index][0] - x0) * scale, points[index][1] - y0
            share = min(1, max(0, (x * dx + y * dy) / squared_length)) if squared_length else 0
            squared_distance = (x - share * dx) ** 2 + (y - share * dy) ** 2
            if squared_distance > largest:
                largest, farthest = squared_distance, index
        if farthest is not None:
            is_kept[farthest] = True
            stack += [(first, farthest), (farthest, last)]
    return [point for point, keep in zip(points, is_kept) if keep]


def encoded(points):
    """Google's encoded polyline format, for points that have already been multiplied by a power of ten."""
    text, last_x, last_y = [], 0, 0
    for x, y in points:
        for change in (y - last_y, x - last_x):
            value = ~(change << 1) if change < 0 else change << 1
            while value >= 0x20:
                text.append(chr((0x20 | value & 0x1F) + 63))
                value >>= 5
            text.append(chr(value + 63))
        last_x, last_y = x, y
    return "".join(text)


def add_map_lines(database, folder):
    rows = []
    for detail, layer, name in SOURCES:
        decimals, tolerance = PRECISION[detail]
        scale = 10**decimals
        for feature in features(folder, name):
            kind = (feature["properties"].get("FEATURECLA") or "").lower() if layer == COUNTRY else ""
            if "lease" in kind:
                continue
            is_disputed = any(word in kind for word in ("disputed", "indefinite", "control", "breakaway", "claim", "overlay", "unrec"))
            for line in lines(feature["geometry"]):
                points = []
                for x, y in simplified([tuple(point[:2]) for point in line], tolerance):
                    point = round(x * scale), round(y * scale)
                    if not points or point != points[-1]:
                        points.append(point)
                for start in range(0, len(points) - 1, 63):
                    piece = points[start : start + 64]
                    xs, ys = [x / scale for x, _ in piece], [y / scale for _, y in piece]
                    rows.append((detail, layer, is_disputed, min(ys), max(ys), min(xs), max(xs), encoded(piece)))
    database.executemany("INSERT INTO map_line VALUES (?, ?, ?, ?, ?, ?, ?, ?)", sorted(rows))


def main():
    folder, target = Path(sys.argv[1]), Path(sys.argv[2])
    target.unlink(missing_ok=True)
    database = sqlite3.connect(target)
    database.executescript(SCHEMA)
    for add in (add_airports, add_airlines, add_aircraft_types, add_address_blocks, add_cities, add_map_lines):
        add(database, folder)
    database.commit()
    database.execute("VACUUM")
    for table in ("airport", "runway", "airline", "aircraft_type", "city", "address_block", "map_line"):
        print(table, database.execute(f"SELECT count(*) FROM {table}").fetchone()[0])
    database.close()
    print(target, target.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
