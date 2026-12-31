#!/bin/zsh
# Aufruf: ./wiedererkennung.sh [Ordner mit 1.heic, 2.heic, …] [Blattnummer je Foto, mit Komma getrennt]
# Ohne Angaben: je 30 Paare erzeugter Blätter. Mit Ordner: jedes Foto als Kamerabild gegen alle anderen Fotos.
set -e
folder=${1:+${1:A}}; sheets=$2; cd "${0:A:h}"; work=$(mktemp -d)
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macosx27.0 ../Holzwurm/Kern/*.swift Wiedererkennung.swift -o $work/w
# Aufwärmen: Beim ersten Start eines neuen Programms bleibt die Texterkennung leer.
for n in 1 2; do $work/w erzeugt 0 99 2 > /dev/null; done
if [[ -z $folder ]]; then
  for s in 0 1 2 3 4 5; do $work/w erzeugt $s 6 30 > $work/$s & done; wait
  cat $work/[0-5] | awk '{ n[$1]++; if ($2 == "same") g[$1]++; if ($3 == "same") f[$1]++ } END { for (k in n) printf "%s: wiedererkannt %d von %d, fremdes Blatt gesperrt %d\n", k, g[k], n[k], f[k] }' | sort
else
  for s in 0 1 2 3 4 5; do $work/w lesen $folder $sheets $s 6 $work/$s.json & done; wait
  $work/w vergleichen $work/[0-5].json
fi
