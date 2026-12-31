// Misst die Belegerkennung an erzeugten Fotos mit bekannten Lösungen. Aufruf über messen.sh, Beschreibung in README.md.
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation
import Vision

// Kriterien, vor der ersten Messung festgelegt:
// Ecken richtig: größter Eckabstand <= 1,5 % der Bilddiagonale. Typ und Datum: exakt. Unternehmen: Kernname gleich oder enthalten (ohne Rechtsform, Akzente, Zeichen).
struct RNG: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
struct Doc { var lang: String; var type: DocumentType; var company: String; var core: String; var date: DateComponents; var scene: String; var photo: CGImage; var truth: [CGPoint] }

let companies: [String: [(String, String, String, String)]] = [ // voll, Kern, Straße, Ort
 "de": [("Elektro Brandhuber GmbH","Elektro Brandhuber","Industriestr. 14","83278 Traunstein"),("Sonnleitner Backstube","Sonnleitner Backstube","Marktplatz 3","84028 Landshut"),("Nordlicht Energie AG","Nordlicht Energie","Hafenallee 210","24103 Kiel"),("Autohaus Pfefferkorn KG","Autohaus Pfefferkorn","Bundesstraße 88","70173 Stuttgart"),("Gärtnerei Moosbach","Gärtnerei Moosbach","Am Anger 7","99084 Erfurt"),("Kanzlei Dr. Wiesinger","Wiesinger","Ringstraße 41","50667 Köln"),("Tischlerei Hagedorn e. K.","Tischlerei Hagedorn","Birkenweg 2","26121 Oldenburg"),("Veltronik Systeme GmbH & Co. KG","Veltronik Systeme","Technologiepark 9","01069 Dresden"),("Rosen-Apotheke","Rosen-Apotheke","Lindenallee 55","45127 Essen"),("Hotel Alpenblick","Hotel Alpenblick","Seeweg 1","82467 Garmisch-Partenkirchen")],
 "en": [("Harrow & Finch Ltd","Harrow & Finch","12 Mill Lane","Leeds LS1 4DY"),("Bluepeak Outfitters Inc.","Bluepeak Outfitters","480 Pine Street","Denver, CO 80203"),("Marlowe Plumbing","Marlowe Plumbing","7 Station Road","Bristol BS1 6QF"),("Kestrel Books LLC","Kestrel Books","91 Harbor Ave","Portland, ME 04101")],
 "fr": [("Boulangerie Chantereau SARL","Boulangerie Chantereau","18 rue des Tilleuls","69002 Lyon"),("Lumitec SAS","Lumitec","4 avenue Foch","33000 Bordeaux")],
 "es": [("Ferretería Olmedo S.L.","Ferretería Olmedo","Calle Mayor 22","28013 Madrid"),("Costa Verde Viajes S.A.","Costa Verde Viajes","Av. del Mar 5","46001 Valencia")],
 "it": [("Officina Bellandi S.r.l.","Officina Bellandi","Via Garibaldi 31","50123 Firenze")],
 "pl": [("Zielony Ogród Sp. z o.o.","Zielony Ogród","ul. Polna 8","00-950 Warszawa")],
 "nl": [("Van Dalen Fietsen B.V.","Van Dalen Fietsen","Kerkstraat 19","3511 LX Utrecht")],
 "tr": [("Yıldız Kırtasiye Ltd. Şti.","Yıldız Kırtasiye","Atatürk Cad. 44","34710 Kadıköy İstanbul")]]
// Titel, Datumsbeschriftung, Fließtext; {D2} ist ein ablenkendes zweites Datum.
let texts: [String: [DocumentType: (String, String, [String])]] = [
 "de": [.invoice:("Rechnung","Rechnungsdatum",["Rechnungs-Nr. 48213","Leistungszeitraum bis {D2}","Wir berechnen Ihnen wie folgt:","Zahlbar ohne Abzug innerhalb von 14 Tagen."]),
  .receipt:("","Datum",["2 x Vollkornbrot  7,80","1 x Butter  2,49","SUMME EUR  10,29","Kartenzahlung","Vielen Dank für Ihren Einkauf!"]),
  .deliveryNote:("Lieferschein","Datum",["Lieferschein-Nr. 7731","Bestellt am {D2}","4 Kartons Kleinteile","Ware vollständig erhalten:"]),
  .orderConfirmation:("Auftragsbestätigung","Datum",["Ihre Bestellung vom {D2}","vielen Dank für Ihren Auftrag, den wir gerne bestätigen.","Lieferzeit etwa 3 Wochen"]),
  .offer:("Angebot","Datum",["Angebot Nr. 2210","Gerne bieten wir Ihnen an:","Gültig bis {D2}"]),
  .reminder:("2. Mahnung","Datum",["Rechnung 48213 vom {D2} ist noch offen.","Bitte überweisen Sie den Betrag zuzüglich Mahngebühr.","Offener Betrag 184,00 €"]),
  .creditNote:("Gutschrift","Datum",["Gutschrift-Nr. 118","zu Rechnung 48213 vom {D2}","Der Betrag wird Ihrem Konto gutgeschrieben."]),
  .contract:("Mietvertrag","Datum",["zwischen den Parteien wird vereinbart:","§ 1 Mietgegenstand","§ 2 Mietdauer ab {D2}","§ 3 Kündigung"]),
  .statement:("Kontoauszug","Datum",["Kontoauszug Nr. 11","Alter Saldo vom {D2}  1.204,11","Gutschrift  350,00","Neuer Saldo  1.554,11"]),
  .letter:("Terminverschiebung","",["Sehr geehrte Frau Beispiel,","den Termin am {D2} müssen wir leider verschieben.","Bitte rufen Sie uns an.","Mit freundlichen Grüßen"])],
 "en": [.invoice:("Invoice","Invoice date",["Invoice no. 48213","Due date {D2}","Thank you for your business."]),
  .receipt:("","Date",["2 Notebook  7.80","1 Pencil set  2.49","TOTAL  10.29","VISA **** 1234","Thank you for shopping with us"]),
  .deliveryNote:("Delivery Note","Date",["Order placed {D2}","4 boxes small parts","Received in good condition:"]),
  .orderConfirmation:("Order Confirmation","Date",["Expected delivery {D2}","Thank you for your order."]),
  .offer:("Quotation","Date",["Quote no. 2210","Valid until {D2}"]),
  .reminder:("Payment Reminder","Date",["Invoice 48213 dated {D2} is still unpaid.","Please settle the outstanding balance."]),
  .creditNote:("Credit Note","Date",["Refers to invoice 48213 of {D2}"]),
  .contract:("Service Agreement","Date",["This agreement is made between the parties.","1. Term: starting {D2}","2. Termination"]),
  .statement:("Account Statement","Statement date",["Opening balance {D2}  1,204.11","Closing balance  1,554.11"]),
  .letter:("Change of appointment","",["Dear Ms Example,","we have to move your appointment on {D2}.","Yours sincerely"])],
 "fr": [.invoice:("Facture","Date de facture",["Facture n° 48213","Échéance {D2}","Merci de votre confiance."]),.receipt:("Ticket de caisse","Date",["2 Baguette  2,40","TOTAL  2,40 €","Carte bancaire","Merci de votre visite"])],
 "es": [.invoice:("Factura","Fecha de factura",["Factura n.º 48213","Vencimiento {D2}"]),.receipt:("Ticket de compra","Fecha",["1 Martillo  12,50","TOTAL  12,50 €","Gracias por su visita"])],
 "it": [.invoice:("Fattura","Data fattura",["Fattura n. 48213","Scadenza {D2}"]),.receipt:("Documento commerciale","Data",["1 Filtro olio  18,00","TOTALE  18,00 €","Grazie e arrivederci"])],
 "pl": [.invoice:("Faktura VAT","Data wystawienia",["Faktura nr 48213","Termin płatności {D2}"]),.receipt:("Paragon fiskalny","Data",["1 Doniczka  24,00","SUMA PLN  24,00","Dziękujemy"])],
 "nl": [.invoice:("Factuur","Factuurdatum",["Factuurnummer 48213","Vervaldatum {D2}"]),.receipt:("Kassabon","Datum",["1 Fietsbel  9,95","TOTAAL  9,95","Bedankt en tot ziens"])],
 "tr": [.invoice:("Fatura","Fatura tarihi",["Fatura no 48213","Son ödeme tarihi {D2}"]),.receipt:("Perakende satış fişi","Tarih",["1 Defter  45,00","TOPLAM  45,00 TL","Teşekkür ederiz"])]]
let sums: [String:(String,String)] = ["de":("Pos. Beschreibung","Gesamtbetrag 184,00 €"),"en":("Item Description","Total 184.00"),"fr":("Désignation","Total TTC 184,00 €"),"es":("Descripción","Total 184,00 €"),"it":("Descrizione","Totale 184,00 €"),"pl":("Nazwa","Razem 184,00 zł"),"nl":("Omschrijving","Totaal 184,00 €"),"tr":("Açıklama","Genel toplam 184,00 TL")]

func written(_ d: DateComponents, _ lang: String, long: Bool) -> String {
  let (y,m,t) = (d.year!, d.month!, d.day!)
  if long, lang == "de" || lang == "en" { let f = DateFormatter(); f.locale = Locale(identifier: lang == "de" ? "de_DE" : "en_GB"); f.dateFormat = lang == "de" ? "d. MMMM yyyy" : "d MMMM yyyy"; return f.string(from: Calendar(identifier: .gregorian).date(from: d)!) }
  switch lang { case "en": return String(format:"%04d-%02d-%02d",y,m,t); case "fr","es","it": return String(format:"%02d/%02d/%04d",t,m,y); case "nl": return String(format:"%02d-%02d-%04d",t,m,y); default: return String(format:"%02d.%02d.%04d",t,m,y) }
}
func plan(_ i: Int) -> (String, DocumentType) {
  let others: [DocumentType] = [.deliveryNote,.orderConfirmation,.offer,.reminder,.creditNote,.contract,.statement,.letter]
  let foreign = ["fr","fr","fr","es","es","es","it","it","pl","pl","nl","tr"]
  if i < 40 { return (i % 5 == 4 ? "en" : "de", others[i % 8]) }                 // 5 je sonstigem Typ
  if i < 76 { let k = i - 40; return (k >= 24 ? foreign[k-24] : (k % 6 == 5 ? "en" : "de"), .invoice) }
  let k = i - 76; return (k >= 12 ? foreign[(k-12)] : (k % 6 == 5 ? "en" : "de"), .receipt)
}
func make(_ i: Int, stacked: Bool = false) -> Doc {
  var r = RNG(s: 20261231 &+ UInt64(i) &* 7919)
  let (lang, type) = plan(i % 100), c = companies[lang]!.randomElement(using: &r)!, t = texts[lang]![type]!
  func day() -> DateComponents { DateComponents(year: Int.random(in: 2024...2026, using: &r), month: Int.random(in: 1...12, using: &r), day: Int.random(in: 1...28, using: &r)) }
  let date = day(), d2 = day(), slim = type == .receipt, W = slim ? 640 : 1240, H = slim ? 1500 : 1754
  let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setFillColor(CGColor(srgbRed: 0.965, green: 0.96, blue: 0.945, alpha: 1))
  let fold = i % 10 == 3 ? CGFloat(W) * 0.09 : 0
  ctx.addLines(between: [.zero, CGPoint(x: W, y: 0), CGPoint(x: CGFloat(W), y: CGFloat(H) - fold), CGPoint(x: CGFloat(W) - fold, y: CGFloat(H)), CGPoint(x: 0, y: H)]); ctx.fillPath()
  enum A { case left, right, center }
  func put(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, bold: Bool = false, _ a: A = .left, font: String? = nil) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName((font ?? (bold ? "Helvetica-Bold" : "Helvetica")) as CFString, size, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.12, alpha: 1)]))
    let w = CTLineGetTypographicBounds(line, nil, nil, nil)
    ctx.textPosition = CGPoint(x: a == .left ? x : a == .right ? x - w : x - w / 2, y: CGFloat(H) - y); CTLineDraw(line, ctx)
  }
  let ds = written(date, lang, long: i % 3 == 1), body = t.2.map { $0.replacingOccurrences(of: "{D2}", with: written(d2, lang, long: i % 3 == 1)) }
  if slim {
    put(c.0, 320, 110, 38, bold: true, .center); put(c.2, 320, 160, 26, .center); put(c.3, 320, 195, 26, .center)
    var y: CGFloat = 290; if !t.0.isEmpty { put(t.0, 320, y, 32, bold: true, .center); y += 80 }
    for b in body { let p = b.components(separatedBy: "  "); put(p[0], 50, y, 28, font: "Courier"); if p.count > 1 { put(p[1], 590, y, 28, .right, font: "Courier") }; y += 62 }
    put(ds + "  14:32", 50, y + 60, 26, font: "Courier"); put("Bon 0815  K2", 50, y + 110, 26, font: "Courier")
  } else {
    let L = i % 3
    if L == 0 { put(c.0, 110, 150, 50, bold: true); put(c.2 + " · " + c.3, 110, 195, 24) }
    else if L == 1 { put(c.0, 1130, 150, 44, bold: true, .right); put(c.2, 1130, 190, 24, .right); put(c.3, 1130, 222, 24, .right); put([c.0,c.2,c.3].joined(separator: " · "), 110, 330, 17) }
    else { put(c.0, 620, 140, 48, bold: true, .center); put([c.2,c.3].joined(separator: ", "), 620, 185, 24, .center) }
    put("Erika Beispiel", 110, 380, 29); put("Hauptstr. 5", 110, 420, 29); put("12345 Musterstadt", 110, 460, 29)
    put(t.0, 110, 640, 56, bold: true)
    let stamp = t.1.isEmpty ? c.3.split(separator: " ").last.map(String.init)! + ", " + ds : t.1 + ": " + ds
    if L == 2 { put(stamp, 110, 710, 28) } else { put(stamp, 1130, 560, 28, .right) }
    var y: CGFloat = 800; for b in body { put(b.replacingOccurrences(of: "  ", with: "     "), 110, y, 29); y += 56 }
    if [.invoice,.deliveryNote,.orderConfirmation,.offer,.creditNote].contains(type) { put(sums[lang]!.0, 110, y + 40, 28, bold: true); for n in 0..<3 { put("\(n+1)     Art. \(4410 + n * 7)", 110, y + 95 + CGFloat(n) * 46, 28) }; if type != .deliveryNote { put(sums[lang]!.1, 1130, y + 270, 34, bold: true, .right) } }
    put([c.0, "IBAN DE00 1234 5678 0000 0000 00"].joined(separator: " · "), 620, 1660, 20, .center)
  }
  // Foto: Blatt im Raum gedreht, 26-mm-Kamera
  let pw: CGFloat = 3024, ph: CGFloat = 4032, f = 26 / 43.27 * hypot(pw, ph)
  func rad(_ a: ClosedRange<Double>) -> Double { Double.random(in: a, using: &r) * .pi / 180 }
  let ax = rad(-24...24), ay = rad(-20...20), az = rad(-14...14) + (i % 12 == 7 ? .pi / 2 : 0), w3 = Double(W) / Double(H), side = i % 12 == 7
  let ox = Double.random(in: -0.04...0.04, using: &r), oy = Double.random(in: -0.04...0.04, using: &r)
  func project(_ dist: Double) -> [CGPoint] { [(-w3/2,-0.5),(w3/2,-0.5),(w3/2,0.5),(-w3/2,0.5)].map { (x, y) in
    let x1 = x * cos(az) - y * sin(az), y1 = x * sin(az) + y * cos(az)
    let y2 = y1 * cos(ax), z2 = y1 * sin(ax), x3 = x1 * cos(ay) + z2 * sin(ay), z3 = -x1 * sin(ay) + z2 * cos(ay)
    return CGPoint(x: (f * x3 / (z3 + dist)) / pw + 0.5 + ox, y: (f * y2 / (z3 + dist)) / ph + 0.5 + oy) } }
  var dist = side ? 1.15 : 0.95; var q = project(dist)
  while q.contains(where: { $0.x < 0.04 || $0.x > 0.96 || $0.y < 0.04 || $0.y > 0.96 }) { dist *= 1.03; q = project(dist) }
  let frame = CGRect(x: 0, y: 0, width: pw, height: ph)
  func P(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * pw, y: (1 - p.y) * ph) }
  func solid(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CIImage { CIImage(color: CIColor(red: a, green: b, blue: c)).cropped(to: frame) }
  let names = ["Holz","Grau","Dunkel","Hell","Fast weiß","Muster"], kind = i % 6
  let rnd = CIFilter.randomGenerator().outputImage!.transformed(by: CGAffineTransform(translationX: -CGFloat(i) * 37, y: -CGFloat(i) * 53))
  func grain(_ img: CIImage, _ sx: CGFloat, _ sy: CGFloat, _ amount: CGFloat) -> CIImage {
    let n = rnd.settingAlphaOne(in: CGRect(x: 0, y: 0, width: 5000, height: 5000)).transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: frame).applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: amount, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: amount, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: amount, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: -amount/2, y: -amount/2, z: -amount/2, w: 1)])
    return n.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": img]).cropped(to: frame).settingAlphaOne(in: frame) }
  var bg: CIImage
  switch kind { case 0: bg = grain(solid(0.45,0.31,0.2), 60, 3, 0.12); case 1: bg = grain(solid(0.55,0.56,0.58), 2, 2, 0.05); case 2: bg = grain(solid(0.13,0.13,0.15), 3, 3, 0.04); case 3: bg = grain(solid(0.8,0.79,0.76), 40, 3, 0.05); case 4: bg = grain(solid(0.9,0.9,0.9), 3, 3, 0.03)
  default: let s = CIFilter.checkerboardGenerator(); s.color0 = CIColor(red: 0.75, green: 0.2, blue: 0.2); s.color1 = CIColor(red: 0.92, green: 0.9, blue: 0.88); s.width = 170; bg = s.outputImage!.cropped(to: frame) }
  // Stapel: ein bis drei weitere Blätter schauen unter dem obersten hervor, mit schmalem Schatten an ihren Kanten.
  func shade(_ p: CIImage) -> CIImage { p.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x:0,y:0,z:0,w:0),"inputGVector": CIVector(x:0,y:0,z:0,w:0),"inputBVector": CIVector(x:0,y:0,z:0,w:0),"inputAVector": CIVector(x:0,y:0,z:0,w:0.35)]).transformed(by: CGAffineTransform(translationX: 5, y: -7)).applyingGaussianBlur(sigma: 7) }
  var s = RNG(s: 777 &+ UInt64(i) &* 104729)
  if stacked { for _ in 0..<(1 + i % 3) {
    let turn = Double.random(in: -0.35...0.35, using: &s), mx = Double.random(in: -0.12...0.12, using: &s), my = Double.random(in: -0.12...0.12, using: &s), bright = CGFloat.random(in: 0.93...1.02, using: &s)
    let flat = [(-w3/2,-0.5),(w3/2,-0.5),(w3/2,0.5),(-w3/2,0.5)].map { (x, y) in CGPoint(x: x * cos(turn) - y * sin(turn) + mx, y: x * sin(turn) + y * cos(turn) + my) }
    let plane = Projection(q), u = CIFilter.perspectiveTransform(), c = flat.map { P(plane.image(CGPoint(x: $0.x / w3 + 0.5, y: $0.y + 0.5))) }
    u.inputImage = CIImage(cgImage: ctx.makeImage()!); u.topLeft = c[0]; u.topRight = c[1]; u.bottomRight = c[2]; u.bottomLeft = c[3]
    let under = u.outputImage!.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x:bright,y:0,z:0,w:0),"inputGVector": CIVector(x:0,y:bright,z:0,w:0),"inputBVector": CIVector(x:0,y:0,z:bright,w:0)])
    bg = under.composited(over: shade(u.outputImage!).composited(over: bg)).cropped(to: frame)
  } }
  let sheet = CIFilter.perspectiveTransform(); sheet.inputImage = CIImage(cgImage: ctx.makeImage()!); sheet.topLeft = P(q[0]); sheet.topRight = P(q[1]); sheet.bottomRight = P(q[2]); sheet.bottomLeft = P(q[3])
  let paper = sheet.outputImage!
  let edge = paper.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x:0,y:0,z:0,w:0),"inputGVector": CIVector(x:0,y:0,z:0,w:0),"inputBVector": CIVector(x:0,y:0,z:0,w:0),"inputAVector": CIVector(x:0,y:0,z:0,w:0.35)]).applyingGaussianBlur(sigma: 14).transformed(by: CGAffineTransform(translationX: 10, y: -12))
  var scene = paper.composited(over: edge.composited(over: bg)).cropped(to: frame)
  let g = CIFilter.linearGradient(); g.point0 = CGPoint(x: CGFloat.random(in: 0...pw, using: &r), y: ph); g.point1 = CGPoint(x: CGFloat.random(in: 0...pw, using: &r), y: 0); g.color0 = CIColor(red: 1, green: 0.98, blue: 0.95); g.color1 = CIColor(red: 0.7, green: 0.69, blue: 0.68)
  scene = g.outputImage!.cropped(to: frame).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": scene])
  if i % 4 == 2 { // Schatten von Hand und Telefon
    let b = CIFilter.radialGradient(); b.center = CGPoint(x: CGFloat.random(in: 0.2...0.8, using: &r) * pw, y: CGFloat.random(in: 0...0.5, using: &r) * ph); b.radius0 = 300; b.radius1 = 1500; b.color0 = CIColor(red: 0.62, green: 0.62, blue: 0.64); b.color1 = CIColor(red: 1, green: 1, blue: 1)
    scene = b.outputImage!.cropped(to: frame).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": scene]) }
  scene = grain(scene.clampedToExtent().applyingGaussianBlur(sigma: Double.random(in: 0.4...1.8, using: &r)).cropped(to: frame), 1, 1, 0.05)
  let raw = ImageTools.context.createCGImage(scene, from: frame)!, data = ImageTools.jpeg(raw, quality: 0.85)!
  let photo = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil)!
  return Doc(lang: lang, type: type, company: c.0, core: c.1, date: date, scene: names[kind] + (i % 4 == 2 ? "+Schatten" : "") + (fold > 0 ? "+Knick" : ""), photo: photo, truth: q)
}
func error(_ c: [CGPoint]?, _ t: [CGPoint]) -> Double { guard let c else { return 1 }; let D = hypot(3024.0, 4032)
  return (0..<4).map { s in (0..<4).map { hypot((c[($0+s)%4].x - t[$0].x) * 3024, (c[($0+s)%4].y - t[$0].y) * 4032) / D }.max()! }.min()! }
func flat(_ c: [CGPoint]?) -> [Double] { (c ?? []).flatMap { [Double($0.x), Double($0.y)] } }
func plain(_ s: String) -> String { ForeignWords.folded(s).filter { $0.isLetter || $0.isNumber } }

#if !VERGLEICH // Vergleich.swift nutzt nur den Bildgenerator
@main struct Bench { static func main() async {
  let a = CommandLine.arguments, shard = Int(a[1])!, of = Int(a[2])!, first = Int(a[3])!, count = Int(a[4])!, out = a[5]
  if out == "stapel" { // nur die Ecken: Bildnummer, Eckfehler, abgeschnittener Anteil des Blatts, Sekunden
    for i in stride(from: first + shard, to: first + count, by: of) {
      let d = make(i, stacked: true), t = Date(), quad = await CornerDetector.thorough(d.photo), time = Date().timeIntervalSince(t)
      var lost: CGFloat = quad == nil ? 1 : 0
      if let quad { let plane = Projection(quad.corners); for c in d.truth { let p = plane.page(c); lost = max(lost, -p.x, p.x - 1, -p.y, p.y - 1) } }
      print(i, String(format: "%.4f %.4f %.2f", error(quad?.corners, d.truth), lost, time)) }
    return }
  for i in stride(from: first + shard, to: first + count, by: of) {
    let d = make(i)
    if a.count > 6 { try? ImageTools.jpeg(ImageTools.scaled(d.photo, maxDimension: 900), quality: 0.7)!.write(to: URL(fileURLWithPath: out + "/bild_\(i).jpg")) }
    let start = Date()
    let quad = await CornerDetector.thorough(d.photo)
    let cornerTime = Date().timeIntervalSince(start)
    var apple: [CGPoint]?
    if let o = try? await ImageRequestHandler(d.photo).perform(DetectDocumentSegmentationRequest()) { apple = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) } }
    var recipe = PageRecipe(); if let quad { recipe.quad = quad }
    var page = PageProcessor.render(d.photo, recipe), reading = await TextReader.read(page)
    if let n = reading.uprightTurns, n != 0 { page = ImageTools.rotated(page, quarterTurns: n); reading = await TextReader.read(page) }
    let rules = DocumentReader.rules(reading.lines), full = await DocumentReader.details(reading.lines, known: [:])
    func same(_ x: DocumentDetails) -> [Bool] {
      let n = plain(x.issuer ?? ""), k = plain(d.core), dc = x.date.map { Calendar.current.dateComponents([.year,.month,.day], from: $0) }
      return [x.type == d.type, !n.isEmpty && (n.contains(k) || (n.count >= 5 && k.contains(n))), dc?.year == d.date.year && dc?.month == d.date.month && dc?.day == d.date.day] }
    let row: [String: Any] = ["i": i, "lang": d.lang, "type": d.type.rawValue, "scene": d.scene, "truth": flat(d.truth), "found": flat(quad?.corners), "appleFound": flat(apple), "err": error(quad?.corners, d.truth), "apple": error(apple, d.truth), "rules": same(rules), "full": same(full), "gotType": full.type.map { "\($0.rawValue)" } ?? "-", "gotIssuer": full.issuer ?? "-", "issuer": d.company, "gotDate": full.date.map { $0.formatted(.iso8601.year().month().day()) } ?? "-", "date": String(format: "%04d-%02d-%02d", d.date.year!, d.date.month!, d.date.day!), "lines": reading.lines.count, "tCorner": cornerTime, "t": Date().timeIntervalSince(start)]
    let line = String(data: try! JSONSerialization.data(withJSONObject: row, options: .sortedKeys), encoding: .utf8)! + "\n"
    let h = FileHandle(forWritingAtPath: out + "/r\(shard).jsonl")!; h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
  }
} }
#endif
