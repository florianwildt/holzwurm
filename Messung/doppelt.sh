#!/bin/zsh
# Aufruf: ./doppelt.sh <Ordner mit 1.heic, 2.heic, …> <Blattnummer je Foto, mit Komma getrennt> [ungefähre Zahl der Folgen, Standard 24]
# Vergleicht die Automatik mit und ohne „Doppelte Seiten vermeiden“. Läuft in Echtzeit und dauert bei 39 Folgen rund vier Minuten.
set -e
folder=${1:A}; sheets=$2; limit=${3:-24}; cd "${0:A:h}"; work=$(mktemp -d)
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -target arm64-apple-macosx27.0 ../Holzwurm/Kern/*.swift Doppelt.swift -o $work/doppelt
# Nach dem Bauen lädt die Texterkennung einmal lange; das darf die Messung nicht verfälschen.
for n in 1 2; do $work/doppelt $folder an 0 99 $sheets 1 > /dev/null; done
for mode in aus an; do
  for s in 0 1 2 3 4 5; do $work/doppelt $folder $mode $s 6 $sheets $limit > $work/$mode$s & done; wait
  sort -n $work/${mode}[0-5] | tee $work/$mode | awk -v m=$mode '{ if ($3 == 1) a++; if ($4 > 0) d++; if ($5 > 0) b++ } END { printf "%s: erstes Blatt genau einmal %d von %d, dasselbe noch einmal %d, nächstes Blatt %d\n", m, a, NR, d, b }'
  awk '$3 != 1 || $5 == 0 || ($2 == "an" && $4 > 0) { print "  auffällig:", $0 }' $work/$mode
done
