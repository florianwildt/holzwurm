import CoreGraphics
import CoreImage
import Foundation
/// Spielt den Ablauf „Blatt, dasselbe Blatt aus anderem Winkel, nächstes Blatt“ in Echtzeit durch, mit der Logik der Kamera.
/// Aufruf über doppelt.sh. Ausgabe je Folge: Fotonummer, Schalter, Aufnahmen in jedem der drei Abschnitte.
struct G: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) } }

actor Camera {
  var shutter = AutoShutter(), check = SheetCheck(), pages: Set<UUID> = [], shots = 0
  let sheets = SheetMemory(), isOn: Bool
  init(isOn: Bool) { self.isOn = isOn }
  func frame(_ picture: CGImage, _ quick: CornerDetector.Finding?, _ result: LiveOutline.Result, _ time: Double) async {
    var found: CornerDetector.Finding?
    if case .found(let sure) = result { found = sure; shutter.update(sure) } else { shutter.wait(quick) }
    if isOn, let found, check.wantsRead(at: time, progress: shutter.progress, isHeld: shutter.isHeld) { Task { await self.read(picture, found.quad) } }
    guard shutter.progress >= 1, !isOn || check.allowsCapture(at: time) else { return }
    let id = UUID(), print = check.print
    pages.insert(id); shots += 1
    shutter.didCapture(); check.didCapture()
    await sheets.setPages(pages)
    if let print { await sheets.learn(print, for: id) }
  }
  func read(_ picture: CGImage, _ quad: Quad) async {
    let print = await SheetPrint.read(picture, quad)
    let verdict = if let print { await sheets.verdict(on: print) } else { SheetPrint.Verdict.unclear }
    switch check.didRead(print, verdict) { case .hold: shutter.hold(); case .release: shutter.release(); case nil: break }
  }
}

@main struct M { static func main() async {
  let folder = CommandLine.arguments[1], isOn = CommandLine.arguments[2] == "an", part = Int(CommandLine.arguments[3])!, parts = Int(CommandLine.arguments[4])!
  let sheet = CommandLine.arguments[5].split(separator: ",").map { Int($0)! }
  // Folgen: ein Foto, das nächste Foto desselben Blatts und das erste eines anderen.
  let starts = (1..<sheet.count).filter { sheet[$0 - 1] == sheet[$0] }, limit = Int(CommandLine.arguments[6])!, chosen = starts.enumerated().filter { $0.offset % max(starts.count / limit, 1) == 0 }.map(\.element)
  for (k, n) in chosen.enumerated() where k % parts == part {
    let other = (n..<sheet.count).first { sheet[$0] != sheet[n] } ?? 0, camera = Camera(isOn: isOn), live = LiveOutline()
    var counts: [Int] = [], g = G(s: UInt64(n) &* 77), x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, before = 0
    for photo in [n, n + 1, other + 1] {
      let img = ImageTools.scaled(ImageTools.load(URL(fileURLWithPath: "\(folder)/\(photo).heic"))!, maxDimension: 1440), w = CGFloat(img.width), h = CGFloat(img.height), c = CIImage(cgImage: img).clampedToExtent()
      for k in 0..<45 { let begin = Date()
        vx = vx * 0.7 + Double.random(in: -1...1, using: &g) * 2.2; vy = vy * 0.7 + Double.random(in: -1...1, using: &g) * 2.2; x += vx - x * 0.08; y += vy - y * 0.08
        let t = CGAffineTransform(translationX: w / 2 + x, y: h / 2 + y).rotated(by: sin(Double(k) / 6) * 0.006).translatedBy(x: -w / 2, y: -h / 2)
        let frame = ImageTools.context.createCGImage(c.transformed(by: t), from: CGRect(x: 0, y: 0, width: w, height: h))!
        let quick = await CornerDetector.quick(frame), result = await live.update(quick, in: CIImage(cgImage: frame))
        await camera.frame(frame, quick, result, Date().timeIntervalSinceReferenceDate)
        let rest = 0.1 - Date().timeIntervalSince(begin); if rest > 0 { try? await Task.sleep(for: .seconds(rest)) } }
      let now = await camera.shots; counts.append(now - before); before = now
    }
    print(n, isOn ? "an" : "aus", counts[0], counts[1], counts[2])
  } } }
