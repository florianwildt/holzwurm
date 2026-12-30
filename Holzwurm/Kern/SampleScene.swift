import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

/// Erfundener Beleg: Vorschau für die Komprimierung und Ersatz für die Kamera im Simulator.
enum SampleScene {
    static func page(foldedCorner: CGFloat = 0) -> CGImage {
        let width = 1240, height = 1754
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.96, green: 0.95, blue: 0.93, alpha: 1))
        let fold = foldedCorner * CGFloat(width)
        context.addLines(between: [.zero, CGPoint(x: width, y: 0), CGPoint(x: CGFloat(width), y: CGFloat(height) - fold), CGPoint(x: CGFloat(width) - fold, y: CGFloat(height)), CGPoint(x: 0, y: height)])
        context.fillPath()
        func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, font: String = "Helvetica", right: Bool = false, blue: Bool = false) {
            let color = blue ? CGColor(srgbRed: 0.1, green: 0.2, blue: 0.6, alpha: 1) : CGColor(gray: 0.08, alpha: 1)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
            context.textPosition = CGPoint(x: right ? x - CTLineGetTypographicBounds(line, nil, nil, nil) : x, y: CGFloat(height) - y)
            CTLineDraw(line, context)
        }
        text("Musterfirma GmbH", 110, 170, 58, font: "Helvetica-Bold")
        text("Beispielweg 12 · 12345 Musterstadt", 110, 212, 25)
        text("Beispielkunde", 110, 380, 31); text("Musterstraße 1", 110, 422, 31); text("12345 Musterstadt", 110, 464, 31)
        text("Rechnung", 110, 640, 66, font: "Helvetica-Bold"); text("Datum: 29.12.2026", 1130, 640, 32, right: true)
        text("Rechnungsnummer 2026-0417", 110, 700, 31)
        for (index, item) in [("Versandkartons, 50 Stück", "64,00 €"), ("Packpapier, 3 Rollen", "28,50 €"), ("Etiketten, 1.000 Stück", "19,90 €"), ("Umsatzsteuer 19 %", "21,36 €")].enumerated() {
            text(item.0, 110, 800 + CGFloat(index) * 62, 32); text(item.1, 1130, 800 + CGFloat(index) * 62, 32, right: true)
        }
        text("Gesamtbetrag", 110, 1090, 42, font: "Helvetica-Bold"); text("133,76 €", 1130, 1090, 42, font: "Helvetica-Bold", right: true)
        text("bezahlt am 29.12.", 130, 1420, 62, font: "BradleyHandITCTT-Bold", blue: true)
        text("Musterfirma GmbH · USt-IdNr. DE123456789 · www.musterfirma.example", 110, 1660, 23)
        return context.makeImage()!
    }

    /// Schräg fotografierter Beleg auf einem Holztisch, 3024 x 4032 Pixel. `corners` sind die wahren Ecken.
    static func photo(corners: Quad = Quad(corners: [CGPoint(x: 0.17, y: 0.2), CGPoint(x: 0.79, y: 0.17), CGPoint(x: 0.88, y: 0.83), CGPoint(x: 0.13, y: 0.86)]),
                      foldedCorner: CGFloat = 0, quarterTurns: Int = 0) -> CGImage {
        let size = CGSize(width: 3024, height: 4032), frame = CGRect(origin: .zero, size: size)
        let noise = CIFilter.randomGenerator().outputImage!.transformed(by: CGAffineTransform(scaleX: 40, y: 3))
            .applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 0.1, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0.07, y: 0, z: 0, w: 0),
                                                          "inputBVector": CIVector(x: 0.05, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0.3, y: 0.2, z: 0.14, w: 1)])
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: (1 - p.y) * size.height) }
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = CIImage(cgImage: ImageTools.rotated(page(foldedCorner: foldedCorner), quarterTurns: quarterTurns))
        filter.topLeft = point(corners.corners[0]); filter.topRight = point(corners.corners[1])
        filter.bottomRight = point(corners.corners[2]); filter.bottomLeft = point(corners.corners[3])
        // Lichtabfall wie bei einer Lampe von links oben.
        let light = CIFilter.linearGradient()
        light.point0 = CGPoint(x: 0, y: size.height); light.point1 = CGPoint(x: size.width, y: 0)
        light.color0 = CIColor(red: 1, green: 0.98, blue: 0.94); light.color1 = CIColor(red: 0.72, green: 0.7, blue: 0.68)
        let scene = filter.outputImage!.composited(over: noise).cropped(to: frame)
        let lit = light.outputImage!.cropped(to: frame).applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": scene])
        return ImageTools.context.createCGImage(lit, from: frame)!
    }
}
