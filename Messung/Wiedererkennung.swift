// Misst, ob die App dasselbe Blatt am Inhalt wiedererkennt und ähnliche Blätter unterscheidet. Aufruf über wiedererkennung.sh.
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation
struct G: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
let kinds = ["vordruck_werte","vordruck_nummer","hand_felder","leer_ausgefuellt","briefkopf","leer","notiz","skizze","bild"]
let pool = "Garten Fenster Lampe Treffen Dienstag Angebot Prüfung Heizung Keller Schule Termin Farbe Regal Kaffee Mühle Lieferung Vertrag Zahlung Straße Muster Brücke Wasser Sommer Winter Kirche Schrank Werkzeug Karton Papier Tinte Stempel Koffer Bahnhof Zucker Mehl Butter Rechnung Antwort Meldung Frist Beitrag Mitglied Verein Wandern Fahrrad Schlüssel Tasche Garage Dachboden Teppich".split(separator: " ").map(String.init)
/// base: Vordruck/Briefkopf; variant: Inhalt.
func page(_ kind: String, _ base: Int, _ variant: Int) -> CGImage {
 let W = 1240, H = 1754
 let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
 c.setFillColor(CGColor(srgbRed: 0.96, green: 0.955, blue: 0.94, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
 var b = G(s: UInt64(base) &* 7919 &+ 5), v = G(s: UInt64(base) &* 104729 &+ UInt64(variant) &* 1299709 &+ 11)
 func put(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ font: String = "Helvetica", right: Bool = false, blue: Bool = false) {
  let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): blue ? CGColor(srgbRed: 0.1, green: 0.15, blue: 0.5, alpha: 1) : CGColor(gray: 0.12, alpha: 1)]))
  c.textPosition = CGPoint(x: right ? x - CTLineGetTypographicBounds(l, nil, nil, nil) : x, y: CGFloat(H) - y); CTLineDraw(l, c) }
 func some(_ n: Int, _ g: inout G) -> String { (0..<n).map { _ in pool.randomElement(using: &g)! }.joined(separator: " ") }
 func num(_ d: Int, _ g: inout G) -> String { (0..<d).map { "\(Int.random(in: ($0 == 0 ? 1 : 0)...9, using: &g))" }.joined() }
 func date(_ g: inout G) -> String { String(format: "%02d.%02d.202%d", Int.random(in: 1...28, using: &g), Int.random(in: 1...12, using: &g), Int.random(in: 4...6, using: &g)) }
 func money(_ g: inout G) -> String { num(Int.random(in: 2...3, using: &g), &g) + "," + num(2, &g) + " €" }
 let hand = ["BradleyHandITCTT-Bold", "Noteworthy-Light", "SnellRoundhand", "ChalkboardSE-Light"][base % 4]
 if kind == "leer" { return c.makeImage()! }
 if kind == "notiz" { for k in 0..<(6 + base % 6) { put(some(4, &v), 110, 220 + CGFloat(k) * 105, 48, hand, blue: true) }; return c.makeImage()! }
 if kind == "skizze" { c.setStrokeColor(CGColor(gray: 0.2, alpha: 1)); c.setLineWidth(5)
  for _ in 0..<9 { let x = CGFloat.random(in: 120...900, using: &v), y = CGFloat.random(in: 150...1400, using: &v), w = CGFloat.random(in: 80...420, using: &v), h = CGFloat.random(in: 80...420, using: &v)
   switch Int.random(in: 0...2, using: &v) { case 0: c.stroke(CGRect(x: x, y: y, width: w, height: h)); case 1: c.strokeEllipse(in: CGRect(x: x, y: y, width: w, height: h)); default: c.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x + w, y: y + h)]) } }
  return c.makeImage()! }
 if kind == "bild" { for _ in 0..<40 { c.setFillColor(CGColor(srgbRed: .random(in: 0...1, using: &v), green: .random(in: 0...1, using: &v), blue: .random(in: 0...1, using: &v), alpha: 0.8)); let r = CGFloat.random(in: 60...330, using: &v); c.fillEllipse(in: CGRect(x: .random(in: 100...1000, using: &v), y: .random(in: 150...1500, using: &v), width: r, height: r)) }; return c.makeImage()! }
 let firm = some(2, &b)
 put(firm + " GmbH", 110, 150, 48, "Helvetica-Bold"); put("Musterweg \(num(2, &b)) · 12345 Musterstadt", 110, 195, 24)
 put(firm + " GmbH · IBAN DE00 1234 5678 0000 0000 00 · Amtsgericht Musterstadt HRB \(num(4, &b))", 110, 1670, 20)
 if kind == "briefkopf" { put("Erika Beispiel", 110, 380, 29); put("12345 Musterstadt", 110, 420, 29); put(date(&v), 1130, 560, 28, right: true); for k in 0..<14 { put(some(6, &v), 110, 680 + CGFloat(k) * 52, 29) }; return c.makeImage()! }
 put("Erika Beispiel", 110, 380, 29); put("Hauptstr. 5", 110, 420, 29); put("12345 Musterstadt", 110, 460, 29)
 if kind.hasPrefix("vordruck") { let only = kind == "vordruck_nummer", nr = Int(num(6, &b))!
  put("Rechnung", 110, 640, 56, "Helvetica-Bold"); put("Rechnungsnummer \(only ? nr + variant : nr + variant * Int.random(in: 11...900, using: &v))", 110, 720, 29)
  put("Datum: " + (only ? date(&b) : date(&v)), 1130, 560, 28, right: true)
  for k in 0..<5 { put(some(3, &b), 110, 830 + CGFloat(k) * 56, 29); put(only ? money(&b) : money(&v), 1130, 830 + CGFloat(k) * 56, 29, right: true) }
  put("Gesamtbetrag", 110, 1180, 34, "Helvetica-Bold"); put(only ? money(&b) : money(&v), 1130, 1180, 34, "Helvetica-Bold", right: true); put("Zahlbar innerhalb von 14 Tagen ohne Abzug.", 110, 1300, 29)
  return c.makeImage()! }
 put("Antrag auf Erstattung", 110, 640, 50, "Helvetica-Bold")
 for (k, l) in ["Name, Vorname", "Anschrift", "Geburtsdatum", "Kundennummer", "Betrag in Euro", "Grund der Erstattung", "Ort, Datum", "Unterschrift"].enumerated() { let y = 760 + CGFloat(k) * 95; put(l, 110, y, 27); c.setStrokeColor(CGColor(gray: 0.5, alpha: 1)); c.setLineWidth(2); c.strokeLineSegments(between: [CGPoint(x: 450, y: CGFloat(H) - y - 8), CGPoint(x: 1130, y: CGFloat(H) - y - 8)])
  if kind == "hand_felder" || variant > 0 { let t = k == 2 || k == 6 ? date(&v) : k == 3 ? num(7, &v) : k == 4 ? money(&v) : some(k == 7 ? 1 : 2, &v); put(t, 470, y, 46, hand, blue: true) } }
 return c.makeImage()!
}
func shoot(_ page: CGImage, _ seed: Int, _ long: CGFloat, blur: Double) -> (CGImage, Quad) {
 var g = G(s: UInt64(seed) &* 31 &+ 3); let turns = [0, 0, 0, 2, 1, 3][seed % 6]
 let p = ImageTools.rotated(page, quarterTurns: turns), side = turns % 2 == 1, w = long * 0.75, h = long, m = side ? 0.24 : 0.09
 func j() -> CGFloat { .random(in: -0.045...0.045, using: &g) }
 let mx: CGFloat = side ? 0.08 : 0.12
 let q = Quad(corners: [CGPoint(x: mx + j(), y: m + j()), CGPoint(x: 1 - mx + j(), y: m + j()), CGPoint(x: 1 - mx + j(), y: 1 - m + j()), CGPoint(x: mx + j(), y: 1 - m + j())])
 func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
 let f = CIFilter.perspectiveTransform(); f.inputImage = CIImage(cgImage: p); f.topLeft = pt(q.corners[0]); f.topRight = pt(q.corners[1]); f.bottomRight = pt(q.corners[2]); f.bottomLeft = pt(q.corners[3])
 let frame = CGRect(x: 0, y: 0, width: w, height: h), l = CIFilter.linearGradient(); l.point0 = CGPoint(x: .random(in: 0...w, using: &g), y: h); l.point1 = CGPoint(x: .random(in: 0...w, using: &g), y: 0); l.color0 = CIColor(red: 1, green: 0.98, blue: 0.95); l.color1 = CIColor(red: 0.62, green: 0.6, blue: 0.58)
 var s = f.outputImage!.composited(over: CIImage(color: CIColor(red: 0.35, green: 0.25, blue: 0.18))).cropped(to: frame)
 s = l.outputImage!.cropped(to: frame).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": s])
 let noise = CIFilter.randomGenerator().outputImage!.transformed(by: CGAffineTransform(translationX: CGFloat(-seed * 37 % 500), y: 0)).applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1)]).cropped(to: frame)
 s = noise.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": s.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: frame)]).cropped(to: frame)
 // Die Ecken sitzen in der Kamera nicht genau.
 var found = q; for i in 0..<4 { found.corners[i].x += .random(in: -0.006...0.006, using: &g); found.corners[i].y += .random(in: -0.006...0.006, using: &g) }
 return (ImageTools.context.createCGImage(s, from: frame)!, found)
}

/// Kleineres Kamerabild wie in der App: Ecken schnell gefunden, bei Zweifel gründlich.
func live(_ photo: CGImage, _ size: CGFloat, blurred: Bool) async -> SheetPrint? {
 var image = ImageTools.scaled(photo, maxDimension: size)
 if blurred { let c = CIImage(cgImage: image); image = ImageTools.context.createCGImage(c.clampedToExtent().applyingGaussianBlur(sigma: 1.3).applyingFilter("CIExposureAdjust", parameters: ["inputEV": -0.7]).cropped(to: c.extent), from: c.extent)! }
 let found = await CornerDetector.quick(image)
 let isOdd = found.map { $0.confidence < 0.9 || PageStack.isDoubtful($0.quad, width: CGFloat(image.width), height: CGFloat(image.height)) } ?? true
 return await SheetPrint.read(image, isOdd ? await CornerDetector.thorough(image)?.straight ?? found?.quad ?? .full : found!.quad)
}
struct Record: Codable { var kind: String; var number: Int; var sheet: Int; var print: SheetPrint }
func count(_ v: [SheetPrint.Verdict]) -> String { "gleich \(v.count { $0 == .same }), unklar \(v.count { $0 == .unclear }), neu \(v.count { $0 == .new })" }

@main struct M { static func main() async throws { let a = CommandLine.arguments
 switch a[1] {
 case "erzeugt": // Teil, Teile, Anzahl: je Art ein Paar gleicher und ein Paar verschiedener Blätter
  let part = Int(a[2])!, parts = Int(a[3])!
  for i in 0..<Int(a[4])! { for (n, kind) in kinds.enumerated() where (i * kinds.count + n) % parts == part {
   let one = page(kind, i, 0), two = page(kind, i, 1), blur = [0.5, 0.9, 1.3][i % 3]
   let (photo, q) = shoot(one, i * 5 + 1, 1600, blur: 0.4), (again, r) = shoot(one, i * 5 + 2 + i / 6, 1440, blur: blur), (other, t) = shoot(two, i * 5 + 3 + i / 6, 1440, blur: blur)
   guard let old = await SheetPrint.read(photo, q), let same = await SheetPrint.read(again, r), let new = await SheetPrint.read(other, t) else { fatalError("nicht gelesen") }
   Swift.print(kind, same.verdict(against: old), new.verdict(against: old)) } }
 case "lesen": // Ordner, Blattnummern, Teil, Teile, Ausgabe
  let sheets = a[3].split(separator: ",").map { Int($0)! }, part = Int(a[4])!, parts = Int(a[5])!
  var records: [Record] = []
  for n in sheets.indices where n % parts == part {
   let photo = ImageTools.load(URL(fileURLWithPath: "\(a[2])/\(n + 1).heic"))!
   func add(_ kind: String, _ print: SheetPrint?) { if let print { records.append(Record(kind: kind, number: n, sheet: sheets[n], print: print)) } }
   add("Foto", await SheetPrint.read(ImageTools.scaled(photo, maxDimension: 1600), await CornerDetector.thorough(photo) ?? .full))
   add("1440 Punkte", await live(photo, 1440, blurred: false)); add("1080 Punkte", await live(photo, 1080, blurred: false)); add("1440 Punkte, unscharf und dunkel", await live(photo, 1440, blurred: true)) }
  try JSONEncoder().encode(records).write(to: URL(fileURLWithPath: a[6]))
 default: // Dateien: jedes Kamerabild gegen jedes andere Foto
  let all = try a[2...].flatMap { try JSONDecoder().decode([Record].self, from: Data(contentsOf: URL(fileURLWithPath: $0))) }, photos = all.filter { $0.kind == "Foto" }
  for kind in ["1440 Punkte", "1080 Punkte", "1440 Punkte, unscharf und dunkel"] { var same: [SheetPrint.Verdict] = [], other = same
   for live in all where live.kind == kind { for photo in photos where photo.number != live.number { let v = live.print.verdict(against: photo.print); if live.sheet == photo.sheet { same.append(v) } else { other.append(v) } } }
   Swift.print("\(kind) | dasselbe Blatt: \(count(same)) | anderes Blatt: \(count(other))") }
 } } }
