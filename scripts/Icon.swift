import Foundation
import CoreGraphics
import ImageIO

// Ícone vetorial do Sky Voice. Renderização somente em memória, sem interface gráfica.
@main
enum Icon {
    static func main() throws {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        for points in [16, 32, 128, 256, 512] {
            for density in [1, 2] {
                let suffix = density == 1 ? "" : "@2x"
                let name = "icon_\(points)x\(points)\(suffix).png"
                let url = destination.appendingPathComponent(name)
                let image = render(size: points * density)
                let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(output, image, nil)
                guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
            }
        }
    }

    static func render(size: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                          bytesPerRow: size * 4, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(size) / 1024
        c.scaleBy(x: scale, y: scale)
        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: space, components: [red, green, blue, alpha])!
        }
        func fill(_ path: CGPath, _ color: CGColor) {
            c.setFillColor(color)
            c.addPath(path)
            c.fillPath()
        }
        let tile = CGPath(roundedRect: CGRect(x: 98, y: 98, width: 828, height: 828),
                          cornerWidth: 187, cornerHeight: 187, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 24 * scale,
                    color: color(0.02, 0.08, 0.18, 0.28))
        fill(tile, color(0.14, 0.28, 0.89))
        c.restoreGState()

        c.saveGState()
        c.addPath(tile)
        c.clip()
        let gradient = CGGradient(colorsSpace: space, colors: [
            color(0.06, 0.78, 0.83), color(0.08, 0.46, 0.96), color(0.28, 0.18, 0.78)
        ] as CFArray, locations: [0, 0.54, 1])!
        c.drawLinearGradient(gradient, start: CGPoint(x: 315, y: 925), end: CGPoint(x: 709, y: 97),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()

        let paper = CGPath(roundedRect: CGRect(x: 258, y: 211, width: 508, height: 602),
                           cornerWidth: 82, cornerHeight: 82, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 27 * scale,
                    color: color(0.02, 0.11, 0.42, 0.4))
        fill(paper, color(0.98, 0.995, 1))
        c.restoreGState()
        c.setLineCap(.round)
        c.setLineWidth(size <= 32 ? 50 : 38)
        c.setStrokeColor(color(0.31, 0.46, 0.69))
        c.move(to: CGPoint(x: 352, y: 701))
        c.addLine(to: CGPoint(x: 672, y: 701))
        c.move(to: CGPoint(x: 352, y: 613))
        c.addLine(to: CGPoint(x: 561, y: 613))
        c.strokePath()
        let levels: [CGFloat] = [52, 176, 95, 224, 100, 151, 49]
        for (i, level) in levels.enumerated() {
            if size == 16 && (i == 0 || i == 6) { continue }
            let x = 512 + CGFloat(i - 3) * (size == 16 ? 80 : 57)
            c.setLineWidth(size <= 32 ? (size == 16 ? 51 : 40) : 37)
            c.setStrokeColor(color(0.1, 0.34 + CGFloat(i) * 0.055, 0.90))
            c.move(to: CGPoint(x: x, y: 407 - level / 2))
            c.addLine(to: CGPoint(x: x, y: 407 + level / 2))
            c.strokePath()
        }
        return c.makeImage()!
    }
}
