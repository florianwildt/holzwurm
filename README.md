# Holzwurm

[Website](https://florianwildt.github.io/holzwurm/) · [English website](https://florianwildt.github.io/holzwurm/en/) · [Datenschutz](https://florianwildt.github.io/holzwurm/datenschutz/)

Holzwurm ist ein Dokumentenscanner für das iPhone. Er öffnet sich direkt mit der Kamera, erkennt den Text und legt durchsuchbare PDFs ab. Die App ist in Entwicklung und noch nicht im App Store.

*Holzwurm, called Paperworm in English, is an open-source document scanner for iPhone, available in 23 official EU languages and Turkish.*

<p>
  <img src="docs/assets/scannen.jpg" width="200" alt="Kameraansicht">
  <img src="docs/assets/zuschneiden.jpg" width="200" alt="Ecken anpassen">
  <img src="docs/assets/pruefen.jpg" width="200" alt="Seite prüfen und sichern">
  <img src="docs/assets/dokumente.jpg" width="200" alt="Dokumentenliste">
</p>

## Funktionen

- Automatische oder manuelle Aufnahme beliebig vieler Seiten
- Kantenerkennung, Entzerrung und automatisches Drehen, alles von Hand korrigierbar
- Texterkennung einschließlich Handschrift und Suche über Namen und Inhalte
- Namensvorschlag aus Datum, Dokumenttyp und Unternehmen
- Oberfläche in 23 EU-Amtssprachen (alle außer Griechisch) und Türkisch
- Ablage in „Dateien“, iCloud Drive und eigenen Zielordnern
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
