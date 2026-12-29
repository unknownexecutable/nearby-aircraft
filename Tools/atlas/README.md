# Atlas

Creates `world.sqlite`, the database of airports, runways, airlines, aircraft types, cities, coasts and borders in the engine:

```sh
Tools/atlas/fetch.sh /tmp/atlas
Tools/atlas/make_atlas.py /tmp/atlas Packages/NearbyAircraftKit/Sources/NearbyAircraftCore/Atlas/Resources/world.sqlite
swift test --package-path Packages/NearbyAircraftKit --filter "Atlas|Airframe"
```

The comments in `make_atlas.py` describe the tables. `aircraft_types.py` contains the rules that assign each aircraft type to an airframe. An update once or twice a year is enough, because runways and airlines rarely change.

| Data | Source | License |
| --- | --- | --- |
| Airports and runways | [OurAirports](https://ourairports.com/data/) | Public domain |
| Coasts, lakes, borders and cities | [Natural Earth](https://www.naturalearthdata.com) | Public domain |
| Airlines, aircraft types and address blocks | [Virtual Radar Server standing data](https://github.com/vradarserver/standing-data) | CC0 1.0 |

All large and medium airports are included, and the small ones with an ICAO or IATA code, with scheduled flights, or with a code of the FAA for public airports. Private airstrips are not.
