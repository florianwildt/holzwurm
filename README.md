# Holzwurm

[Website](https://florianwildt.github.io/holzwurm/) · [English website](https://florianwildt.github.io/holzwurm/en/) · [Datenschutz](https://florianwildt.github.io/holzwurm/datenschutz/)

Holzwurm ist ein Belegscanner für das iPhone. Er erkennt Dokumenttyp, Unternehmen und Datum, benennt das durchsuchbare PDF und legt es im richtigen Ordner ab. Im Standard wird er kostenlos sein, ohne Abo und ohne Werbung. Die App ist in Entwicklung und noch nicht im App Store.

*Holzwurm, called Paperworm in English, is an open-source document scanner for iPhone, available in 23 official EU languages and Turkish.*

<p>
  <img src="docs/assets/scannen.jpg" width="200" alt="Kameraansicht">
  <img src="docs/assets/zuschneiden.jpg" width="200" alt="Ecken anpassen">
  <img src="docs/assets/pruefen.jpg" width="200" alt="Seite prüfen und sichern">
  <img src="docs/assets/dokumente.jpg" width="200" alt="Dokumentenliste">
</p>

## Funktionen

- Erkennt zehn Dokumenttypen, Unternehmen und Datum und lernt aus Korrekturen
- Automatische oder manuelle Aufnahme beliebig vieler Seiten
- Kantenerkennung mit gründlicher Nachprüfung im Hintergrund, Entzerrung und automatisches Drehen, alles von Hand korrigierbar
- Texterkennung einschließlich Handschrift und Suche über Namen und Inhalte
- Dateiname aus Datum, Dokumenttyp und Unternehmen
- Oberfläche in 23 EU-Amtssprachen (alle außer Griechisch) und Türkisch
- Ablage in „Dateien“, iCloud Drive und Favoriten: eigene Zielordner, nach Typ oder Unternehmen automatisch gewählt
- Import von Fotos sowie Bilder und PDFs über das Teilen-Menü
- Einstellbare Komprimierung, Farbe oder Schwarz-Weiß
- Kein Konto, kein eigener Server, kein Tracking, keine Fremdbibliotheken

## Bauen

Benötigt Xcode 27.2 und iOS 27.2.

1. `Holzwurm.xcodeproj` öffnen und das Schema **Holzwurm** wählen.
2. Für ein eigenes Gerät in beiden Targets Team und Bundle-ID ersetzen, ebenso den iCloud-Container `iCloud.de.holzwurm.scanner` und die App-Gruppe `group.de.holzwurm.scanner` in `Konfiguration/` und `Gemeinsam/`.
3. Starten. Der Simulator hat keine Kamera und zeigt ein Beispielfoto.

## Lizenz

[Apache License 2.0](LICENSE). Name, Logo und App-Symbol sind davon ausgenommen, siehe [NOTICE](NOTICE).
