# Messprotokoll: Belegerkennung

Stand: 31. Dezember 2026 · Kern-Commit `3f22633` · macOS 27.3.1, Apple M4 Max, Xcode 27.2

## Ergebnis

300 erzeugte Belegfotos, jedes mit bekannter Lösung.

| Ecken | Holzwurm | Apple Vision |
|---|---|---|
| Unversehrte Blätter: alle vier Ecken richtig | **270 von 270** | 263 von 270 (97,4 %) |
| Unversehrte Blätter: Eckabstand, Median | **0,15 %** | 0,44 % |
| Umgeknickte Papierecke: ursprüngliche Ecken gefunden | 30 von 30 | 1 von 30 |

Der Unterschied bei der Trefferzahl ist auf unversehrten Blättern klein, der bei der Genauigkeit deutlich: Holzwurm liegt etwa dreimal so nah an der wahren Ecke. Die umgeknickten Ecken stehen getrennt, weil dort die Aufgabe verschieden verstanden wird. Holzwurm ergänzt die fehlende Ecke, Apple folgt meist der sichtbaren Kante. Das ist kein Fehler von Apple.

| Angaben auf dem Beleg | Holzwurm |
|---|---|
| Dokumenttyp richtig | 300 von 300 |
| Belegdatum richtig | 300 von 300 |
| Unternehmen richtig | 291 von 300 (97,0 %) |
| Alle drei richtig | 291 von 300 (97,0 %) |

Apple Vision liefert diese drei Angaben nicht.

„Apple Vision“ ist Apples Dokumenterkennung für Entwickler (`DetectDocumentSegmentationRequest`), nicht der Scanner in „Dateien“ oder „Notizen“. Auch Holzwurm baut auf Vision auf und prüft dessen Ergebnis mit eigenen Schritten nach.

Bei Bildern dieser Art liegt die wahre Quote mit 95 % Sicherheit in diesen Bereichen: Ecken auf unversehrten Blättern bei Holzwurm 98,6 bis 100 %, bei Apple Vision 94,7 bis 98,7 %; Unternehmen 94,4 bis 98,4 %.

## Was die Zahlen nicht sagen

- **Die Fotos sind berechnet, nicht aufgenommen.** Die Blätter sind glatt und liegen frei. Es fehlen Knitter, Wellen, Hände im Bild, volle Schreibtische, Verwacklung und Handschrift. 100 % bedeutet hier auch, dass die Aufgabe für Holzwurm zu leicht war.
- **Entwickler und Prüfer sind dieselben.** Die Texte der Testbelege wurden in Kenntnis der App geschrieben.
- **Andere Scanner-Apps wurden nicht gemessen.** Aus diesem Protokoll folgt nicht, dass Holzwurm besser ist als eine andere App.
- **Gemessen wurde auf einem Mac**, mit demselben Kern wie in der App. Im iOS-Simulator bricht Apples Bilderkennung mit „Could not create inference context“ ab. Auf einem iPhone wurde nicht gemessen.

## Kriterien

Vor der ersten Messung festgelegt:

- **Ecken:** Alle vier liegen höchstens 1,5 % der Bilddiagonale neben der wahren Ecke, bei 3024 × 4032 Pixeln also 76 Pixel.
- **Typ und Datum:** stimmen genau.
- **Unternehmen:** Der Kernname stimmt. Rechtsform, Akzente und Satzzeichen zählen nicht, ein eindeutiger Teil des Namens genügt.

Wie viele der 270 unversehrten Blätter je nach Grenze als richtig gelten:

| Höchster Abstand | 0,5 % | 1 % | 1,5 % | 2 % | 3 % | 5 % |
|---|---|---|---|---|---|---|
| Holzwurm | 261 | 268 | 270 | 270 | 270 | 270 |
| Apple Vision | 165 | 256 | 263 | 264 | 267 | 269 |

Die Trennung nach umgeknickten Ecken kam erst bei der Nachprüfung dazu. Ohne sie stünde es 300 zu 264, was Apple schlechter aussehen ließe, als es ist.

## Testbilder

| Merkmal | Verteilung |
|---|---|
| Untergrund | je 50 × Holz, grau, dunkel, hell, fast weiß, kariert |
| Belege | 108 Rechnungen, 72 Quittungen, je 15 der übrigen acht Typen |
| Sprachen | 186 deutsch, 42 englisch, 18 französisch, 18 spanisch, 12 italienisch, 12 polnisch, 6 niederländisch, 6 türkisch |
| Störungen | 75 mit Schatten, 30 mit fehlender Papierecke, alle mit Lichtabfall, Unschärfe, Rauschen und JPEG-Verlust |
| Lage | bis 24° gekippt, bis 14° gedreht, jedes zwölfte Bild quer; Perspektive einer 26-mm-Kamera |

Unternehmen, Adressen und Beträge sind erfunden. Jeder Beleg außer den Quittungen enthält eine Empfängeradresse, viele zusätzlich ein zweites, falsches Datum.

Jede Bildnummer ergibt immer dieselbe Szene. Die gezählten Bilder 1000 bis 1299 wurden vorher nicht angesehen; Probeläufe nutzten die Nummern 0 bis 11.

## Fehler

Alle neun Fehler betreffen das Unternehmen auf Quittungen:

| Bilder | Erkannt | Richtig |
|---|---|---|
| 1081, 1187, 1281 | VISA | Marlowe Plumbing |
| 1094, 1095, 1194, 1195, 1294, 1295 | Bon 0815 K2 | Officina Bellandi S.r.l. |

In allen neun Fällen hatten die festen Regeln der App den richtigen Namen gefunden, und Apples Sprachmodell ersetzte ihn. Umgekehrt berichtigte das Modell bei drei kurzen Rechnungen (1071, 1164, 1170) den Dokumenttyp. Ohne Modell wären alle drei Angaben bei 297 von 300 Belegen richtig gewesen.

## Verworfene Läufe

- **Simulator, 12 Bilder:** keine Eckenerkennung möglich, siehe oben.
- **Mac, erster Start:** Während macOS die Vision-Modelle übersetzte, blieb die Texterkennung bei 11 von 12 Bildern leer. Apples Schnittstelle meldet dabei „e5rt_e5_compiler_compile call failed“. Seitdem geht ein Aufwärmlauf voraus, der nicht zählt.
- **Zwei Probeläufe mit überstrahlten Bildern:** Blatt und heller Tisch waren gleich weiß, der Rand also unsichtbar. Der Fehler lag im Bildgenerator und wurde vor der gezählten Messung behoben.

## Nachprüfung

- Die Messung lief zweimal vollständig, alle Ecken und Angaben waren in beiden Läufen gleich. Bei einer späteren Einzelprüfung las die App Bild 1195 richtig, ganz ohne Schwankung ist die Texterkennung also nicht.
- Die Eckabstände wurden aus den gespeicherten Punkten mit einem zweiten Programm neu berechnet, mit demselben Ergebnis.
- Alle 300 Bilder wurden mit eingezeichneten Ecken durchgesehen. Dabei fiel die Sonderrolle der umgeknickten Ecken auf.
- In der gezählten Messung blieb keine Texterkennung leer; die kürzeste lieferte zehn Zeilen.

Messung und Nachprüfung hat Claude (Opus 5.6) durchgeführt, keine unabhängige Stelle.

## Zweiter Stand: Kern-Commit `811fef1`

31. Dezember 2026, derselbe Mac, derselbe Bildgenerator, dieselben Kriterien. Alle Zahlen oben gelten weiter für `3f22633`.

Geändert wurde nach den neun Fehlern oben: Kassenwörter, Bonnummern und Artikelzeilen aus der Antwort des Sprachmodells ersetzen kein Unternehmen mehr, Rechtsformen werden auch mit verwechseltem l, I und 1 erkannt („S.r.I.“), und die Sprache wird Zeile für Zeile bestimmt. Die Eckenerkennung blieb unverändert.

| | Bilder 1000–1299, `3f22633` | Bilder 1000–1299, `811fef1` | Neue Bilder 9000–9299, `811fef1` |
|---|---|---|---|
| Ecken, unversehrte Blätter | 270 von 270 | 270 von 270 | 269 von 270 |
| Ecken, umgeknickte Papierecke | 30 von 30 | 30 von 30 | 30 von 30 |
| Dokumenttyp | 300 von 300 | 300 von 300 | 300 von 300 |
| Belegdatum | 300 von 300 | 300 von 300 | 300 von 300 |
| Unternehmen | 291 von 300 | 300 von 300 | 299 von 300 |
| Alle drei Angaben ohne Sprachmodell | 297 von 300 | 300 von 300 | 299 von 300 |

Apple Vision fand auf den unversehrten neuen Blättern 261 von 270 Mal alle Ecken.

**Die 300 von 300 sind kein unabhängiger Beweis.** Die Fehler dieser Bilder waren vor der Änderung bekannt. Aussagekräftiger ist die neue Reihe, die vorher nicht benutzt wurde. Auch sie stammt aus demselben Generator, mit denselben erfundenen Unternehmen und Texten; nur Zusammenstellung, Daten, Lage und Licht sind neu. Bei Bildern dieser Art liegt die wahre Quote beim Unternehmen danach mit 95 % Sicherheit zwischen 98,1 und 99,9 %.

Die beiden Fehler der neuen Reihe:

- **9098:** Eine Ecke lag 3,1 % der Bilddiagonale daneben (dunkler Untergrund mit Schatten). Typ, Unternehmen und Datum stimmten.
- **9142:** Die Texterkennung las „Pfefferkom“ statt „Pfefferkorn“.

Entwickelt wurde mit den Bildern 3000 bis 3099 (Unternehmen vorher 98, nachher 100 von 100) und den gelesenen Texten der Bilder 4000 bis 4399. Jede gezählte Reihe lief mit diesem Stand einmal. Keine Texterkennung blieb leer. Die Ecken der Bilder 1000 bis 1299 stimmen mit der ersten Messung Punkt für Punkt überein. Die Eckabstände wurden aus den Rohdaten mit einem zweiten Programm nachgerechnet; die neuen Bilder wurden nicht einzeln angesehen.

Rohdaten: [Bilder 1000–1299](Ergebnisse/bilder-1000-300-811fef1.jsonl), [Bilder 9000–9299](Ergebnisse/bilder-9000-300-811fef1.jsonl)

## Dritter Stand: Kern-Commit `bfa8da2`

31. Dezember 2026, derselbe Mac, derselbe Bildgenerator, dieselben Kriterien. Anlass waren die beiden Fehler der Bilder 9098 und 9142.

- **9098:** Eine dünne helle Linie im Hintergrund lief in die Papierecke, und die Ecke rutschte an deren Ende. Solche dünnen Anhängsel zählen jetzt nicht mehr zum Papier.
- **9142:** Die große Kopfzeile war richtig gelesen, das Kleingedruckte zweimal falsch, und die Mehrheit gewann. Schreibweisen, die die Texterkennung leicht verwechselt (rn und m, l, I und 1, 0 und O), zählen jetzt zusammen, und die größte gilt.

| | Bilder 1000–1299 | Bilder 9000–9299 | Neue Bilder 20000–20299 |
|---|---|---|---|
| Ecken, unversehrte Blätter | 270 von 270 | 270 von 270 | 270 von 270 |
| Ecken, umgeknickte Papierecke | 30 von 30 | 30 von 30 | 30 von 30 |
| Dokumenttyp | 300 von 300 | 300 von 300 | 300 von 300 |
| Belegdatum | 300 von 300 | 300 von 300 | 299 von 300 |
| Unternehmen | 300 von 300 | 300 von 300 | 300 von 300 |
| Alle drei Angaben ohne Sprachmodell | 300 von 300 | 300 von 300 | 298 von 300 |

Nur die neue Reihe war vorher unbenutzt; bei den beiden anderen waren die Fehler bekannt. Alle drei Angaben zusammen stimmten dort bei 299 von 300 Belegen, mit 95 % Sicherheit liegt die wahre Quote bei Bildern dieser Art zwischen 98,1 und 99,9 %. Für die Ecken auf unversehrten Blättern sind es 98,6 bis 100 %. Apple Vision fand dort 265 von 270 Mal alle Ecken. Auch hier gilt: derselbe Generator, dieselben erfundenen Unternehmen und Texte.

**Fehler der neuen Reihe:** Bei Bild 20145 las Vision die Zeile mit dem Rechnungsdatum nicht. Die App nahm das einzige andere Datum, die Fälligkeit.

Zusätzlich wurden Linien von zufälligen Papierecken aus ins Bild gezeichnet (5 bis 26 Pixel breit, verschieden hell). Falsche Ecken auf je 200 Bildern: in der Entwicklungsreihe 5000 bis 5199 vorher 32, nachher 3; auf den Bildern 6000 bis 6199, an denen nichts eingestellt wurde, vorher 38, nachher 2. Diese Probe gehört nicht zu `messen.sh`.

Gemessen wurde in einem sauberen Klon des Commits, jede Reihe einmal. Keine Texterkennung blieb leer. Gegenüber `811fef1` änderten sich in den beiden alten Reihen nur die Ecken von Bild 9098. Die Eckabstände wurden mit einem zweiten Programm nachgerechnet.

Rohdaten: [Bilder 1000–1299](Ergebnisse/bilder-1000-300-bfa8da2.jsonl), [Bilder 9000–9299](Ergebnisse/bilder-9000-300-bfa8da2.jsonl), [Bilder 20000–20299](Ergebnisse/bilder-20000-300-bfa8da2.jsonl)

## Vierter Stand: Kern-Commit `bc8263b`

31. Dezember 2026, derselbe Mac, derselbe Bildgenerator, dieselben Kriterien. Anlass war der Fehler bei Bild 20145.

- **Ausgelassene Zeilen:** Apples schnelle Suche nach Schriftstellen (`DetectTextRectanglesRequest`) fand die fehlende Zeile. Stellen, zu denen kein Text vorliegt, werden jetzt als enger Ausschnitt nachgelesen.
- **Fristen:** Ein Datum, dessen Beschriftung nur Fälligkeit, Gültigkeit, Lieferfrist oder Geburt nennt, gilt nie mehr als Belegdatum. Bleibt keines übrig, verwendet die App wie bisher bei Belegen ohne Datum den Tag des Scans.

| | Bilder 1000–1299 | Bilder 9000–9299 | Bilder 20000–20299 | Neue Bilder 50000–50299 |
|---|---|---|---|---|
| Ecken, unversehrte Blätter | 270 von 270 | 270 von 270 | 270 von 270 | 270 von 270 |
| Ecken, umgeknickte Papierecke | 30 von 30 | 30 von 30 | 30 von 30 | 30 von 30 |
| Dokumenttyp | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| Belegdatum | 300 von 300 | 300 von 300 | 300 von 300 | 299 von 300 |
| Unternehmen | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| Alle drei Angaben ohne Sprachmodell | 300 von 300 | 300 von 300 | 299 von 300 | 299 von 300 |

Nur die neue Reihe war vorher unbenutzt. Alle drei Angaben zusammen stimmten dort bei 299 von 300 Belegen, mit 95 % Sicherheit liegt die wahre Quote bei Bildern dieser Art zwischen 98,1 und 99,9 %. Apple Vision fand dort auf den unversehrten Blättern 263 von 270 Mal alle Ecken. Auch hier gilt: derselbe Generator, dieselben erfundenen Unternehmen und Texte.

**Fehler der neuen Reihe:** Bei Bild 50004 hängte Vision dem Belegdatum eine Ziffer an („2026-03-081“). Die App nahm das Datum der Rechnung, auf die sich die Gutschrift bezieht. Dieser Fehler ist mit diesem Stand nicht behoben.

**Nicht behoben ist auch:** Fehlt das Belegdatum, kann die App weiterhin das Datum eines erwähnten anderen Belegs oder Termins nehmen, etwa „Ihre Bestellung vom …“.

Entwickelt wurde mit den Bildern 40000 bis 40399; dort war das Datum vorher und nachher 400 von 400 Mal richtig. Weil Vision selten eine Zeile auslässt, wurde dort zusätzlich die Zeile mit dem Belegdatum aus dem gelesenen Text entfernt. Ohne sie blieb das Datum vorher bei 97, nachher bei 264 von 400 Belegen leer; Fristen nahm die App nachher in keinem Fall mehr. Der zweite Blick kostete dort im Mittel 0,02 Sekunden je Seite. Diese Probe gehört nicht zu `messen.sh`.

Gemessen wurde in einem sauberen Klon des Commits, jede Reihe einmal. Keine Texterkennung blieb leer. Gegenüber `bfa8da2` änderte sich in den drei alten Reihen bei Ecken und Angaben nur das Datum von Bild 20145; auf fünf Bildern wurden zusätzliche Zeilen gelesen. Die Eckabstände wurden mit einem zweiten Programm nachgerechnet.

Rohdaten: [Bilder 1000–1299](Ergebnisse/bilder-1000-300-bc8263b.jsonl), [Bilder 9000–9299](Ergebnisse/bilder-9000-300-bc8263b.jsonl), [Bilder 20000–20299](Ergebnisse/bilder-20000-300-bc8263b.jsonl), [Bilder 50000–50299](Ergebnisse/bilder-50000-300-bc8263b.jsonl)

## Fünfter Stand: Kern-Commit `55796ee`

31. Dezember 2026, derselbe Mac, derselbe Bildgenerator, dieselben Kriterien. Anlass war der Fehler bei Bild 50004: Vision las „2026-03-081“.

- **Nachlesen:** Hat ein Datum eine Ziffer zu viel, wird die Zeile als enger Ausschnitt noch einmal gelesen, wie bisher schon bei fremden Buchstaben („202ął“). Hinter Wörtern wie Artikel-Nr., Rechnungsnummer oder Konto gilt so eine Zahl nicht als Datum.
- **Offen lassen:** Bleibt ein als Datum beschriftetes Datum unlesbar, gibt die App kein anderes, schwächer belegtes Datum aus. Welche Ziffer falsch ist, rät sie nicht.

| | Bilder 1000–1299 | Bilder 9000–9299 | Bilder 20000–20299 | Bilder 50000–50299 | Neue Bilder 70000–70299 |
|---|---|---|---|---|---|
| Ecken, unversehrte Blätter | 270 von 270 | 270 von 270 | 270 von 270 | 270 von 270 | 269 von 270 |
| Ecken, umgeknickte Papierecke | 30 von 30 | 30 von 30 | 30 von 30 | 30 von 30 | 30 von 30 |
| Dokumenttyp | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| Belegdatum | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| Unternehmen | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| Alle drei Angaben ohne Sprachmodell | 300 von 300 | 300 von 300 | 299 von 300 | 300 von 300 | 300 von 300 |

Nur die neue Reihe war vorher unbenutzt. Alle drei Angaben zusammen stimmten dort bei 300 von 300 Belegen, mit 95 % Sicherheit liegt die wahre Quote bei Bildern dieser Art zwischen 98,7 und 100 %. Für die Ecken auf unversehrten Blättern sind es 97,9 bis 99,9 %. Apple Vision fand dort 263 von 270 Mal alle Ecken. Auch hier gilt: derselbe Generator, dieselben erfundenen Unternehmen und Texte.

**Fehler der neuen Reihe:** Bei Bild 70086 (Holz mit Schatten) lag eine Ecke 4,3 % der Bilddiagonale daneben. Typ, Unternehmen und Datum stimmten. Die Eckenerkennung wurde in diesem Stand nicht geändert.

Entwickelt wurde mit den Bildern 40000 bis 40399 (Datum 400 von 400 richtig) und mit ausgedachten Textzeilen. Visions angehängte Ziffer ist selten; ihre Behandlung ist deshalb vor allem an diesen Textzeilen und an Bild 50004 geprüft.

Gemessen wurde in einem sauberen Klon des Commits. Beim ersten Lauf der Reihen 70000, 1000 und 9000 lief zeitweise ein anderes Programm mit Texterkennung auf demselben Mac. Diese drei Reihen wurden deshalb allein wiederholt; Ecken, Angaben und Zeilenzahlen waren in beiden Läufen gleich, die Rohdaten stammen aus der Wiederholung. Keine Texterkennung blieb leer. Gegenüber `bc8263b` änderte sich in den vier alten Reihen bei Ecken und Angaben nur das Datum von Bild 50004. Die Eckabstände wurden mit einem zweiten Programm nachgerechnet.

Rohdaten: [Bilder 1000–1299](Ergebnisse/bilder-1000-300-55796ee.jsonl), [Bilder 9000–9299](Ergebnisse/bilder-9000-300-55796ee.jsonl), [Bilder 20000–20299](Ergebnisse/bilder-20000-300-55796ee.jsonl), [Bilder 50000–50299](Ergebnisse/bilder-50000-300-55796ee.jsonl), [Bilder 70000–70299](Ergebnisse/bilder-70000-300-55796ee.jsonl)

## Sechster Stand: Kern-Commit `4444b8f`

31. Dezember 2026, derselbe Mac, derselbe Bildgenerator, dieselben Kriterien. Anlass waren die offene Lücke bei erwähnten Daten und der Eckenfehler bei Bild 70086.

- **Erwähnte Daten:** „Ihre Bestellung vom …“, „Rechnung 12 vom …“ auf einer Mahnung oder ein Termin im Brieftext gelten nicht mehr als Belegdatum. Auf einer Rechnung meint „Rechnung Nr. 12 vom …“ weiterhin den Beleg selbst.
- **Breite Fugen:** Bei 70086 lief wie bei 9098 eine Fuge in die Papierecke, nur breiter. Entfernt die feine Reinigung der Maske nichts, folgt jetzt eine gröbere.

| Bilder | Ecken, unversehrt | Ecken, umgeknickt | Dokumenttyp | Belegdatum | Unternehmen | Alle drei Angaben ohne Sprachmodell |
|---|---|---|---|---|---|---|
| 1000–1299 | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| 9000–9299 | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| 20000–20299 | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 299 von 300 |
| 50000–50299 | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| 70000–70299 | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| 80000–80299 | 270 von 270 | 29 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |
| **110000–110299, neu** | 270 von 270 | 30 von 30 | 300 von 300 | 300 von 300 | 300 von 300 | 300 von 300 |

Nur die letzte Reihe war vorher unbenutzt. Mit 95 % Sicherheit liegt die wahre Quote bei Bildern dieser Art für alle drei Angaben zwischen 98,7 und 100 %, für die Ecken auf unversehrten Blättern zwischen 98,6 und 100 %, auf umgeknickten zwischen 88,6 und 100 %. Apple Vision fand dort auf den unversehrten Blättern 260 von 270 Mal alle Ecken. Auch hier gilt: derselbe Generator, dieselben erfundenen Unternehmen und Texte. Fehlerfreie Reihen heißen nicht, dass die Erkennung fehlerfrei ist.

**Zwischenstand `c37aa35`:** Die Reihe 80000 bis 80299 war zuerst als neue Reihe für diesen Stand gemessen, mit 298 von 300 richtigen Ecken. Dabei zeigte sich, dass die gröbere Reinigung umgeknickte Ecken verschieben konnte (70013 und 80003). Seit `4444b8f` gilt sie nur, wenn sie wirklich ein breites Anhängsel entfernt. Weil die Reihe zur Korrektur beitrug, zählt sie nicht mehr als unbenutzt.

**Bleibender Fehler:** Bei Bild 80243 (Muster, umgeknickte Ecke) liegt eine Ecke 1,7 % der Bilddiagonale daneben, knapp über der Grenze von 1,5 %.

Entwickelt wurde das Datum mit den Bildern 4000 bis 4399 und ausgedachten Textzeilen. Entfernt man dort die Zeile mit dem Belegdatum, nahm die App vorher in 134 von 400 Fällen ein anderes Datum, nachher in keinem. Die Ecken wurden auf den Bildern 90000 bis 90239 und 91000 bis 91239 geprüft, je mit und ohne zusätzlich gezeichnete Linie, dazu auf 160 Bildern mit umgeknickter Ecke aus 100000 bis 101599. Dort wurde keine Ecke schlechter; mit gezeichneter Linie blieben 5 von 480 Bildern falsch. Diese Proben gehören nicht zu `messen.sh`.

Gemessen wurde in einem sauberen Klon des Commits, jede Reihe einmal. Keine Texterkennung blieb leer. Gegenüber `55796ee` änderten sich in den fünf dort gemessenen Reihen bei Ecken und Angaben nur die Ecken von Bild 70086. Die Eckabstände wurden mit einem zweiten Programm nachgerechnet.

Rohdaten: [Bilder 1000–1299](Ergebnisse/bilder-1000-300-4444b8f.jsonl), [Bilder 9000–9299](Ergebnisse/bilder-9000-300-4444b8f.jsonl), [Bilder 20000–20299](Ergebnisse/bilder-20000-300-4444b8f.jsonl), [Bilder 50000–50299](Ergebnisse/bilder-50000-300-4444b8f.jsonl), [Bilder 70000–70299](Ergebnisse/bilder-70000-300-4444b8f.jsonl), [Bilder 80000–80299](Ergebnisse/bilder-80000-300-4444b8f.jsonl), [Bilder 110000–110299](Ergebnisse/bilder-110000-300-4444b8f.jsonl); Zwischenstand: [Bilder 70000–70299](Ergebnisse/bilder-70000-300-c37aa35.jsonl), [Bilder 80000–80299](Ergebnisse/bilder-80000-300-c37aa35.jsonl)

## Wiederholen

```bash
./messen.sh
```

Der Lauf dauert auf dem genannten Mac rund zwei Minuten. Die Rohdaten landen in `Ergebnisse/` mit dem Kern-Commit im Dateinamen, ältere bleiben erhalten. `./messen.sh 300 1000 bilder` legt zusätzlich verkleinerte Testbilder ab. Mit Apple Intelligence können einzelne Unternehmensnamen von Lauf zu Lauf abweichen.

- [Messung.swift](Messung.swift): Bildgenerator, Ablauf und Kriterien
- [auswerten.py](auswerten.py): Zusammenfassung mit Vertrauensbereichen nach Wilson
- [Ergebnisse/bilder-1000-300.jsonl](Ergebnisse/bilder-1000-300.jsonl): Rohdaten der ersten Messung, eine Zeile je Bild

## Papierstapel (31. Dezember 2026)

Anlass war Blatt 5 im [Vergleich mit echtem Papier](Vergleich.md): Holzwurm nahm den Brief unter dem Beleg. Die Suche nach dem obersten Blatt geht jetzt zusätzlich von den Textzeilen aus und verwirft Umrisse, die durch den Text laufen.

Gemessen an erzeugten Fotos, auf denen unter dem obersten Blatt ein bis drei weitere hervorschauen. Richtig heißt: keine Ecke liegt mehr als 1,5 % der Fotodiagonale daneben. „Angeschnitten“ heißt: mehr als 3 % des Blatts fehlen an einer Seite.

| Reihe | Ecken richtig vorher | nachher | Angeschnitten vorher | nachher |
|---|---|---|---|---|
| 0–29, damit entwickelt | 20 von 30 | 28 von 30 | 5 | 0 |
| 200–259, vorher ungesehen | 31 von 60 | 53 von 60 | 16 | 3 |
| 400–459, vorher ungesehen | 36 von 60 | 50 von 60 | 11 | 5 |

Auf 500 Fotos einzelner Blätter (1000–1299, 9000–9099, 70000–70099) blieb jede Bewertung gleich, alle Ecken stimmen weiterhin. Von den zehn Originalfotos änderte sich nur Blatt 5. Das Blatt liegt jetzt richtig, zählt aber nicht als Beleg, weil die Lösung daran entwickelt wurde.

Auf Stapeln dauert die Suche etwa eine halbe Sekunde länger, bei einzelnen Blättern gleich lang. Verglichen wurde auf dem Mac mit `4444b8f`. Wiederholen: `./stapel.sh 60 200`.

## Dunkler Saum am Seitenrand (31. Dezember 2026)

Auf fast allen Scans blieb ein schmaler Streifen Untergrund stehen. Eine kräftige Kante wirkt über mehrere Pixel gleich stark, und der Schnitt lag dann an ihrem äußeren Ende. Ein letzter Schritt sucht jetzt die Papierkante genau und rückt die Seiten nur nach innen.

| | vorher | nachher |
|---|---|---|
| Saum auf den zehn echten Blättern, Mittel | 0,36 mm | 0,01 mm |
| Eckfehler, 450 erzeugte Einzelblätter, Mittel | 0,17 % | 0,11 % |
| Lage des Schnitts zur Papierkante | 0,28 mm außerhalb | 0,15 mm innerhalb |

Alle 450 Einzelblätter (1000–1149, 9000–9149, 70000–70149) bleiben richtig, auf 120 Stapeln ändert sich die Trefferzahl nicht. Neben umgeknickten Ecken kann mehr leerer Rand wegfallen, dort waren es an einzelnen Stellen bis rund 2 mm. Auf Papier, das sich kaum vom Untergrund abhebt, bleibt der Schnitt wie bisher.

## Automatischer Auslöser (31. Dezember 2026)

Beim Scannen von 46 echten Fotos löste die Automatik oft nicht aus. Zwei Ursachen: Apples Dokumenterkennung übersieht schräg liegende Blätter, und jeder einzelne Fehltreffer setzte die Zählung auf null. Jetzt folgt bei unsicherem Fund ein zweiter Blick auf das um 45 Grad gedrehte Bild, und einzelne Fehltreffer schaden nicht mehr.

Aus jedem Foto wurden Kamerabilder mit zitternder Hand nachgestellt, etwa vier Sekunden lang:

| | vorher | nachher |
|---|---|---|
| ruhig gehalten: löst aus | 37 von 46 | 46 von 46 |
| in Bewegung: löst aus | 0 von 46 | 0 von 46 |
| Ausschnitt ohne das Blatt: löst aus | 1 von 46 | 3 von 46 |

Dieselbe Seite wird in allen 46 Szenen genau einmal aufgenommen. Ohne Blatt lösen rechteckige Gegenstände aus: ein Stuhl, ein Tablett und eine Kaffeetüte; die beiden letzten erst nach mehr als zwei Sekunden.

Grenzen: Die Logik wurde an denselben 46 Fotos entwickelt und nur auf dem Mac geprüft, nicht in der Kamera. Scharfstellen und Bewegungsunschärfe sind nicht nachgestellt. Die Fotos werden nicht veröffentlicht, weil darauf private Unterlagen lesbar sind.

- [automatik.sh](automatik.sh), [Automatik.swift](Automatik.swift): Ablauf, mit eigenen Fotos wiederholbar

**Ecken auf denselben 46 Fotos:** Nach Augenschein saßen sie auf 43. Falsch waren drei von sieben Fotos eines Papierstapels; siehe nächster Abschnitt.

## Rahmen in der Kamera und zweite Runde Papierstapel (31. Dezember 2026)

Eine dritte Reihe mit 54 echten Fotos zeigte: Der blaue Rahmen in der Kamera lag auf zwölf Fotos sichtbar falsch, auf sechs Papierstapeln und sechsmal bei umgeknickter Ecke. Er stammt aus der schnellen Erkennung, der fertige Scan aus der genauen. Jetzt läuft bei fragwürdiger Form die genaue Erkennung im Hintergrund, und ihr Ergebnis wandert mit dem Bild mit. Bis dahin erscheint kein Rahmen.

Nachgestellte Kamerabilder mit zitternder Hand, quer wie vom Sensor, zehn Sekunden je Foto. Falsch heißt: eine Ecke liegt mehr als 3 % der Bildbreite oder -höhe neben der des fertigen Scans.

| 13 Stapelfotos, 6 mit umgeknickter Ecke | vorher | nachher |
|---|---|---|
| Fotos, auf denen der Rahmen zeitweise oder dauernd falsch lag | 18 von 19 | 0 von 19 |
| Rahmen erscheint bei umgeknickter Ecke | sofort, falsch | nach rund 0,2 Sekunden |
| Rahmen erscheint auf Stapeln | meist sofort, falsch | nach 1,7 bis 4,7 Sekunden |

Die Suche nach dem obersten Blatt beachtet jetzt früher, ob die Form zu einem Blatt passt, trennt Textzeilen strenger nach Richtung und nimmt bei fast gleicher Güte das innere Blatt.

| Ecken richtig | vorher | nachher |
|---|---|---|
| 46 echte Fotos (zweite Reihe), nach Augenschein | 43 | 46 |
| 54 echte Fotos (dritte Reihe), nach Augenschein | 52 | 54 |
| erzeugte Stapel 200–259 | 53 von 60 | 56 von 60 |
| erzeugte Stapel 400–459 | 50 von 60 | 52 von 60 |
| erzeugte Stapel 600–659, vorher ungesehen | 55 von 60 | 56 von 60 |
| 300 erzeugte Einzelblätter | 300 | 300 |

Nachteil: Auf den 180 erzeugten Stapeln schneidet der Umriss öfter etwas zu weit innen, mehr als 1 mm auf 25 statt 13 Fotos, höchstens 4,7 mm.

Automatik in derselben Nachstellung, dritte Reihe: ruhig gehalten löst sie wie zuvor bei 54 von 54 aus, in Bewegung nie, ohne Blatt bei 3 statt 2. Nach einem Blattwechsel nimmt sie die nächste Seite bei 49 statt 46 auf. Beim echten Scannen löste sie trotzdem manchmal nicht aus; das bildet die Nachstellung nicht ab. Deshalb hält die App jetzt zu jeder Aufnahme fest, was die Automatik davor gesehen hat und woran sie hing. Das Protokoll liegt in `Scan.json` neben den Originalfotos, enthält nur Zeiten, Ecken und Sicherheiten und wird nur gespeichert, wenn „Originale speichern“ eingeschaltet ist.

Grenzen: nur auf dem Mac geprüft. Auf dem iPhone kann der genaue Blick länger dauern. Entwickelt wurde an den echten Fotos selbst; vorher ungesehen war nur die Reihe 600–659.

## Vierte Reihe mit Auslöse-Protokoll (31. Dezember 2026)

49 echte Aufnahmen auf dem iPhone, erstmals mit Protokoll zu jeder Aufnahme.

- **Automatik:** 47 von 49 Seiten wurden automatisch aufgenommen, zwei von Hand. Bei beiden galt die Seite durchgehend als „schon aufgenommen“: Blatt oder Kamera hatten sich bewegt, während der genaue Blick lief, und das zählte nicht mit. Jetzt zählt es mit, wenn der schnelle Fund sicher ist. Ob das die beiden Fälle behebt, zeigt erst der nächste Durchgang; die Nachstellung bildet sie nicht ab.
- **Wartezeit:** Auf den sechs Stapelfotos stand der genaue Blick 3 bis gut 5 Sekunden auf „prüft“, teils mit Neustart nach einer Bewegung.
- **Zuschnitt, nach Augenschein:** 47 von 49 richtig. Falsch waren Foto 13, ein einzelnes schräg herabhängendes Blatt, und Foto 19, ein Stapel. Foto 13 ist behoben: Ein Fund, der deutlich über den Umriss des Stapels hinausragt, gilt nicht mehr. Foto 19 bleibt falsch, dort ist die linke Blattkante Weiß auf Weiß kaum zu sehen.

Die Suche nach dem obersten Blatt rechnet jetzt auf allen Kernen und ohne doppelte Arbeit:

| Genauer Blick auf Stapelfotos, Mac | Zeit |
|---|---|
| vorher, 19 Fotos im Mittel | 2,2 s |
| nachher, 19 Fotos im Mittel | 0,6 s |
| nachher mit nur vier Rechensträngen, 3 Fotos | 0,7 bis 1,0 s |

Auf dem iPhone ist die neue Fassung noch nicht gemessen. Die Ecken blieben auf 158 von 159 echten Fotos gleich, geändert hat sich nur Foto 13. Erzeugte Stapel: 56, 52 und 56 von 60 wie zuvor.

## Fünfte Reihe: Schärfe und Licht (31. Dezember 2026)

46 echte Aufnahmen auf dem iPhone, davon 44 automatisch und zwei von Hand (11 und 26). Beide zeigen dasselbe Blatt wie die Aufnahme davor aus leicht anderem Winkel; „schon aufgenommen“ war dort richtig.

- **Unscharf:** Foto 14, 20, 43 und 46. Die Automatik fragte bis dahin nur, ob die Kamera gerade scharfstellt, nicht, ob das Bild scharf ist.
- **Dunkel:** Der Blitz stand bei allen 46 Fotos auf „Automatisch“ und löste nie aus, auch nicht bei Foto 46 mit 1/15 Sekunde und ISO 4000.

**Schärfemaß** (`Sharpness`): Anteil des Helligkeitssprungs einer Kante, der auf einen einzigen Bildpunkt fällt; es zählt der Wert, den ein Viertel der Kanten übertrifft.

| 205 echte Fotos aus fünf Reihen | Wert |
|---|---|
| scharfe Fotos, auf 2000 Punkte verkleinert | mindestens 0,52 |
| unscharf: 14, 20, 43 | 0,33, 0,48, 0,27 |
| Grenze für fertige Fotos | 0,50 |
| fälschlich als unscharf eingestuft | 0 |

Foto 46 ist so verwaschen, dass sich keine Kanten messen lassen; dort und auf fast leeren Seiten urteilt das Maß nicht. Der Abstand zwischen Foto 20 und dem schwächsten scharfen Foto ist klein.

Im Kamerabild gilt die niedrigere Grenze 0,45. Sie ist nur an verkleinerten Fotos geprüft, nicht an echten Kamerabildern; das Protokoll jeder Aufnahme enthält deshalb jetzt Schärfe und Helligkeit. In der Nachstellung löst die Automatik auf Reihe 5 bei 44 von 46 Seiten aus und hält nur 14 und 43 auf.

**Ablauf:** Ist die Seite unscharf, stellt die Kamera auf sie scharf und schaltet bei mäßigem Licht das Dauerlicht zu, wenn der Blitz auf „Automatisch“ steht; bei Dunkelheit geht es sofort an. Nach acht Sekunden löst die Automatik trotzdem aus. Ein unscharfes Foto wird bis zu zweimal wiederholt, behalten wird das schärfste. Scharfstellen, Licht und Wiederholung sind auf dem iPhone noch nicht gemessen.

## Doppelte Seiten vermeiden (31. Dezember 2026)

Bisher galt eine Seite nur wegen ihrer Lage als schon aufgenommen. Bewegte sich die Hand oder die Kamera, nahm die Automatik dasselbe Blatt noch einmal auf. Jetzt liest sie das Blatt, bevor sie auslöst, und vergleicht es mit allen Seiten des laufenden Scans: gleiche Wörter an gleicher Stelle, unabhängig von Lage, Drehung und Abstand. Andere Zahlen, andere Wörter oder ausgefüllte Felder gelten als anderes Blatt. Seiten fast ohne Text vergleicht sie als kleines Bild. Bei Zweifeln liest sie bis zu dreimal und nimmt dann auf. Der Auslöser von Hand nimmt immer auf.

**Ablauf in Echtzeit nachgestellt** (`doppelt.sh`), vierte Reihe, 39 Folgen aus einem Blatt, demselben Blatt aus anderem Winkel und dem nächsten Blatt, je 4,5 Sekunden:

| | ausgeschaltet | eingeschaltet |
|---|---|---|
| erstes Blatt genau einmal aufgenommen | 39 von 39 | 39 von 39 |
| dasselbe Blatt noch einmal aufgenommen | 35 von 39 | 1 von 39 |
| nächstes Blatt aufgenommen | 35 von 39 | 39 von 39 |

Das nächste Blatt kommt zuverlässiger, weil die App auch eine schon aufgenommene Stelle alle gut 1,2 Sekunden neu liest. Ein zweiter Lauf, neben dem andere Rechnungen liefen, ergab 2 statt 1 doppelte Aufnahme und sonst dieselben Zahlen.

Die bisherige Messung `automatik.sh` ergibt auf dieser Reihe dasselbe wie vor der Änderung: ruhig gehalten 49 von 49, in Bewegung 0, ohne Blatt 4, nach einem Blattwechsel 43 von 49.

**Einzelne Vergleiche** (`wiedererkennung.sh`), jedes Foto verkleinert als Kamerabild gegen alle anderen Fotos seiner Reihe. Die zehn Blätter haben fast denselben Vordruck. Mit den Reihen 1 bis 4 wurde entwickelt, Reihe 5 war vorher ungesehen:

| Reihe 5, 46 Fotos | dasselbe Blatt erkannt | fremdes Blatt gesperrt |
|---|---|---|
| 1440 Punkte | 150 von 170 | 0 von 1900 |
| 1080 Punkte | 137 von 170 | 0 von 1900 |
| 1440 Punkte, künstlich unscharf und dunkel | 109 von 170 | 0 von 1900 |

Auf den 159 Fotos der Reihen 1 bis 4 waren es 2271, 2077 und 1626 von 2396 erkannten Paaren und kein gesperrtes fremdes Blatt in je 22 726 Vergleichen.

**Erzeugte Seiten**, je 30 Paare, ebenfalls zur Entwicklung benutzt:

| Art | dasselbe Blatt erkannt | ähnliches fremdes Blatt gesperrt |
|---|---|---|
| gleicher Vordruck, andere Werte | 19 | 0 |
| gleicher Vordruck, nur die Nummer um eins höher | 20 | 0 |
| Formular, von Hand anders ausgefüllt | 12 | 0 |
| leeres gegen ausgefülltes Formular | 22 | 0 |
| gleicher Briefkopf, anderer Text | 28 | 0 |
| Notiz in Schreibschrift | 25 | 0 |
| Skizze | 13 | 0 |
| Bild | 30 | 0 |
| leeres Blatt | 0 | 0 |

Grenzen:

- Es gibt nur zehn verschiedene echte Blätter. Dass nichts Fremdes gesperrt wurde, heißt nicht, dass es nie vorkommt. Unterscheiden sich zwei Blätter nur in sehr kleiner Schrift, etwa in einer einzigen runden Ziffer, können sie als gleich gelten.
- Leere Blätter erkennt die App nie als gleich, zarte Skizzen und schwer lesbare Handschrift oft nicht. Dort bleibt es beim bisherigen Verhalten.
- Handschrift ist nur mit Schreibschriften nachgestellt. Gemessen wurde auf dem Mac, dort dauert das Lesen 0,1 bis 0,2 Sekunden; auf dem iPhone ist die Dauer nicht gemessen.
- Das Protokoll jeder Aufnahme führt erkannte Blätter als „gleiches Blatt“.

Dateien: [Wiedererkennung.swift](Wiedererkennung.swift), [wiedererkennung.sh](wiedererkennung.sh), [Doppelt.swift](Doppelt.swift), [doppelt.sh](doppelt.sh)

## Sechste Reihe: verzerrte Seiten auf Papierstapeln (31. Dezember 2026)

39 echte Aufnahmen auf dem iPhone, alle automatisch ausgelöst, keine wiederholt, alle scharf (kleinster Wert 0,69). Falsch zugeschnitten und stark verzerrt waren zwei Stapelfotos, 18 und 19.

**Ursache:** Die Suche nach dem obersten Blatt stand dort auf der Kippe. Gespeichert wurde der Umriss des ganzen Stapels, und das Geradebiegen seiner Stufen verzog die Schrift. Auf dem Mac ließ sich das nachstellen: Foto 18 gelang aus dem vollen Foto, scheiterte aber an demselben Foto, das beim Laden auf 1600 Punkte verkleinert wurde. Foto 19 lieferte einen Umriss, der 10 Grad schief zur Schrift lag.

**Geändert:**

- Ein Umriss, der mehr als 6 Grad schief zur Schrift liegt, gilt nicht mehr als oberstes Blatt. Auf den vier Stapelfotos dieser Reihe wichen die richtigen Umrisse höchstens 1 Grad ab, die falschen 10 bis 13.
- Findet sich kein oberstes Blatt, folgen zwei weitere Kantensuchen in anderer Größe.
- Bleibt nur ein stark gewölbter und zugleich gestufter Umriss (Wölbung über 0,1, Stufe über 0,06), wird er als Rechteck ohne Geradebiegen ausgeschnitten. Unter allen 244 echten Fotos liegt der größte Wert eines Ergebnisses bei 0,07 und 0,03, echtes gewölbtes Papier ist also nicht betroffen.

| | vorher | nachher |
|---|---|---|
| Fotos 18 und 19 aus vollem Foto, 2400 und 1600 Punkten richtig, sechs Fälle | 3 | 6 |
| Foto 19 der vierten Reihe, bisher offen | falsch | richtig |
| übrige 242 echte Fotos | | 241 unverändert, eines gleichwertig |
| erzeugte Stapel 200–259, 400–459, 600–659 | 56, 52, 56 von 60 | 56, 52, 56 von 60 |
| erzeugte Einzelblätter 1000–1299 | | 300 von 300 |

Ob die Zuschnitte richtig sind, ist nach Augenschein beurteilt. Entwickelt wurde an denselben Fotos.

**Wartezeit:** Auf den Stapelfotos 17 bis 19 dauerte es 5,7 bis 6,7 Sekunden bis zur Aufnahme. Bei 18 und 19 lief der genaue Blick zweimal, je rund zwei Sekunden, weil er schon beim Hinlegen des Blatts begann. Jetzt wartet er auf ein ruhiges Bild, höchstens eine Sekunde. Außerdem rechnet er die Masken nur einmal, und die Texterkennung läuft gleichzeitig. Auf dem Mac macht das wenig aus (33 Fotos im Mittel 0,62 statt 0,67 Sekunden, gleiche Ecken). Wie viel es auf dem iPhone bringt, ist noch nicht gemessen.

**Automatik nachgestellt**, vierte Reihe: ruhig gehalten 49 von 49, in Bewegung 0, ohne Blatt 4, nach einem Blattwechsel 43 von 49, alles wie zuvor. Genau einmal aufgenommen wurden 48 statt 49 Seiten; die doppelte Aufnahme bei Foto 15 trat in vier Wiederholungen nicht wieder auf, mit dem alten Stand ebenso wenig.

## Gerade Zeilen, Ecken und Ränder (31. Dezember 2026)

Alle 244 echten Fotos wurden mit den gespeicherten Umrissen einmal mit `d611d75` und einmal mit dem neuen Stand fertig bearbeitet.

**Geändert:**

- Das Geradebiegen vergleicht jetzt auch weit entfernte Streifen und richtet sich nach der Grundlinie der Schrift. Gedruckte Linien werden durchgehend verfolgt. Die letzte Runde rechnet mit doppelter Auflösung.
- Ob eine Seite quer liegt, entscheidet die Dichte der Schrift. Auf 234 Fotos trennt das Merkmal klar: aufrecht höchstens 0,53, quer mindestens 1,72.
- Umgeknickte Ecken werden nur noch gefüllt, wenn dort Untergrund zu sehen ist.
- Schmale dunkle Reste am Blattrand bekommen die Farbe des Papiers. Falten verlieren den größten Teil ihres Farbstichs.

| | vorher | nachher |
|---|---|---|
| Welle innerhalb einer Zeile, Median (90 % der Seiten darunter) | 0,39 mm (1,9 mm) | 0,09 mm (0,2 mm) |
| dasselbe auf dem zerknüllten Blatt 6, Median | 1,0 mm | 0,1 mm |
| Tabellenlinien, die mehr als 1 Punkt schwanken (Seite 2480 Punkte breit) | 387 von 451 | 4 von 462 |
| gefüllte Ecken, davon ohne Knick | 37, davon 15 | 22, davon 0 |
| erkannte Wörter auf 61 Seiten, jede vierte | 6552 | 6562 |
| erzeugte Einzelblätter 1000–1299 | 300 von 300 | 300 von 300 |
| erzeugte Stapel 200–259, 400–459, 600–659 | 56, 52, 56 von 60 | 56, 52, 56 von 60 |
| Zeit je Seite auf dem Mac, vier gleichzeitig | rund 0,25 s | rund 0,6 s |

Die Welle ist auf 233 Seiten gemessen, auf den übrigen fand das Messprogramm zu wenig Zeilen. Ob ein Knick vorliegt, ist nach Augenschein beurteilt. Entwickelt wurde an denselben Fotos.

**Gegenprüfung:** Ein zweites Modell (Opus) beurteilte 30 Paare, ohne zu wissen, welche Fassung neu ist. 27-mal war die neue besser, zweimal gleich, einmal die alte leicht (unlesbares Foto). Es fand außerdem Fehler an selbst erzeugten Seiten, die danach behoben wurden: Schrift direkt an der Blattkante verschwand, Zeilen in nummerierten Listen wurden kursiv, schräge Diagrammlinien wurden waagerecht. Der Blindvergleich entstand vor diesen Korrekturen und wurde nicht wiederholt; alle Zahlen der Tabelle gelten für den Endstand.

**Offen:**

- Auf zerknülltem Papier bleiben einzelne Knicke in der Schrift. Foto 10 der dritten Reihe misst schlechter als vorher (1,7 statt 0,8 mm).
- Auf vier Fotos bei wenig Licht sind Flecken etwas kräftiger als vorher.
- Ein randabfallend gedruckter Rahmen unter etwa 1,5 % der Seitenbreite gilt als Rest und wird entfernt.
- Linien in formatfüllenden Fotos können weiterhin verzogen werden.
- Die Dauer auf dem iPhone ist nicht gemessen.
