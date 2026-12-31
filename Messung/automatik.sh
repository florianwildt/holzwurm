#!/bin/zsh
# Aufruf: ./automatik.sh <Ordner mit 1.heic, 2.heic, …> <Anzahl>
set -e
folder=${1:A}; count=$2; cd "${0:A:h}"; work=$(mktemp -d)
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macosx27.0 ../Holzwurm/Kern/*.swift Automatik.swift -o $work/automatik
run() { for s in 0 1 2 3 4; do $work/automatik $folder $s $1 $count > $work/$1$s & done; wait; sort -n $work/$1[0-4] }
# Nach dem Bauen lädt die Texterkennung einmal lange; das darf die Messung nicht verfälschen.
$work/automatik $folder 0 ruhig 1 > /dev/null
run ruhig | awk '$2 >= 0 { g++; t += $2 } END { printf "ruhig gehalten: löst bei %d von %d aus, im Mittel nach %.1f Bildern\n", g, NR, t / g }'
run schwenk | awk '$2 >= 0 { g++ } END { printf "in Bewegung: löst bei %d von %d aus\n", g, NR }'
run leer | awk '$2 >= 0 { g++ } END { printf "ohne Blatt: löst bei %d von %d aus\n", g, NR }'
run wechsel | awk '$4 == 1 { a++ } $5 == 1 { b++ } END { printf "Seite genau einmal aufgenommen: %d von %d, danach die nächste: %d von %d\n", a, NR, b, NR }'
