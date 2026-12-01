import AppKit
import CoreGraphics

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Flip to top-left origin for easier reasoning.
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: a) }

// macOS icon grid: 824pt body centered, ~185 corner radius.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: c(0, 0, 0, 0.35))
ctx.addPath(bodyPath); ctx.setFillColor(c(40, 60, 160)); ctx.fillPath()
ctx.restoreGState()

// Background gradient
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [c(64, 140, 255), c(88, 70, 230)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
// soft highlight at top
let hl = CGGradient(colorsSpace: cs, colors: [c(255, 255, 255, 0.22), c(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(hl, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 520), options: [])
ctx.restoreGState()

// Magnifying glass
let lensCenter = CGPoint(x: 450, y: 440)
let lensR: CGFloat = 230
let ring: CGFloat = 56

// Handle (behind lens ring)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 16, color: c(20, 20, 80, 0.35))
ctx.setLineCap(.round)
ctx.setLineWidth(92)
ctx.setStrokeColor(c(255, 255, 255))
let a = CGFloat.pi / 4
let hs = CGPoint(x: lensCenter.x + cos(a) * (lensR + ring/2 - 10), y: lensCenter.y + sin(a) * (lensR + ring/2 - 10))
let he = CGPoint(x: lensCenter.x + cos(a) * (lensR + 250), y: lensCenter.y + sin(a) * (lensR + 250))
ctx.move(to: hs); ctx.addLine(to: he); ctx.strokePath()
ctx.restoreGState()

// Lens glass
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: lensCenter.x - lensR, y: lensCenter.y - lensR, width: lensR*2, height: lensR*2))
ctx.setFillColor(c(255, 255, 255, 0.16)); ctx.fillPath()
ctx.restoreGState()

// Lens ring
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 16, color: c(20, 20, 80, 0.35))
ctx.setLineWidth(ring)
ctx.setStrokeColor(c(255, 255, 255))
ctx.addEllipse(in: CGRect(x: lensCenter.x - lensR, y: lensCenter.y - lensR, width: lensR*2, height: lensR*2))
ctx.strokePath()
ctx.restoreGState()

// Accessibility figure inside the lens (custom drawn)
let fig = c(255, 255, 255)
ctx.setFillColor(fig); ctx.setStrokeColor(fig); ctx.setLineCap(.round); ctx.setLineJoin(.round)
let cx = lensCenter.x, cy = lensCenter.y
// head
let headR: CGFloat = 34
ctx.fillEllipse(in: CGRect(x: cx - headR, y: cy - 128 - headR, width: headR*2, height: headR*2))
// arms (wide horizontal bar)
ctx.setLineWidth(40)
ctx.move(to: CGPoint(x: cx - 130, y: cy - 56)); ctx.addLine(to: CGPoint(x: cx + 130, y: cy - 56)); ctx.strokePath()
// torso
ctx.setLineWidth(44)
ctx.move(to: CGPoint(x: cx, y: cy - 56)); ctx.addLine(to: CGPoint(x: cx, y: cy + 40)); ctx.strokePath()
// legs
ctx.setLineWidth(40)
ctx.move(to: CGPoint(x: cx, y: cy + 30)); ctx.addLine(to: CGPoint(x: cx - 62, y: cy + 140)); ctx.strokePath()
ctx.move(to: CGPoint(x: cx, y: cy + 30)); ctx.addLine(to: CGPoint(x: cx + 62, y: cy + 140)); ctx.strokePath()

// Small green check badge (bottom-left of lens) → "audit passed" hint
let bc = CGPoint(x: 700, y: 250), br: CGFloat = 92
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 14, color: c(0, 0, 0, 0.3))
ctx.setFillColor(c(52, 199, 89))
ctx.fillEllipse(in: CGRect(x: bc.x - br, y: bc.y - br, width: br*2, height: br*2))
ctx.restoreGState()
ctx.setStrokeColor(c(255, 255, 255)); ctx.setLineWidth(30)
ctx.move(to: CGPoint(x: bc.x - 42, y: bc.y + 2))
ctx.addLine(to: CGPoint(x: bc.x - 10, y: bc.y + 36))
ctx.addLine(to: CGPoint(x: bc.x + 46, y: bc.y - 34))
ctx.strokePath()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
