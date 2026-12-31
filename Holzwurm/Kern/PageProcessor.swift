import CoreGraphics
import Foundation

/// Alles, was das Aussehen einer Seite bestimmt.
struct PageRecipe: Codable, Equatable, Sendable {
    var quad = Quad.full
    var turns = 0
    var color = PageColor.color
    /// Umgeknickte Ecken füllen.
    var fillsCorners = true
    /// Bereits aufbereitete Seiten aus gespeicherten PDFs werden nicht noch einmal aufgehellt.
    var isFinished = false

    var leavesPageUnchanged: Bool { isFinished && quad == .full && turns == 0 && color == .color }
}

enum PageProcessor {
    static func render(_ original: CGImage, _ recipe: PageRecipe) -> CGImage {
        var page = ImageTools.cropped(original, to: recipe.quad)
        if recipe.fillsCorners, recipe.quad != .full { page = CornerFill.filled(page) }
        if !recipe.isFinished {
            page = PageLight.evened(page)
            if recipe.quad != .full { page = PageEdge.cleaned(page) }
            page = ImageTools.enhanced(page, color: recipe.color)
        } else if recipe.color == .blackWhite { page = ImageTools.grayscale(page) }
        return ImageTools.rotated(page, quarterTurns: recipe.turns)
    }

    static func finish(_ page: CGImage, color: PageColor, compression: Compression, lines: [TextLine]) -> FinishedPage? {
        let scaled = ImageTools.scaled(page, maxDimension: compression.maxDimension)
        let final = color == .blackWhite ? ImageTools.grayscale(scaled) : scaled
        guard let jpeg = ImageTools.jpeg(final, quality: compression.quality) else { return nil }
        return FinishedPage(jpeg: jpeg, pixelWidth: final.width, pixelHeight: final.height, lines: lines)
    }
}
