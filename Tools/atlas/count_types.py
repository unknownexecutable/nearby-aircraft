#!/usr/bin/env python3
"""Counts the aircraft of each type in recorded days of adsb.lol and writes the averages to type_counts.csv.

Usage: count_types.py <day>...

A day is written as 2026.12.17. Its archive has about 3 GB and is not stored. The current numbers are from 2026.03.10, 2026.05.15,
2026.07.18, 2026.09.09, 2026.11.03 and 2026.12.17.
"""
import collections
import csv
import io
import re
import sys
import tarfile
import urllib.error
import urllib.request
import zlib
from pathlib import Path

ARCHIVE = "https://github.com/adsblol/globe_history_{year}/releases/download/v{day}-planes-readsb-prod-0/v{day}-planes-readsb-prod-0.tar"
# These are not types, but what stations on the ground transmit in their place.
OTHERS = {"TWR", "SERV", "GND", "GLIM", "EMER", "DRON"}


class Archive(io.RawIOBase):
    """The parts of an archive one after the other."""

    def __init__(self, day):
        url = ARCHIVE.format(year=day[:4], day=day)
        self.urls = iter(f"{url}.a{letter}" for letter in "abcdefghij")
        self.part = urllib.request.urlopen(next(self.urls))

    def readable(self):
        return True

    def readinto(self, buffer):
        while not (data := self.part.read(len(buffer))):
            try:
                self.part = urllib.request.urlopen(next(self.urls))
            except urllib.error.HTTPError as error:
                if error.code == 404:
                    return 0
                raise
        buffer[: len(data)] = data
        return len(data)


def count(day):
    """Returns how many aircraft of each type have been received on a day."""
    types = collections.Counter()
    with tarfile.open(fileobj=io.BufferedReader(Archive(day), 1 << 20), mode="r|") as archive:
        for file in archive:
            if "trace_full" not in file.name:
                continue
            # The description of the aircraft comes before its path, which is not needed.
            start = zlib.decompressobj(wbits=31).decompress(archive.extractfile(file).read(6000), 3000)
            description = start.split(b'"trace"')[0]
            type_code = re.search(rb'"t":\s*"([A-Z0-9]{2,4})"', description)
            # An address with a tilde is made up by a station.
            if type_code and b'"~' not in description:
                types[type_code[1].decode()] += 1
    return types


def main():
    days = sys.argv[1:]
    if not days:
        sys.exit(__doc__)
    total = collections.Counter()
    for day in days:
        types = count(day)
        print(f"{day}: {sum(types.values())} aircraft of {len(types)} types")
        total += types
    with open(Path(__file__).parent / "type_counts.csv", "w", newline="", encoding="utf-8") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["code", "count"])
        for code, number in sorted(total.items(), key=lambda item: (-item[1], item[0])):
            if code not in OTHERS:
                writer.writerow([code, f"{number / len(days):.1f}"])


if __name__ == "__main__":
    main()
