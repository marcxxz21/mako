import AppKit
import SwiftUI

/// Mako blue over black water.
enum Skin {
    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let backLight = rgb(0x3F6BC4), back = rgb(0x2549A0), backDeep = rgb(0x14296A), sheen = rgb(0x5E93F2)
    static let deep = rgb(0x0B0E17), abyss = rgb(0x05070C), ink = rgb(0x080C18)
    static let onBack = Color.white, onBackSoft = rgb(0xD3DFFA)
    static let onDeep = rgb(0xEEF2FB), onDeepSoft = rgb(0x97A6C8), changed = rgb(0x8DB8FF)

    static let metal = LinearGradient(stops: [.init(color: backLight, location: 0), .init(color: back, location: 0.38), .init(color: backDeep, location: 1)],
                                      startPoint: .top, endPoint: .bottom)
}

extension Path {
    /// A dorsal fin standing on `base`, swimming right. `facing` runs 1...-1, so animating it turns the fin around.
    mutating func addFin(at base: CGPoint, width w: CGFloat, height h: CGFloat, facing: CGFloat = 1) {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: base.x + (x - 0.5) * w * facing, y: base.y - y * h) }
        move(to: p(1.16, -0.02))
        addCurve(to: p(0.86, 0.13), control1: p(1.04, 0.0), control2: p(0.94, 0.04))
        addCurve(to: p(0.36, 0.95), control1: p(0.68, 0.36), control2: p(0.56, 0.80))
        addCurve(to: p(0.24, 0.90), control1: p(0.29, 1.01), control2: p(0.23, 0.99))
        addCurve(to: p(0.17, 0.13), control1: p(0.27, 0.62), control2: p(0.24, 0.32))
        addCurve(to: p(-0.08, -0.02), control1: p(0.13, 0.03), control2: p(0.03, 0.0))
        closeSubpath()
    }
}

/// The popup's outline: a rounded body with the fin breaking its top edge.
struct FinnedBody: Shape {
    var finX: CGFloat
    var facing: CGFloat
    static let finHeight: CGFloat = 34

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(finX, facing) }
        set { finX = newValue.first; facing = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let body = Path(roundedRect: CGRect(x: r.minX, y: r.minY + Self.finHeight, width: r.width, height: r.height - Self.finHeight),
                        cornerRadius: 22, style: .continuous)
        var fin = Path()
        fin.addFin(at: CGPoint(x: r.minX + finX, y: r.minY + Self.finHeight + 1), width: 54, height: Self.finHeight, facing: facing)
        return body.union(fin)
    }
}

/// The waterline: blue shark above, black water below.
struct Water: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + 13))
        p.addCurve(to: CGPoint(x: r.minX + r.width * 0.46, y: r.minY + 8),
                   control1: CGPoint(x: r.minX + r.width * 0.16, y: r.minY + 1), control2: CGPoint(x: r.minX + r.width * 0.30, y: r.minY + 2))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY),
                   control1: CGPoint(x: r.minX + r.width * 0.64, y: r.minY + 15), control2: CGPoint(x: r.minX + r.width * 0.84, y: r.minY + 13))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// Five gill slits, as on the real animal. They ripple while Mako is thinking.
struct Gills: View {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(paused: !active || still)) { t in
            HStack(spacing: 5) {
                ForEach(0..<5, id: \.self) { i in
                    let wave = active && !still ? (sin(t.date.timeIntervalSinceReferenceDate * 11 - Double(i) * 0.9) + 1) / 2 : 0
                    Slit().stroke(Skin.onBack.opacity(active ? 0.45 + 0.55 * wave : 0.28), style: .init(lineWidth: 2, lineCap: .round))
                        .frame(width: 4, height: 20 - CGFloat(abs(i - 1)) * 1.8)
                        .scaleEffect(y: 1 + 0.18 * wave)
                }
            }
        }
        .accessibilityHidden(true)
    }

    struct Slit: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.minX - r.width * 0.6, y: r.midY))
            return p
        }
    }
}

/// App icon: a googly-eyed mako filling the whole tile. Drawn in a 100 x 100 box.
struct AppIcon: View {
    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }
    private func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path { Path(ellipseIn: .init(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }

    /// A shark tooth: broad base, slightly bowed sides, sharp tip.
    private func tooth(_ a: CGPoint, _ b: CGPoint, tip: CGPoint) -> Path {
        var p = Path(); p.move(to: a)
        p.addQuadCurve(to: tip, control: at(a.x * 0.62 + tip.x * 0.38 - (b.x - a.x) * 0.08, a.y * 0.42 + tip.y * 0.58))
        p.addQuadCurve(to: b, control: at(b.x * 0.62 + tip.x * 0.38 + (b.x - a.x) * 0.08, b.y * 0.42 + tip.y * 0.58))
        p.closeSubpath()
        return p
    }

    private func eye(_ g: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, look: CGSize, pupil: CGFloat) {
        g.drawLayer { l in
            l.addFilter(.shadow(color: Skin.ink.opacity(0.45), radius: 2.2, y: 1.6))
            l.fill(circle(x, y, r), with: .radialGradient(.init(colors: [.white, .white, Skin.rgb(0xCBD8F0)]), center: at(x - r * 0.2, y - r * 0.25), startRadius: 0, endRadius: r * 1.3))
        }
        let px = x + look.width, py = y + look.height
        g.fill(circle(px, py, pupil), with: .color(Skin.ink))
        g.fill(circle(px + pupil * 0.34, py - pupil * 0.38, pupil * 0.30), with: .color(.white))
        g.fill(circle(px - pupil * 0.36, py + pupil * 0.40, pupil * 0.15), with: .color(.white.opacity(0.85)))
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
        Canvas { g, size in
            g.scaleBy(x: size.width / 100, y: size.height / 100)
            g.fill(Path(CGRect(x: 0, y: 0, width: 100, height: 100)),
                   with: .linearGradient(.init(colors: [Skin.rgb(0x5B95F7), Skin.rgb(0x2E62D3), Skin.rgb(0x173A96)]), startPoint: at(40, 0), endPoint: at(56, 84)))

            // white muzzle, split from the blue by a sharp line like the real animal
            var muzzle = Path(); muzzle.move(to: at(-2, 66))
            muzzle.addCurve(to: at(50, 48.5), control1: at(12, 60), control2: at(28, 48.5))
            muzzle.addCurve(to: at(102, 66), control1: at(72, 48.5), control2: at(88, 60))
            muzzle.addLine(to: at(102, 102)); muzzle.addLine(to: at(-2, 102)); muzzle.closeSubpath()
            g.fill(muzzle, with: .linearGradient(.init(colors: [.white, Skin.rgb(0xC3D1EA)]), startPoint: at(50, 50), endPoint: at(50, 100)))

            for side in [CGFloat(-1), 1] {   // gills and nostrils
                for i in 0..<3 {
                    let x = 50 + side * (45.5 - CGFloat(i) * 4), y = 47 - CGFloat(i) * 0.6
                    var s = Path(); s.move(to: at(x, y)); s.addQuadCurve(to: at(x, y + 9.5 - CGFloat(i)), control: at(x - side * 3, y + 5))
                    g.stroke(s, with: .color(Skin.ink.opacity(0.8)), style: .init(lineWidth: 1.7, lineCap: .round))
                }
                g.fill(Path(ellipseIn: .init(x: 50 + side * 4.4 - 1.3, y: 52.2, width: 2.6, height: 1.8)), with: .color(Skin.ink.opacity(0.75)))
            }

            var mouth = Path(); mouth.move(to: at(10, 63))
            mouth.addCurve(to: at(90, 63), control1: at(30, 57.5), control2: at(70, 57.5))
            mouth.addCurve(to: at(50, 96), control1: at(92, 82), control2: at(74, 96))
            mouth.addCurve(to: at(10, 63), control1: at(26, 96), control2: at(8, 82))
            g.fill(mouth, with: .color(Skin.ink))
            g.drawLayer { l in
                l.clip(to: mouth)
                l.fill(Path(ellipseIn: .init(x: 25, y: 81, width: 50, height: 30)), with: .linearGradient(.init(colors: [Skin.rgb(0xFF8A73), Skin.rgb(0xE25548)]), startPoint: at(50, 81), endPoint: at(50, 97)))
                let white = GraphicsContext.Shading.linearGradient(.init(colors: [Skin.rgb(0xD7E1F2), .white]), startPoint: at(50, 58), endPoint: at(50, 70))
                let tops: [(CGFloat, CGFloat, CGFloat)] = [(11, 22.5, 11), (22.5, 35.5, 14.5), (35.5, 50, 12.5), (50, 64.5, 15), (64.5, 77.5, 12), (77.5, 89, 11.5)]
                for (a, b, h) in tops {
                    let mid = (a + b) / 2, gum = 63 - 4.2 * (1 - pow((mid - 50) / 40, 2))
                    l.fill(tooth(at(a, gum - 3), at(b, gum - 3), tip: at(mid + (50 - mid) * 0.05, gum + h)), with: white)
                }
                let bottoms: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(20, 31, 93, 78.5), (31, 41.5, 98, 84), (58.5, 69, 98, 83), (69, 80, 93, 79.5)]
                for (a, b, base, top) in bottoms { l.fill(tooth(at(a, base), at(b, base), tip: at((a + b) / 2, top)), with: .color(Skin.rgb(0xF4F7FD))) }
            }

            g.stroke(mouth, with: .color(Skin.ink), style: .init(lineWidth: 2, lineJoin: .round))   // keeps white teeth off the white muzzle

            eye(g, 31.5, 33, 13, look: .init(width: 3.4, height: 1.6), pupil: 6.4)
            eye(g, 65.5, 28.5, 17.5, look: .init(width: -3.6, height: 3.2), pupil: 9)
            var brows = Path()
            brows.move(to: at(19, 13.5)); brows.addQuadCurve(to: at(38, 17), control: at(29, 12.5))
            g.stroke(brows, with: .color(Skin.ink), style: .init(lineWidth: 4.2, lineCap: .round))
            brows = Path(); brows.move(to: at(57, 6.8)); brows.addQuadCurve(to: at(77, 8), control: at(68, 3.4))
            g.stroke(brows, with: .color(Skin.ink), style: .init(lineWidth: 4.2, lineCap: .round))
        }
        .clipShape(tile)
        .overlay(tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), Skin.ink.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 9))
        .frame(width: 824, height: 824).padding(100)
    }

    @MainActor static func write(to folder: String) throws {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let r = ImageRenderer(content: AppIcon()); r.scale = CGFloat(points * scale) / 1024
                let png = NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!
                try png.write(to: URL(fileURLWithPath: "\(folder)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
            }
        }
    }
}

/// Menu bar icon: a fin over the waterline. macOS tints it for light and dark bars.
enum MenuBarIcon {
    static func image() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            var fin = Path(); fin.addFin(at: .init(x: 10, y: 12.4), width: 13, height: 10.4)
            g.addPath(fin.cgPath); g.fillPath()
            var sea = Path(); sea.move(to: .init(x: 1.5, y: 15.4))
            sea.addCurve(to: .init(x: 10, y: 15.4), control1: .init(x: 4.5, y: 13.6), control2: .init(x: 7, y: 17.2))
            sea.addCurve(to: .init(x: 18.5, y: 15.4), control1: .init(x: 13, y: 13.6), control2: .init(x: 15.5, y: 17.2))
            g.setLineWidth(1.5); g.setLineCap(.round); g.addPath(sea.cgPath); g.strokePath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Mako"
        return image
    }
}
