#!/bin/bash
# Downloads the sources of the atlas.
#
# Usage: fetch.sh <folder>
set -euo pipefail

folder=${1:?The folder for the files is missing.}
mkdir -p "$folder"

download() {
    echo "$1"
    curl --fail --silent --show-error --location --retry 3 --output "$folder/$1" "$2"
}

for name in airports runways; do
    download "$name.csv" "https://raw.githubusercontent.com/davidmegginson/ourairports-data/main/$name.csv"
done

for name in airlines code-blocks; do
    download "$name.csv" "https://raw.githubusercontent.com/vradarserver/standing-data/main/$name/schema-01/$name.csv"
done

# The types whose codes begin with each letter.
for letter in {A..Z}; do
    download "types-$letter.csv" \
        "https://raw.githubusercontent.com/vradarserver/standing-data/main/model-type/schema-01/$letter.csv"
done

for name in \
    110m_coastline 50m_coastline 10m_coastline 10m_minor_islands_coastline \
    110m_lakes 50m_lakes 10m_lakes \
    110m_admin_0_boundary_lines_land 50m_admin_0_boundary_lines_land 10m_admin_0_boundary_lines_land \
    50m_admin_1_states_provinces_lines 10m_populated_places; do
    download "ne_$name.geojson" \
        "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_$name.geojson"
done
