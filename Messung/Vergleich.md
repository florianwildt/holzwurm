# Messprotokoll: Fotoimport im Vergleich

Stand: 31. Dezember 2026 · Holzwurm 1.0 (1), Scanner Pro 9.1.3, QuickScan 10.0.1, alle auf demselben iPhone

## Ergebnis

Dieselben 24 erzeugten Fotos, in jede App aus der Fotomediathek importiert und ohne Nachbessern als PDF exportiert.

| | Holzwurm | Scanner Pro |
|---|---|---|
| Alle vier Ecken richtig (höchstens 1,5 % daneben) | **24 von 24** | 2 von 24 |
| Größter Eckabstand je Blatt, Median | **0,12 %** | 6,5 % |
| Praktisch nicht zugeschnitten (über 20 % daneben) | 0 | 11 |

Mit 95 % Sicherheit liegt die Trefferquote bei Bildern dieser Art für Holzwurm bei 86 bis 100 %, für Scanner Pro bei 2 bis 26 %.

QuickScan schneidet importierte Fotos nicht von selbst zu und bietet dort nur Zuschneiden von Hand. Es wird deshalb nicht gewertet.

Trefferzahl bei anderen Grenzen:

| Höchster Abstand | 0,5 % | 1 % | 1,5 % | 2 % | 3 % | 5 % |
|---|---|---|---|---|---|---|
| Holzwurm | 24 | 24 | 24 | 24 | 24 | 24 |
| Scanner Pro | 0 | 0 | 2 | 5 | 7 | 11 |

## Was die Zahlen nicht sagen

- **Nur Fotoimport, nicht das Scannen mit der Kamera.** Dort kann Scanner Pro deutlich besser sein. Ein allgemeines „besser als Scanner Pro“ ist damit nicht belegt.
- **Die Fotos sind berechnet, nicht aufgenommen**, und stammen aus demselben Bildgenerator wie die übrigen Messungen von Holzwurm. Die Nummern 5000 bis 5023 waren neu.
- **24 Bilder sind wenig.** Quittungen kommen in diesem Satz nicht vor.
- Drei Blätter haben eine umgeknickte Ecke. Ohne sie steht es 21 zu 2 von 21.
- Die Voreinstellungen von Scanner Pro auf diesem iPhone wurden nicht verändert, aber auch nicht einzeln geprüft.
- Welcher Commit dem installierten Holzwurm zugrunde liegt, wurde nicht festgehalten.

## Verfahren

Die Apps geben keine Eckpunkte heraus. [Vergleich.swift](Vergleich.swift) legt deshalb jeden exportierten Scan auf das Ausgangsfoto und liest ab, wo seine vier Bildecken liegen. An 48 Prüfscans mit bekannten Ecken lag das höchstens 0,037 % daneben. Holzwurm richtet Seiten zusätzlich an Textzeilen aus; dort betrug die Abweichung im Median 0,10 %, höchstens 0,67 %. Das ändert an der Trefferzahl nichts.

Ausgewählt, importiert und exportiert hat ein Testprogramm auf dem iPhone, in jeder App in derselben Reihenfolge. Weil die neuesten Fotos zuerst angetippt wurden, ist die Seitenfolge vor der Auswertung umgekehrt worden. Die Seiten von Scanner Pro wurden zusätzlich in einer Übersicht angesehen, das Bild passt zu den Zahlen.

Messung und Auswertung hat Claude (Opus 5.6) durchgeführt, keine unabhängige Stelle.

- [vergleich.sh](vergleich.sh): Testfotos erzeugen und Exporte auswerten
- [Ergebnisse/vergleich-5000-24.jsonl](Ergebnisse/vergleich-5000-24.jsonl): Rohdaten, eine Zeile je Bild und App

## Runde 2: echtes Papier

Zehn gedruckte Belege, mit der Kamera gescannt in Holzwurm, Scanner Pro, QuickScan, „Dateien“ und „Notizen“. Vorlage ist [Druckbogen.pdf](Druckbogen.pdf), Seite 1 ist der Laufzettel.

### Vor der Messung festgelegt

- **Richtig** ist ein Blatt, wenn alle vier Ecken höchstens 1,5 % der Blattdiagonale neben der Papierecke liegen, auf A4 also 5,5 mm. Bezugsgröße ist hier das Blatt, in Runde 1 war es das Foto; die Prozentwerte beider Runden sind deshalb nicht direkt vergleichbar.
- Gezählt wird der erste Scan jedes Blatts ohne Korrektur von Hand. Eine Seite, die sich nicht zuordnen lässt, wird angesehen und mit Grund aufgeführt, nicht stillschweigend weggelassen.
- Blatt 7 (umgeknickte Ecke) steht getrennt, weil die Apps die Aufgabe dort verschieden verstehen können.
- Drucker versetzen den Inhalt oft um 1 bis 2 mm, also bis etwa 0,5 %. Unterschiede im Median unter 0,5 % gelten deshalb nicht als Vorsprung.
- Zerknülltes und gefaltetes Papier ist nicht eben, dort ist die Messung ungenauer als auf glatten Blättern.
- Zehn Blätter zeigen nur große Unterschiede sicher.

An zehn Prüfscans mit bekanntem Schnittfehler wich die Auswertung höchstens 0,038 % ab, alle Blätter wurden richtig zugeordnet. Diese Prüfscans waren berechnet, nicht fotografiert. Programm: [Papier.swift](Papier.swift).

### Ergebnis

Gemessen am 31. Dezember 2026 auf einem iPhone, je App ein Durchgang mit der Kamera.

**Auf glatten, frei liegenden Blättern schneiden alle fünf Apps ähnlich genau zu. Ein Vorsprung von Holzwurm ist nicht belegt. Auf einem Papierstapel scheitern alle, Holzwurm am deutlichsten.**

| Blatt | Holzwurm | Scanner Pro | QuickScan | Dateien | Notizen |
|---|---|---|---|---|---|
| 1 Holztisch | 0,90 % | 0,76 % | 0,62 % | 1,39 % | 1,34 % |
| 3 helle Fläche | 0,91 % | 1,46 % | 0,97 % | 1,82 % | 1,20 % |
| 4 gemustert | 0,43 % | 0,82 % | 0,16 % | 1,01 % | 0,93 % |
| 9 zwischen Gegenständen | 0,43 % | 0,79 % | 0,19 % | 0,96 % | 0,66 % |
| 10 wenig Licht | 0,73 % | 0,87 % | 0,46 % | 1,26 % | 1,73 % |
| **5 Papierstapel** | 19,8 % | 14,7 % | 19,0 % | 19,9 % | 20,1 % |

Auf Blatt 5 enthalten vier Apps zusätzlich fremdes Papier, der Beleg selbst bleibt vollständig. Nur bei Holzwurm fehlen der Briefkopf und Teile am rechten Rand. Die Ursache ist inzwischen behoben, siehe [Papierstapel](README.md#papierstapel-31-dezember-2026). Die Tabelle zeigt weiter den Stand beim Scannen.

**Nach dem vorab festgelegten Kriterium** (1,5 %, ohne Blatt 7) stünde es Holzwurm 7, Scanner Pro 6, QuickScan 5, Dateien 4, Notizen 4 von 9. Diese Rangfolge taugt nicht als Beleg, aus drei Gründen:

- Das Verfahren nimmt ein ebenes Blatt an. Von Hand abgelesene Papierecken zeigten, dass der Maßstab auf den Blättern 2, 6 und 8 selbst um 2 bis 5 % danebenliegt. Auch auf Blatt 3 ist er für die 1,5-%-Grenze zu ungenau.
- Holzwurm biegt gewölbte Seiten gerade und wird dafür auf den Blättern 2 und 8 belohnt. Das ist ein Vorteil für den Scan, aber kein Beleg für besser gefundene Ecken.
- Die Unterschiede sind bei so wenigen Blättern statistisch nicht belastbar (Trefferzahl, gepaarter Test: p mindestens 0,25). Bei einer Grenze von 2 % lägen Holzwurm und Scanner Pro gleichauf.

**Blinde Sichtprüfung.** Ein zweiter Durchgang mit Claude beurteilte alle 50 Scans, ohne die App-Namen zu kennen:

| Zuschnitt | Holzwurm | Scanner Pro | QuickScan | Dateien | Notizen |
|---|---|---|---|---|---|
| gut / leichte Mängel / schlecht | 9 / 0 / 1 | 8 / 1 / 1 | 7 / 2 / 1 | 5 / 3 / 2 | 5 / 3 / 2 |

Beim Zuschnitt setzte die Prüfung Scanner Pro knapp vor Holzwurm, weil Holzwurm auf Blatt 5 Inhalt verliert. Bei der Bildqualität stand Holzwurm knapp vorn: Schatten waren fast ganz entfernt, die Schrift überall lesbar. Scanner Pro löschte auf Blatt 9 einzelne Buchstaben aus. „Dateien“ und „Notizen“ schnitten auf Blatt 7 Text ab. Es ist ein Urteil nach Augenmaß, kein Messwert.

**Lesbarkeit** (nachträglich dazugenommen): Ohne Blatt 5 fand die Texterkennung in allen Apps fast gleich viele der 285 gedruckten Zeilen wieder, zwischen 265 und 268.

### Grenzen

- Je App nur ein Durchgang mit freier Hand. Abstand und Winkel waren nicht gleich.
- In „Dateien“ liegt Blatt 5 als letzte Seite. Ob es ein zweiter Versuch war, ist nicht festgehalten.
- Der genaue Stand des installierten Holzwurm wurde nicht notiert.
- Blätter, Lagen und Kriterien stammen vom Projekt selbst, Messung und Prüfungen von Claude (Opus 5.6). Eine unabhängige Stelle war nicht beteiligt.
- Der Druck kann den Inhalt versetzen. Das benachteiligt Apps, die etwas außerhalb schneiden, und schont solche, die innerhalb schneiden.

Die Scans werden nicht veröffentlicht, weil auf dem Stapel private Unterlagen lesbar sind. Rohdaten: [Ergebnisse/papier-10.jsonl](Ergebnisse/papier-10.jsonl).

## Runde 3: neuer Holzwurm gegen die alten Scans der anderen Apps

Stand: 31. Dezember 2026. Holzwurm hat dieselben zehn Blätter noch einmal gescannt (sechste Reihe, 39 Aufnahmen). Die Scans der anderen vier Apps stammen unverändert aus Runde 2. Gemessen ist die PDF, die Holzwurm auf dem iPhone abgelegt hat, also vor der späteren Korrektur der Stapelsuche.

**Auswahl:** Viele Fotos der Reihe sind absichtlich schräg aufgenommen. Gewertet wird je Blatt das Foto mit der kleinsten Kameraneigung, berechnet aus der Lage des Blatts im Originalfoto. Die zehn gewählten Fotos sind höchstens 4,7 Grad geneigt: Seiten 6, 15, 22, 24, 16, 8, 35, 30, 28 und 37 für Blatt 1 bis 10. Bei Seite 20 ließ sich die Neigung nicht berechnen. Die Auswahl entstand nach der ersten Messung, folgt aber nur dem Winkel. Mit der alten Regel, dem ersten Scan je Blatt, ist die Trefferzahl gleich.

| Größter Eckabstand | Holzwurm neu | Holzwurm Runde 2 | Scanner Pro | QuickScan | Dateien | Notizen |
|---|---|---|---|---|---|---|
| 1 Holztisch | 0,36 % | 0,90 % | 0,76 % | 0,62 % | 1,39 % | 1,34 % |
| 2 dunkle Fläche * | 1,06 % | 0,83 % | 0,96 % | 3,23 % | 3,52 % | 4,08 % |
| 3 helle Fläche | 0,41 % | 0,91 % | 1,46 % | 0,97 % | 1,82 % | 1,20 % |
| 4 gemustert | 0,53 % | 0,43 % | 0,82 % | 0,16 % | 1,01 % | 0,93 % |
| 5 Papierstapel | **0,44 %** | 19,8 % | 14,7 % | 19,0 % | 19,9 % | 20,1 % |
| 6 zerknüllt * | 1,08 % | 2,84 % | 2,69 % | 4,49 % | 5,75 % | 6,66 % |
| 7 Ecke geknickt (nicht gezählt) | 2,10 % | 3,41 % | 1,76 % | 3,35 % | 10,4 % | 11,3 % |
| 8 gefaltet * | 1,25 % | 1,11 % | 1,55 % | 2,51 % | 3,69 % | 3,23 % |
| 9 zwischen Gegenständen | 0,32 % | 0,43 % | 0,79 % | 0,19 % | 0,96 % | 0,66 % |
| 10 wenig Licht | 0,61 % | 0,73 % | 0,87 % | 0,46 % | 1,26 % | 1,73 % |
| **richtig (höchstens 1,5 %), ohne Blatt 7** | **9 von 9** | 7 | 6 | 5 | 4 | 4 |
| Median der glatten Blätter 1, 3, 4, 9, 10 | 0,41 % | 0,73 % | 0,82 % | 0,46 % | 1,26 % | 1,20 % |
| wiedergefundene Zeilen, alle zehn Blätter | 297 von 316 | 291 | 297 | 294 | 294 | 295 |

\* Papier nicht eben, der Maßstab ist dort ungenau (siehe Runde 2).

- **Papierstapel:** Nur Holzwurm schneidet das oberste Blatt sauber aus. Alle anderen Apps nehmen fremdes Papier mit.
- **Glatte Blätter:** Holzwurm und QuickScan liegen gleichauf; auf den Blättern 4, 9 und 10 ist QuickScan genauer.
- **Lesbarkeit:** kein nennenswerter Unterschied.

**Sichtprüfung:** Je Blatt lagen die fünf Scans zufällig gemischt nebeneinander, das Urteil stand vor dem Auflösen fest. Ergebnis gut / leichte Mängel / schlecht: Holzwurm 9 / 1 / 0, Scanner Pro 9 / 0 / 1, QuickScan 6 / 3 / 1, Dateien und Notizen je 1 / 7 / 2. Der Maßstab ist strenger als in Runde 2, die Zahlen sind nicht vergleichbar. Auf den Blättern 9 und 10 hat Holzwurm die Schatten am saubersten entfernt. Auf Blatt 6 sieht Scanner Pro ruhiger aus, dort bleiben bei Holzwurm farbige Falten.

**Fehler von Holzwurm, die dabei auffielen:**

- **Blatt 4:** Die glatte Ecke unten rechts ist weiß übermalt, das Wort „Teppich)“ fehlt. Das Füllen umgeknickter Ecken griff, obwohl nichts geknickt ist. Keine andere App verliert dort Inhalt.
- **Blätter 2 und 7:** Die Tabellenzeilen haben zwischen Text und Betrag eine Stufe.

Nachtrag: Beides ist im Stand danach behoben, siehe [Gerade Zeilen, Ecken und Ränder](README.md#gerade-zeilen-ecken-und-ränder-31-dezember-2026). Der Vergleich oben zeigt den Stand davor.

### Grenzen

- **Holzwurm hatte einen Vorteil.** Es wurde zwischen Runde 2 und der sechsten Reihe an genau diesen zehn Blättern verbessert und mehrfach geprüft. Die anderen Apps hatten einen Durchgang. Wie gut Holzwurm auf unbekannten Blättern abschneidet, zeigt das nicht.
- Von Holzwurm lagen je Blatt drei bis sieben Fotos vor, aus denen das geradeste gewählt wurde. Wie gerade die Kamera bei den anderen Apps gehalten wurde, ist unbekannt.
- Nicht gleichzeitig gescannt: Licht und Lage der Blätter können sich verändert haben.
- Von den schrägen Stapelfotos derselben Reihe waren zwei falsch zugeschnitten (18 und 19). Das ist inzwischen behoben, hier aber nicht gewertet.
- Neun Blätter sind wenig: Gegen Scanner Pro (9 zu 6) und QuickScan (9 zu 5) ist die Trefferzahl statistisch nicht gesichert (gepaarter Test: p = 0,25 und 0,13).
- Messung und Sichtprüfung stammen von Claude (Opus 5.6). Die Sichtprüfung war nicht unabhängig, der Stil einzelner Apps ist erkennbar.

Rohdaten aller 39 Aufnahmen: [Ergebnisse/papier-reihe6.jsonl](Ergebnisse/papier-reihe6.jsonl).
