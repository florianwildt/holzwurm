#!/bin/zsh
# Aufruf: ./messen.sh [Anzahl, Standard 300] [erste Bildnummer, Standard 1000] [bilder]
set -e
cd "${0:A:h}"; count=${1:-300}; first=${2:-1000}; work=$(mktemp -d)
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macosx27.0 ../Holzwurm/Kern/*.swift Messung.swift -o $work/messung
# Aufwärmen: Beim ersten Start übersetzt macOS die Vision-Modelle, dabei kann die Texterkennung leer bleiben. Dieser Lauf zählt nicht.
touch $work/r0.jsonl; $work/messung 0 1 0 1 $work; rm $work/r0.jsonl
for s in 0 1 2 3; do : > $work/r$s.jsonl; $work/messung $s 4 $first $count $work $3 & done; wait
# Der Kern-Commit steht im Dateinamen, damit ältere Ergebnisse erhalten bleiben. Mit ungesicherten Änderungen am Kern entsteht nur eine Probe.
commit=$(git log -1 --format=%h -- ../Holzwurm/Kern); target=Ergebnisse/bilder-$first-$count-$commit.jsonl
[[ -n $(git status --porcelain -- ../Holzwurm/Kern) ]] && commit+=" mit Änderungen" target=$work/probe.jsonl
python3 auswerten.py $work $target "$commit"
echo "\nRohdaten: $target"
[[ -n $3 ]] && echo "Bilder: $work"
exit 0
