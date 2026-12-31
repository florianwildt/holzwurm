// Misst fertige Scans beliebiger Apps an denselben Fotos. Apps geben keine Eckpunkte heraus, deshalb wird der Scan auf das Foto gelegt:
// erst grob über gleiche Textzeilen, dann fein über viele kleine Bildausschnitte. Die vier Bildecken des Scans zeigen dann, wo die App geschnitten hat.
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Vision

struct Gray { var w: Int, h: Int, p: [Float]
  init(_ image: CGImage, _ w: Int, _ h: Int) {
    self.w = w; self.h = h; var bytes = [UInt8](repeating: 0, count: w * h)
    bytes.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!; c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    p = bytes.map(Float.init) }
  func at(_ x: Double, _ y: Double) -> Float? {
    guard x >= 0, y >= 0, x < Double(w - 1), y < Double(h - 1) else { return nil }
    let i = Int(x), j = Int(y), a = Float(x - Double(i)), b = Float(y - Double(j)), k = j * w + i
    return (p[k] * (1 - a) + p[k + 1] * a) * (1 - b) + (p[k + w] * (1 - a) + p[k + w + 1] * a) * b }
}
typealias Pair = (a: CGPoint, b: CGPoint)
func apply(_ m: [Double], _ p: CGPoint) -> CGPoint { let x = Double(p.x), y = Double(p.y), w = m[6]*x + m[7]*y + 1; return CGPoint(x: (m[0]*x + m[1]*y + m[2]) / w, y: (m[3]*x + m[4]*y + m[5]) / w) }
/// Kleinste Quadrate, Koordinaten in 0...1, damit das Gleichungssystem gut gestellt ist.
func fit(_ pairs: [Pair]) -> [Double]? {
  guard pairs.count >= 4 else { return nil }
  var A = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
  for q in pairs { let x = Double(q.a.x), y = Double(q.a.y), u = Double(q.b.x), v = Double(q.b.y)
    for r in [[x,y,1,0,0,0,-u*x,-u*y,u],[0,0,0,x,y,1,-v*x,-v*y,v]] { for i in 0..<8 { for j in 0..<9 { A[i][j] += r[i] * r[j] } } } }
  for c in 0..<8 { let k = (c..<8).max { abs(A[$0][c]) < abs(A[$1][c]) }!; A.swapAt(c, k); guard abs(A[c][c]) > 1e-12 else { return nil }
    for r in 0..<8 where r != c { let f = A[r][c] / A[c][c]; if f != 0 { for j in c..<9 { A[r][j] -= f * A[c][j] } } } }
  return (0..<8).map { A[$0][8] / A[$0][$0] }
}
/// Drehung in Vierteln, Punkte in 0...1 mit Ursprung oben links.
func turned(_ p: CGPoint, back n: Int) -> CGPoint { switch (n % 4 + 4) % 4 { case 1: CGPoint(x: p.y, y: 1 - p.x); case 2: CGPoint(x: 1 - p.x, y: 1 - p.y); case 3: CGPoint(x: 1 - p.y, y: p.x); default: p } }
struct Words { var lines: [(String, [CGPoint])]; var score: Double }
func words(_ image: CGImage) async -> Words {
  var best = Words(lines: [], score: -1)
  for n in 0..<4 {
    var r = RecognizeTextRequest(); r.recognitionLevel = .accurate; r.usesLanguageCorrection = false
    guard let found = try? await ImageRequestHandler(ImageTools.rotated(image, quarterTurns: n)).perform(r) else { continue }
    var lines: [(String, [CGPoint])] = [], score = 0.0
    for o in found { guard let t = o.topCandidates(1).first else { continue }
      let key = t.string.lowercased().filter { $0.isLetter || $0.isNumber }; guard key.count >= 4 else { continue }
      let pts = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
      // Nur Zeilen, die in dieser Lage waagerecht laufen, zählen als richtig herum.
      if pts[1].x > pts[0].x { score += Double(key.count) * Double(t.confidence) }
      lines.append((key, pts.map { turned($0, back: n) })) }
    if score > best.score { best = Words(lines: lines, score: score) }
  }
  return best
}
struct Fit { var corners: [CGPoint]; var patches: Int; var residual: Double } // Rest in Pixeln des Scans (1240 breit)
func locate(_ scan: CGImage, in photo: CGImage, _ known: Words? = nil) async -> Fit? {
  let a = await words(scan); let b: Words = if let known { known } else { await words(photo) }
  let same = a.lines.flatMap { l in b.lines.filter { $0.0 == l.0 }.map { (l.1, $0.1) } }
  guard same.count >= 2 else { return nil }
  let all: [Pair] = same.flatMap { s in (0..<4).map { (s.0[$0], s.1[$0]) } }
  var rng = RNG(s: 7), best: [Pair] = []
  for _ in 0..<3000 { // je zwei Zeilen geben acht Punkte
    let i = Int.random(in: 0..<same.count, using: &rng), j = Int.random(in: 0..<same.count, using: &rng); guard i != j, let m = fit(Array(all[i*4..<i*4+4] + all[j*4..<j*4+4])) else { continue }
    let ok = all.filter { let p = apply(m, $0.a); return hypot(p.x - $0.b.x, p.y - $0.b.y) < 0.012 }; if ok.count > best.count { best = ok } }
  guard best.count >= 12, var m = fit(best) else { return nil }
  let long = 1754.0, k = long / Double(max(scan.width, scan.height)), W = Int(Double(scan.width) * k), H = Int(Double(scan.height) * k)
  let s = Gray(scan, W, H), f = Gray(photo, photo.width / 2, photo.height / 2), half = 14
  var count = 0, residual = 0.0
  for (round, reach) in [16, 8, 4, 3].enumerated() {
    // Foto in die Lage des Scans bringen und Ausschnitte vergleichen
    var g = [Float](repeating: -1, count: W * H)
    for y in 0..<H { for x in 0..<W { let p = apply(m, CGPoint(x: (Double(x) + 0.5) / Double(W), y: (Double(y) + 0.5) / Double(H))); g[y*W+x] = f.at(p.x * Double(f.w) - 0.5, p.y * Double(f.h) - 0.5) ?? -1 } }
    var pairs: [Pair] = []
    let edge = half + reach + 1
    for cy in stride(from: edge, to: H - edge, by: 22) { for cx in stride(from: edge, to: W - edge, by: 22) {
      var t = [Float](); for y in -half...half { for x in -half...half { t.append(s.p[(cy+y)*W+cx+x]) } }
      let mean = t.reduce(0, +) / Float(t.count); for i in t.indices { t[i] -= mean }; let tt = t.reduce(0) { $0 + $1 * $1 }
      guard tt / Float(t.count) > 250 else { continue } // leere Fläche
      func score(_ dx: Int, _ dy: Int) -> Float {
        var sum: Float = 0, sq: Float = 0, cross: Float = 0, i = 0
        for y in -half...half { let row = (cy+dy+y)*W + cx+dx; for x in -half...half { let v = g[row+x]; if v < 0 { return -1 }; sum += v; sq += v*v; cross += v*t[i]; i += 1 } }
        let v = sq - sum*sum/Float(t.count); return v > 1 ? cross / (v * tt).squareRoot() : -1 }
      var top: Float = -1, bx = 0, by = 0
      for dy in -reach...reach { for dx in -reach...reach { let c = score(dx, dy); if c > top { top = c; bx = dx; by = dy } } }
      guard top > 0.8, abs(bx) < reach, abs(by) < reach else { continue }
      func sub(_ l: Float, _ r: Float) -> Double { let d = l - 2*top + r; return d < -1e-6 ? Double((l - r) / (2 * d)) : 0 }
      let ex = Double(bx) + sub(score(bx-1, by), score(bx+1, by)), ey = Double(by) + sub(score(bx, by-1), score(bx, by+1))
      let from = CGPoint(x: (Double(cx) + 0.5) / Double(W), y: (Double(cy) + 0.5) / Double(H))
      pairs.append((from, apply(m, CGPoint(x: from.x + ex / Double(W), y: from.y + ey / Double(H))))) } }
    guard pairs.count >= 12, var next = fit(pairs) else { if round == 0 { return nil }; break }
    func off(_ q: Pair) -> Double { let p = apply(next, q.a); let u = 1e-3, px = apply(next, CGPoint(x: q.a.x + u, y: q.a.y)); let scale = hypot(px.x - p.x, px.y - p.y) / (u * Double(W)); return hypot(p.x - q.b.x, p.y - q.b.y) / scale }
    for _ in 0..<4 { let d = pairs.map(off), mid = d.sorted()[d.count/2], keep = zip(pairs, d).filter { $0.1 <= max(0.5, 3 * mid) }.map(\.0); guard keep.count >= 12, let better = fit(keep) else { break }; next = better; pairs = keep }
    m = next; count = pairs.count; let d = pairs.map(off).sorted(); residual = d[d.count/2]
  }
  return Fit(corners: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].map { apply(m, $0) }, patches: count, residual: residual)
}
func json(_ row: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: row, options: .sortedKeys), encoding: .utf8)! }
func median(_ v: [Double]) -> Double { let s = v.sorted(); return s.isEmpty ? .nan : (s[(s.count-1)/2] + s[s.count/2]) / 2 }
func pages(_ url: URL, long: CGFloat = 2400) -> [CGImage] {
  guard url.pathExtension.lowercased() == "pdf", let pdf = CGPDFDocument(url as CFURL) else { return ImageTools.load(url).map { [$0] } ?? [] }
  return (1...max(1, pdf.numberOfPages)).compactMap { pdf.page(at: $0) }.map { page in
    let box = page.getBoxRect(.cropBox), swap = page.rotationAngle % 180 != 0, k = long / max(box.width, box.height), w = Int((swap ? box.height : box.width) * k), h = Int((swap ? box.width : box.height) * k)
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.interpolationQuality = .high
    c.scaleBy(x: k, y: k); if page.rotationAngle != 0 { c.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: CGFloat(w) / k, height: CGFloat(h) / k), rotate: 0, preserveAspectRatio: true)) } else { c.translateBy(x: -box.minX, y: -box.minY) }
    c.drawPDFPage(page); return c.makeImage()! }
}

func cut(_ image: CGImage, _ c: [CGPoint]) -> CGImage {
  let f = CIFilter.perspectiveCorrection(), w = CGFloat(image.width), h = CGFloat(image.height); func P(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
  f.inputImage = CIImage(cgImage: image); f.topLeft = P(c[0]); f.topRight = P(c[1]); f.bottomRight = P(c[2]); f.bottomLeft = P(c[3])
  return ImageTools.context.createCGImage(f.outputImage!, from: f.outputImage!.extent.integral)! }

func scanFiles(_ dir: URL) -> [URL] { try! FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { ["pdf","jpg","jpeg","png","heic"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending } }

@main struct Compare { static func main() async {
  let a = CommandLine.arguments
  switch a[1] {
  case "bilder": // bilder <erste Nummer> <Anzahl> <Ordner>
    for i in Int(a[2])!..<Int(a[2])! + Int(a[3])! { try! ImageTools.jpeg(make(i).photo, quality: 0.95)!.write(to: URL(fileURLWithPath: a[4] + "/HW-\(i).jpg")) }
  case "probe": // probe <erste Nummer> <Anzahl>: Scans mit bekannten Ecken herstellen und zurückrechnen
    var off: [Double] = [], lost = 0
    for i in Int(a[2])!..<Int(a[2])! + Int(a[3])! {
      let d = make(i), w = await words(d.photo); var r = RNG(s: UInt64(i))
      var cases: [(String, Quad)] = [("Wahr", Quad(corners: d.truth))]
      cases.append(("Verschoben", Quad(corners: d.truth.map { CGPoint(x: min(1, max(0, $0.x + .random(in: -0.03...0.03, using: &r))), y: min(1, max(0, $0.y + .random(in: -0.03...0.03, using: &r)))) })))
      if let q = await CornerDetector.thorough(d.photo) { cases.append(("Holzwurm", q)) }
      for (name, q) in cases {
        // Verschoben: reine Perspektivkorrektur ohne Holzwurm, gedreht und grau
        let raw = name == "Holzwurm" ? { var recipe = PageRecipe(); recipe.quad = q; return PageProcessor.render(d.photo, recipe) }() : cut(d.photo, q.corners)
        let made = name == "Verschoben" ? ImageTools.grayscale(ImageTools.rotated(raw, quarterTurns: i % 4)) : raw
        // verkleinert und stark komprimiert, wie es Apps ablegen
        let page = ImageTools.scaled(made, maxDimension: name == "Verschoben" ? 1600 : 2400)
        let scan = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(ImageTools.jpeg(page, quality: 0.5)! as CFData, nil)!, 0, nil)!
        guard let f = await locate(scan, in: d.photo, w) else { lost += 1; print(i, name, d.scene, "nicht zugeordnet"); continue }
        let e = error(f.corners, q.corners) * 100; off.append(e); print(i, name, d.scene, String(format: "Abweichung %.3f %%, %d Ausschnitte, Rest %.2f px", e, f.patches, f.residual)) } }
    let s = off.sorted(); print(String(format: "Verfahren: %d Scans, Median %.3f %%, 95 %% unter %.3f %%, höchstens %.3f %%, nicht zugeordnet %d", s.count, median(s), s[Int(Double(s.count - 1) * 0.95)], s.last!, lost))
  case "werten": // werten <erste Nummer> <Anzahl> <Ordner der App> <Teil> <Teile>: Dateien in Namensfolge, PDF-Seiten der Reihe nach
    let dir = URL(fileURLWithPath: a[4]), files = scanFiles(dir)
    let scans = files.flatMap { pages($0) }, n = Int(a[3])!
    guard scans.count == n else { FileHandle.standardError.write("Erwartet \(n) Seiten, gefunden \(scans.count)\n".data(using: .utf8)!); exit(1) }
    for k in stride(from: Int(a[5])!, to: n, by: Int(a[6])!) { let i = Int(a[2])! + k, d = make(i), f = await locate(scans[k], in: d.photo)
      print(json(["i": i, "app": dir.lastPathComponent, "scene": d.scene, "type": d.type.rawValue, "truth": flat(d.truth), "found": flat(f?.corners), "err": f.map { error($0.corners, d.truth) as Any } ?? NSNull(), "patches": f?.patches ?? 0, "residual": f?.residual ?? 0])) }
  case "druck": makePrint(URL(fileURLWithPath: a[2])) // druck <PDF>
  case "papier": // papier <Druckbogen> <Ordner der App> <Teil> <Teile>
    let refs = await references(URL(fileURLWithPath: a[2])), dir = URL(fileURLWithPath: a[3]), scans = scanFiles(dir).flatMap { pages($0) }
    for k in stride(from: Int(a[4])!, to: scans.count, by: Int(a[5])!) {
      let n = await identify(scans[k], refs), f: Fit? = if let n { await locate(scans[k], in: refs[n].image, refs[n].words) } else { nil }
      print(json(["seite": k + 1, "app": dir.lastPathComponent, "blatt": n.map { $0 + 1 as Any } ?? NSNull(), "lage": n.map { sheets[$0].place as Any } ?? NSNull(), "found": flat(f?.corners), "err": f.map { paperError($0.corners) as Any } ?? NSNull(), "patches": f?.patches ?? 0, "residual": f?.residual ?? 0])) }
  case "papierprobe": // papierprobe <Druckbogen> <Teil> <Teile>: Scans mit bekanntem Schnittfehler, auch über den Rand hinaus
    let refs = await references(URL(fileURLWithPath: a[2]))
    for n in stride(from: Int(a[3])!, to: refs.count, by: Int(a[4])!) {
      let r = refs[n].image, m = 200, w = r.width + 2 * m, h = r.height + 2 * m; var g = RNG(s: UInt64(n))
      let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.setFillColor(CGColor(gray: 0.4, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); c.draw(r, in: CGRect(x: m, y: m, width: r.width, height: r.height))
      let q = Quad.full.corners.map { CGPoint(x: $0.x + .random(in: -0.04...0.04, using: &g), y: $0.y + .random(in: -0.04...0.04, using: &g)) }
      let shot = cut(c.makeImage()!, q.map { CGPoint(x: ($0.x * CGFloat(r.width) + CGFloat(m)) / CGFloat(w), y: ($0.y * CGFloat(r.height) + CGFloat(m)) / CGFloat(h)) })
      let scan = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(ImageTools.jpeg(ImageTools.scaled(ImageTools.grayscale(ImageTools.rotated(shot, quarterTurns: n % 4)), maxDimension: 1600), quality: 0.5)! as CFData, nil)!, 0, nil)!
      let hit = await identify(scan, refs); guard hit == n, let f = await locate(scan, in: r, refs[n].words) else { print(n + 1, "nicht zugeordnet", hit.map { $0 + 1 } ?? 0); continue }
      let gap = paperGap(f.corners, q)
      print(n + 1, String(format: "Schnittfehler %.2f %%, gemessen %.2f %%, Abweichung %.3f %%", paperError(q) * 100, paperError(f.corners) * 100, gap * 100)) }
  case "originale": // originale <Druckbogen> <Ordner mit 1.heic … und Scan.json> <Teil> <Teile> <Bildordner>: gespeicherte und neu erkannte Ecken gegen die wahre Lage im Foto
    let refs = await references(URL(fileURLWithPath: a[2])), dir = URL(fileURLWithPath: a[3])
    struct Saved: Decodable { struct Page: Decodable { var file: String; var recipe: PageRecipe }; var pages: [Page] }
    let saved = try! JSONDecoder().decode(Saved.self, from: Data(contentsOf: dir.appending(path: "Scan.json"))).pages
    for k in stride(from: Int(a[4])!, to: saved.count, by: Int(a[5])!) {
      guard let photo = ImageTools.load(dir.appending(path: saved[k].file)), let n = await identify(photo, refs), let f = await locate(refs[n].image, in: photo) else { print(json(["seite": k + 1, "blatt": NSNull()])); continue }
      let w = Double(photo.width), h = Double(photo.height), t = f.corners, d = (hypot((t[2].x - t[0].x) * w, (t[2].y - t[0].y) * h) + hypot((t[3].x - t[1].x) * w, (t[3].y - t[1].y) * h)) / 2
      func off(_ c: [CGPoint]?) -> Any { guard let c else { return NSNull() }; func gap(_ s: Int, _ i: Int) -> Double { hypot((c[(i+s)%4].x - t[i].x) * w, (c[(i+s)%4].y - t[i].y) * h) / d }; return (0..<4).map { s in (0..<4).map { gap(s, $0) }.max()! }.min()! }
      let start = Date(), now = await CornerDetector.thorough(photo), time = Date().timeIntervalSince(start), deep = await CornerDetector.thorough(photo, deep: true)
      var apple: [CGPoint]?; if let o = try? await ImageRequestHandler(photo).perform(DetectDocumentSegmentationRequest()) { apple = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) } }
      print(json(["seite": k + 1, "blatt": n + 1, "gespeichert": off(saved[k].recipe.quad.corners), "jetzt": off(now?.corners), "gruendlich": off(deep?.corners), "apple": off(apple), "dauer": time, "wahr": flat(t), "rest": f.residual]))
      let c = CGContext(data: nil, width: photo.width / 3, height: photo.height / 3, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
      c.draw(photo, in: CGRect(x: 0, y: 0, width: c.width, height: c.height)); c.setLineWidth(5)
      for (q, color) in [(t, CGColor(red: 0, green: 0.8, blue: 0.2, alpha: 1)), (saved[k].recipe.quad.corners, CGColor(red: 1, green: 0, blue: 0, alpha: 1)), (now?.corners ?? [], CGColor(red: 0, green: 0.4, blue: 1, alpha: 1)), (apple ?? [], CGColor(red: 1, green: 0.8, blue: 0, alpha: 1))] where q.count == 4 { c.addLines(between: (q + [q[0]]).map { CGPoint(x: $0.x * CGFloat(c.width), y: (1 - $0.y) * CGFloat(c.height)) }); c.setStrokeColor(color); c.strokePath() }
      try! ImageTools.jpeg(c.makeImage()!, quality: 0.8)!.write(to: URL(fileURLWithPath: a[6] + "/blatt_\(n + 1).jpg")) }
  case "lesbar": // lesbar <Druckbogen> <Ordner der App>: Anteil der gedruckten Zeilen, die sich im Scan fehlerfrei wiederfinden
    let refs = await references(URL(fileURLWithPath: a[2])), dir = URL(fileURLWithPath: a[3])
    for (k, scan) in scanFiles(dir).flatMap({ pages($0) }).enumerated() { guard let n = await identify(scan, refs) else { continue }
      let want = Set(refs[n].words.lines.map(\.0)), got = Set((await words(scan)).lines.map(\.0)); print(json(["seite": k + 1, "app": dir.lastPathComponent, "blatt": n + 1, "zeilen": want.count, "gelesen": want.intersection(got).count])) }
  default: print("bilder | probe | werten | druck | papier | papierprobe") }
} }
