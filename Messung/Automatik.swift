import CoreGraphics
import CoreImage
import Foundation
/// Stellt aus echten Fotos (1.heic, 2.heic, …) Kamerabilder mit zitternder Hand nach und prüft damit den automatischen Auslöser.
/// Ausgabe je Foto: Nummer, Bild der ersten Auslösung (-1: nie), Bilder mit Fund, Aufnahmen der ersten und der folgenden Seite.
struct G: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }
@main struct M { static func main() async { let folder = CommandLine.arguments[1] + "/", s = Int(CommandLine.arguments[2])!, mode = CommandLine.arguments[3], count = Int(CommandLine.arguments[4])!
 for n in stride(from: 1 + s, through: count, by: 5) { var img = ImageTools.scaled(ImageTools.load(URL(fileURLWithPath: folder + "\(n).heic"))!, maxDimension: 1440)
  if mode == "leer" { // größter Streifen ohne das Blatt
   let q = await CornerDetector.thorough(img)!, X = q.corners.map(\.x), Y = q.corners.map(\.y), w = CGFloat(img.width), h = CGFloat(img.height)
   let x0 = X.min()! - 0.02, x1 = X.max()! + 0.02, y0 = Y.min()! - 0.02, y1 = Y.max()! + 0.02
   var strips: [CGRect] = [CGRect(x: 0, y: 0, width: max(x0, 0), height: 1), CGRect(x: 0, y: 0, width: 1, height: max(y0, 0))]
   if x1 < 1 { strips.append(CGRect(x: x1, y: 0, width: 1 - x1, height: 1)) }
   if y1 < 1 { strips.append(CGRect(x: 0, y: y1, width: 1, height: 1 - y1)) }
   func size(_ r: CGRect) -> CGFloat { r.width * r.height }
   let r = strips.max { size($0) < size($1) }!
   img = img.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h))! }
  var W = CGFloat(img.width), H = CGFloat(img.height), c = CIImage(cgImage: img).clampedToExtent()
  var before = 0
  var g = G(s: UInt64(n) &* 77), new = AutoShutter(), live = LiveOutline(), first = -1, x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, found = 0, shots = 0, blurred = 0
  for k in 0..<(mode == "wechsel" ? 120 : 40) { let begin = Date()
   if mode == "wechsel", k == 80 { img = ImageTools.scaled(ImageTools.load(URL(fileURLWithPath: folder + "\(n % count + 1).heic"))!, maxDimension: 1440); W = CGFloat(img.width); H = CGFloat(img.height); c = CIImage(cgImage: img).clampedToExtent(); before = shots } // 40 Bilder, rund vier Sekunden; Handzittern als träger Zufallslauf, bei "schwenk" gleichmäßige Bewegung
   vx = vx * 0.7 + Double.random(in: -1...1, using: &g) * 2.2; vy = vy * 0.7 + Double.random(in: -1...1, using: &g) * 2.2; x += vx - x * 0.08; y += vy - y * 0.08
   if mode == "schwenk" { x = Double(k % 20 < 10 ? k % 20 : 20 - k % 20) * 45 - 225 }
   let a = mode == "schwenk" ? 0 : sin(Double(k) / 6) * 0.006
   let t = CGAffineTransform(translationX: W/2 + x, y: H/2 + y).rotated(by: a).translatedBy(x: -W/2, y: -H/2)
   let light = c.transformed(by: t).applyingFilter("CIExposureAdjust", parameters: ["inputEV": Double.random(in: -0.08...0.08, using: &g)])
   let frame = ImageTools.context.createCGImage(light, from: CGRect(x: 0, y: 0, width: W, height: H))!
   let f = await CornerDetector.quick(frame); if f != nil { found += 1 }
   if case .found(let sure) = await live.update(f, in: CIImage(cgImage: frame)) {
    let sharpness = sure.flatMap { page in GrayBitmap(frame).flatMap { Sharpness.measure(page.quad, in: $0) } }
    if let sharpness, sharpness < Sharpness.liveLimit { blurred += 1 }
    new.update(sure, isBlurred: (sharpness ?? 1) < Sharpness.liveLimit) } else { new.wait(f) }
   if new.progress >= 1 { if first < 0 { first = k }; shots += 1; new.didCapture() }
   // In Echtzeit, zehn Bilder je Sekunde: Der genaue Blick läuft nebenher.
   let rest = 0.1 - Date().timeIntervalSince(begin); if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
  }
  print(n, first, found, before, shots - before, blurred) } } }
