import CoreText
import SwiftUI

/// Large hollow digits, drawn with one fine line, to stand behind a poster.
struct OutlineNumber: View {
    let number: Int
    let height: CGFloat

    private var path: Path { Self.path(number, height: height) }

    var body: some View {
        let p = path, box = p.boundingRect
        p.stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineJoin: .miter))      // empty inside
            .frame(width: box.width, height: box.height)
            .environment(\.layoutDirection, .leftToRight)      // drawn shapes are mirrored in a Hebrew screen
            .accessibilityHidden(true)
    }

    static func width(_ number: Int, height: CGFloat) -> CGFloat { path(number, height: height).boundingRect.width }

    /// The digits' own shapes, starting at zero, as tall as asked.
    private static func path(_ number: Int, height: CGFloat) -> Path {
        let font = UIFont.systemFont(ofSize: 200, weight: .heavy) as CTFont
        let whole = CGMutablePath()
        var x: CGFloat = 0
        for ch in String(number).utf16 {
            var c = ch, g = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, &c, &g, 1), let drawn = CTFontCreatePathForGlyph(font, g, nil) else { continue }
            // The font builds a digit from strokes that lie over each other. Joined into one shape,
            // only the outer line is left and nothing crosses inside.
            let one = drawn.normalized(using: .winding)
            let b = one.boundingBoxOfPath
            // Upside down in CoreText; side by side with a small gap, so that the lines never cross.
            whole.addPath(one, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x - b.minX, ty: 0))
            x += b.width + 10
        }
        let b = whole.boundingBoxOfPath
        guard b.height > 0 else { return Path() }
        let k = height / b.height
        return Path(whole).applying(CGAffineTransform(translationX: -b.minX, y: -b.minY).concatenating(CGAffineTransform(scaleX: k, y: k)))
    }
}
