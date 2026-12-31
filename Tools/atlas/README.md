# Atlas

Creates `world.sqlite`, the database of airports, runways, airlines, aircraft types, cities, coasts and borders in the engine:

```sh
Tools/atlas/fetch.sh /tmp/atlas
Tools/atlas/make_atlas.py /tmp/atlas Packages/NearbyAircraftKit/Sources/NearbyAircraftCore/Atlas/Resources/world.sqlite
swift test --package-path Packages/NearbyAircraftKit --filter "Atlas|Airframe"
```

The comments in `make_atlas.py` describe the tables. An update once or twice a year is enough, because runways and airlines rarely change.

Four files are maintained by hand or with a tool of their own:

| File | Contents |
| --- | --- |
| `aircraft_types.py` | The rules that assign each aircraft type to an airframe |
| `type_names.csv` | The usual names of the types that are received every day. For the others, the source often has the name of a military version or of a licensed builder |
| `type_shapes.csv` | The types that look different from above than most others of their airframe, and the number of blades of the helicopters that do not have four. The cards and the sight draw them |
| `type_counts.csv` | How many aircraft of each type are in the air on an average day. `count_types.py` counts them in the archive of adsb.lol. The collection takes from it how rare a type is |

| Data | Source | License |
| --- | --- | --- |
| Airports and runways | [OurAirports](https://ourairports.com/data/) | Public domain |
| Coasts, lakes, borders and cities | [Natural Earth](https://www.naturalearthdata.com) | Public domain |
| Airlines, aircraft types and address blocks | [Virtual Radar Server standing data](https://github.com/vradarserver/standing-data) | CC0 1.0 |
| Number of aircraft of each type | [adsb.lol](https://github.com/adsblol/globe_history_2026) | Open Database License 1.0 |

All large and medium airports are included, and the small ones with an ICAO or IATA code, with scheduled flights, or with a code of the FAA for public airports. Private airstrips are not.
