#!/bin/zsh
# Aufruf: ./stapel.sh [Anzahl, Standard 60] [erste Bildnummer, Standard 200]
# Ecken auf erzeugten Papierstapeln: Unter dem obersten Blatt schauen ein bis drei weitere hervor.
set -e
cd "${0:A:h}"; count=${1:-60}; first=${2:-200}; work=$(mktemp -d)
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macosx27.0 ../Holzwurm/Kern/*.swift Messung.swift -o $work/messung
# Aufwärmen: Beim ersten Start eines neuen Programms bleibt die Texterkennung leer.
for n in 1 2; do $work/messung 0 1 5 1 stapel > /dev/null; done
for s in 0 1 2; do $work/messung $s 3 $first $count stapel > $work/$s & done; wait
sort -n $work/[0-2] | awk '{ n++; if ($2 <= .015) g++; else printf "daneben: Bild %s, %.1f %%\n", $1, $2 * 100; if ($3 > .03) l++; t += $4 } END { printf "Ecken richtig: %d von %d, Blatt angeschnitten: %d, Zeit: %.1f s je Bild\n", g, n, l, t / n }'
