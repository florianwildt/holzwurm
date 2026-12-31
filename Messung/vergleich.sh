#!/bin/zsh
# Vergleicht fertige Scans verschiedener Apps an denselben Fotos.
#   ./vergleich.sh bilder 5000 24 <Ordner>   Testfotos ablegen, danach in jede App importieren und unverändert exportieren
#   ./vergleich.sh werten 5000 24 <Ordner>   Export einer App auswerten (eine PDF mit allen Seiten oder ein Bild je Foto)
#   ./vergleich.sh probe 4100 24             Verfahren an Scans mit bekannten Ecken prüfen
#   ./vergleich.sh druck                     Druckbogen Druckbogen.pdf neu erzeugen
#   ./vergleich.sh papier <Ordner>           Scans des Druckbogens auswerten, die Blätter werden am Inhalt erkannt
#   ./vergleich.sh papierprobe               Verfahren für Papier an bekannten Schnittfehlern prüfen
#   ./vergleich.sh originale <Ordner> <Bilder>  Von Holzwurm gespeicherte Originalfotos mit Scan.json gegen den aktuellen Kern prüfen
#   ./vergleich.sh lesbar <Ordner>           Anteil der gedruckten Zeilen, die im Scan lesbar blieben
# Der App-Kern kommt immer aus dem letzten Commit, nicht aus dem Arbeitsstand.
set -e
cd "${0:A:h}"; work=$(mktemp -d); trap 'rm -rf $work' EXIT
git -C .. archive HEAD Holzwurm/Kern | tar -x -C $work
xcrun -sdk macosx swiftc -O -swift-version 6 -parse-as-library -D VERGLEICH -target arm64-apple-macosx27.0 $work/Holzwurm/Kern/*.swift Messung.swift Vergleich.swift Papier.swift -o $work/vergleich
case $1 in
  bilder) mkdir -p $4; for s in 0 1 2 3; do $work/vergleich bilder $(($2 + s * $3 / 4)) $((($s + 1) * $3 / 4 - s * $3 / 4)) $4 & done; wait ;;
  werten) for s in 0 1 2 3; do $work/vergleich werten $2 $3 ${4:A} $s 4 > $work/$s & done; wait; cat $work/[0-3] | sort ;;
  probe) for s in 0 1 2 3; do $work/vergleich probe $(($2 + s * $3 / 4)) $((($s + 1) * $3 / 4 - s * $3 / 4)) > $work/$s & done; wait; cat $work/[0-3] ;;
  druck) $work/vergleich druck Druckbogen.pdf ;;
  papier) for s in 0 1 2 3; do $work/vergleich papier Druckbogen.pdf ${2:A} $s 4 > $work/$s & done; wait; cat $work/[0-3] ;;
  papierprobe) for s in 0 1 2 3; do $work/vergleich papierprobe Druckbogen.pdf $s 4 > $work/$s & done; wait; cat $work/[0-3] | sort -n ;;
  originale) mkdir -p $3; for s in 0 1 2 3; do $work/vergleich originale Druckbogen.pdf ${2:A} $s 4 ${3:A} > $work/$s & done; wait; cat $work/[0-3] ;;
  lesbar) $work/vergleich lesbar Druckbogen.pdf ${2:A} ;;
esac
