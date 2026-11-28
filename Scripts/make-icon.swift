// Dessine l'icône de MediaVault (1024 px) : une flèche qui tombe dans un bac,
// sur un carré arrondi en dégradé. Usage : swift Scripts/make-icon.swift sortie.png
import AppKit

let size: CGFloat = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// Fond : grille macOS (824 px, coins 185 px), ombre douce.
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
ctx.saveGState()
let shadow = NSShadow()
shadow.shadowColor = color(0x000000, 0.35)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
color(0x6A3CF0).setFill()
shape.fill()
ctx.restoreGState()

ctx.saveGState()
shape.addClip()
NSGradient(colors: [color(0x8B6BFF), color(0x6A3CF0), color(0xE8457E)],
           atLocations: [0, 0.48, 1], colorSpace: .sRGB)!
    .draw(in: tile, angle: -55)
// Reflet en haut, très léger.
NSGradient(colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)])!
    .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
ctx.restoreGState()

// Bac : un U tracé d'un seul trait, extrémités arrondies.
let white = color(0xFFFFFF)
let thickness: CGFloat = 80
let trayLeft: CGFloat = 282, trayRight: CGFloat = 742, trayTop: CGFloat = 440, trayBottom: CGFloat = 288
let tray = NSBezierPath()
tray.move(to: NSPoint(x: trayLeft, y: trayTop))
tray.line(to: NSPoint(x: trayLeft, y: trayBottom + 40))
tray.appendArc(from: NSPoint(x: trayLeft, y: trayBottom), to: NSPoint(x: trayLeft + 40, y: trayBottom), radius: 40)
tray.line(to: NSPoint(x: trayRight - 40, y: trayBottom))
tray.appendArc(from: NSPoint(x: trayRight, y: trayBottom), to: NSPoint(x: trayRight, y: trayBottom + 40), radius: 40)
tray.line(to: NSPoint(x: trayRight, y: trayTop))
tray.lineWidth = thickness
tray.lineCapStyle = .round
tray.lineJoinStyle = .round
white.setStroke()
tray.stroke()

// Flèche : tige arrondie + pointe aux coins adoucis, au-dessus de l'ouverture du bac.
let shaftWidth: CGFloat = 92
let shaft = NSBezierPath(roundedRect: NSRect(x: (size - shaftWidth) / 2, y: 560, width: shaftWidth, height: 250),
                         xRadius: shaftWidth / 2, yRadius: shaftWidth / 2)
white.setFill()
shaft.fill()
let head = NSBezierPath()
head.move(to: NSPoint(x: size / 2, y: 418))
head.line(to: NSPoint(x: size / 2 - 150, y: 584))
head.line(to: NSPoint(x: size / 2 + 150, y: 584))
head.close()
head.lineJoinStyle = .round
head.lineWidth = 44
white.setStroke()
head.stroke()
head.fill()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
print(output)
