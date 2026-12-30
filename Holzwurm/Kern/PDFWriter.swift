import CoreGraphics
import CoreText
import Foundation

/// Eine fertige Seite: komprimiertes Bild und der darauf erkannte Text.
struct FinishedPage: Sendable {
    var jpeg: Data
    var pixelWidth: Int
    var pixelHeight: Int
    var lines: [TextLine]
}

enum PDFWriter {
    /// Daran erkennt die App beim Bearbeiten ihre eigenen Seiten.
    static let creator = "Holzwurm"

    /// Schreibt die Seiten mit unsichtbarem, durchsuchbarem Text. Die JPEG-Daten werden unverändert übernommen.
    static func pdf(_ pages: [FinishedPage], title: String) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, [kCGPDFContextTitle: title, kCGPDFContextCreator: creator] as CFDictionary) else { return nil }
        for page in pages {
            guard let provider = CGDataProvider(data: page.jpeg as CFData),
                  let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
            // Lange Kante wie A4, damit Ausdrucke stimmen.
            let scale = 841.89 / CGFloat(max(page.pixelWidth, page.pixelHeight))
            var box = CGRect(x: 0, y: 0, width: CGFloat(page.pixelWidth) * scale, height: CGFloat(page.pixelHeight) * scale)
            context.beginPDFPage([kCGPDFContextMediaBox: Data(bytes: &box, count: MemoryLayout<CGRect>.size)] as CFDictionary)
            context.draw(image, in: box)
            context.setTextDrawingMode(.invisible)
            for line in page.lines { draw(line, in: box, context) }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private static func draw(_ line: TextLine, in page: CGRect, _ context: CGContext) {
        let target = CGRect(x: line.box.minX * page.width, y: (1 - line.box.maxY) * page.height, width: line.box.width * page.width, height: line.box.height * page.height)
        guard target.width > 1, target.height > 1 else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, target.height, nil)
        let text = CTLineCreateWithAttributedString(NSAttributedString(string: line.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        let width = CTLineGetTypographicBounds(text, nil, nil, nil)
        guard width > 0 else { return }
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: target.minX, y: target.minY + target.height * 0.24)
        context.scaleBy(x: target.width / width, y: 1)
        context.textPosition = .zero
        CTLineDraw(text, context)
        context.restoreGState()
    }
}
