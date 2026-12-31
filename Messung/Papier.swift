// Zehn Belege zum Ausdrucken (A4) und Auswertung der Scans davon. Der gedruckte Inhalt ist bekannt, deshalb dient die PDF-Seite selbst als Maßstab.
import CoreGraphics
import CoreText
import Foundation

let sheets: [(place: String, company: Int, type: DocumentType)] = [
  ("Holztisch, glatt", 0, .invoice), ("dunkle Fläche", 1, .deliveryNote), ("weiße oder sehr helle Fläche", 2, .statement), ("gemusterte Fläche (Decke, Teppich)", 3, .offer),
  ("auf einem Stapel weißer Blätter", 4, .orderConfirmation), ("zerknüllt und glatt gestrichen", 5, .contract), ("Ecke oben rechts etwa 2 cm umgeknickt", 6, .creditNote),
  ("wie ein Brief zweimal gefaltet", 7, .reminder), ("zwischen Gegenständen, Blatt frei", 8, .invoice), ("wenig Licht oder eigener Schatten", 9, .letter)]
let testedApps = ["Holzwurm", "Scanner Pro", "QuickScan", "Dateien", "Notizen"]

func makePrint(_ url: URL) {
  var box = CGRect(x: 0, y: 0, width: 595.276, height: 841.89)
  let c = CGContext(url as CFURL, mediaBox: &box, [kCGPDFContextTitle: "Holzwurm Vergleich, Druckbogen"] as CFDictionary)!
  func put(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, bold: Bool = false, right: Bool = false, gray: CGFloat = 0.1) {
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: gray, alpha: 1)]))
    c.textPosition = CGPoint(x: right ? x - CTLineGetTypographicBounds(l, nil, nil, nil) : x, y: box.height - y); CTLineDraw(l, c) }
  func rule(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat) { c.setStrokeColor(CGColor(gray: 0.6, alpha: 1)); c.setLineWidth(0.5); c.strokeLineSegments(between: [CGPoint(x: x0, y: box.height - y), CGPoint(x: x1, y: box.height - y)]) }
  // Laufzettel
  c.beginPDFPage(nil)
  put("Laufzettel", 50, 75, 24, bold: true)
  var y: CGFloat = 108
  for s in ["In Originalgröße (100 %) auf weißes A4 drucken, nicht an die Seite anpassen.", "Alle zehn Blätter auslegen, dann mit jeder App einmal die Reihe 1 bis 10 scannen.", "Je App ein Dokument mit zehn Seiten. Automatische Aufnahme, wo es sie gibt.", "Ecken, Farbe und Drehung so lassen, wie die App sie vorschlägt.", "Blätter und Licht zwischen den Apps nicht verändern."] { put("•  " + s, 50, y, 11.5); y += 19 }
  y += 28; put("Nr.", 50, y, 10, bold: true); put("Lage", 80, y, 10, bold: true)
  for (n, a) in testedApps.enumerated() { put(a, 300 + CGFloat(n) * 53, y, 8, bold: true) }
  rule(50, 555, y + 8)
  for (n, s) in sheets.enumerated() { y += 34; put("\(n + 1)", 50, y, 12, bold: true); put(s.place, 80, y, 11)
    for k in 0..<testedApps.count { c.setStrokeColor(CGColor(gray: 0.2, alpha: 1)); c.setLineWidth(0.8); c.stroke(CGRect(x: 312 + CGFloat(k) * 53, y: box.height - y - 2, width: 13, height: 13)) }
    rule(50, 555, y + 13) }
  c.endPDFPage()
  // Belege
  for (n, s) in sheets.enumerated() {
    let f = companies["de"]![s.company], t = texts["de"]![s.type]!, date = String(format: "%02d.%02d.2026", 3 + n * 2, 1 + n), other = String(format: "%02d.%02d.2025", 27 - n * 2, 12 - n)
    c.beginPDFPage(nil)
    put(f.0, 50, 72, 21, bold: true); put(f.2 + " · " + f.3, 50, 91, 10.5)
    put([f.0, f.2, f.3].joined(separator: " · "), 50, 150, 7.5); for (k, l) in ["Erika Beispiel", "Hauptstr. 5", "12345 Musterstadt"].enumerated() { put(l, 50, 172 + CGFloat(k) * 17, 12) }
    let town = f.3.split(separator: " ").last.map(String.init) ?? "", label: String = t.1.isEmpty ? town + ", " : t.1 + ": "
    put(label + date, 545, 262, 12, right: true)
    put(t.0, 50, 300, 24, bold: true); y = 335
    for b in t.2 { put(b.replacingOccurrences(of: "{D2}", with: other).replacingOccurrences(of: "  ", with: "     "), 50, y, 12); y += 22 }
    y += 16; put("Pos.", 50, y, 11, bold: true); put("Beschreibung", 95, y, 11, bold: true); put("Betrag", 545, y, 11, bold: true, right: true); rule(50, 545, y + 7)
    let kinds = ["Eiche", "Stahl", "Glas", "Leinen", "Kork", "Messing", "Filz", "Ton"]
    for k in 0..<8 { y += 23; let number = 4400 + n * 100 + k * 7, euro = 11 + (n * 13 + k * 17) % 80, cent = (n * 7 + k * 31) % 100
      put("\(k + 1)", 50, y, 11.5); put("Artikel \(number), Ausführung " + kinds[(k + n) % 8], 95, y, 11.5); put(String(format: "%d,%02d €", euro, cent), 545, y, 11.5, right: true) }
    rule(50, 545, y + 9)
    put(f.0 + " · IBAN DE00 1234 5678 0000 0000 00", 50, 795, 9); put("Blatt \(n + 1): \(s.place)", 545, 795, 9, right: true, gray: 0.35)
    c.endPDFPage() }
  c.closePDF()
}
/// Größter Eckabstand in Anteilen der Blattdiagonale (A4: 363,7 mm); jede Drehung zählt als richtig herum.
func paperError(_ q: [CGPoint]) -> Double { let t = Quad.full.corners
  return paperGap(q, t) }
func paperGap(_ q: [CGPoint], _ t: [CGPoint]) -> Double {
  func gap(_ s: Int, _ i: Int) -> Double { let p = q[(i + s) % 4]; return hypot(Double(p.x - t[i].x) * 210, Double(p.y - t[i].y) * 297) / hypot(210.0, 297.0) }
  return (0..<4).map { s in (0..<4).map { gap(s, $0) }.max()! }.min()! }
struct Reference { var image: CGImage; var words: Words }
func references(_ url: URL) async -> [Reference] { var out: [Reference] = []; for p in pages(url, long: 3508).dropFirst() { out.append(Reference(image: p, words: await words(p))) }; return out }
/// Das Blatt mit den meisten Textzeilen, die nur dort und im Scan vorkommen.
func identify(_ scan: CGImage, _ refs: [Reference]) async -> Int? {
  let read = Set((await words(scan)).lines.map(\.0)), keys = refs.map { Set($0.words.lines.map(\.0)) }
  let hits = keys.indices.map { n in keys[n].subtracting(keys.enumerated().filter { $0.offset != n }.reduce(into: Set<String>()) { $0.formUnion($1.element) }).intersection(read).count }
  guard let top = hits.max(), top >= 3, hits.filter({ $0 == top }).count == 1 else { return nil }; return hits.firstIndex(of: top) }
