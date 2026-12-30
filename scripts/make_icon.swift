import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_icon.swift <output.iconset>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func makeContinuousRoundedRect(_ rect: CGRect, radius: CGFloat) -> CGPath {
    // Smooth squircle-like rounded rect matching macOS HIG icon proportions.
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, alpha])!
}

func drawIcon(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    // Transparent canvas
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    let s = CGFloat(size) / 1024.0
    ctx.scaleBy(x: s, y: s)

    let cs = CGColorSpaceCreateDeviceRGB()

    // 1. macOS HIG 824x824 squircle centered in 1024x1024 with subtle drop shadow
    let iconRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = makeContinuousRoundedRect(iconRect, radius: 186)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 36,
        color: color(0x040814, alpha: 0.42)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(color(0x0B1224))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clipped squircle background with deep-navy to cyan-blue diagonal gradient
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x0B1224),
            color(0x173B7A),
            color(0x1496D8)
        ] as CFArray,
        locations: [0.0, 0.56, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 120, y: 120),
        end: CGPoint(x: 900, y: 920),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Subtle radial glow behind mouse center-top
    let glowGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x6EE7FF, alpha: 0.34),
            color(0x22A9E8, alpha: 0.12),
            color(0x0B1224, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.48, 1.0]
    )!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: 512, y: 585),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 560),
        endRadius: 360,
        options: [.drawsAfterEndLocation]
    )

    // Subtle sweeping translucent silk waves behind the mouse to evoke smooth glide
    func drawSilkWave(yBase: CGFloat, amp: CGFloat, alpha: CGFloat, lineWidth: CGFloat) {
        let wave = CGMutablePath()
        wave.move(to: CGPoint(x: 60, y: yBase))
        wave.addCurve(
            to: CGPoint(x: 512, y: yBase + amp),
            control1: CGPoint(x: 240, y: yBase - amp * 0.9),
            control2: CGPoint(x: 340, y: yBase + amp * 1.1)
        )
        wave.addCurve(
            to: CGPoint(x: 964, y: yBase - amp * 0.2),
            control1: CGPoint(x: 680, y: yBase + amp * 0.9),
            control2: CGPoint(x: 780, y: yBase - amp * 0.9)
        )
        ctx.saveGState()
        ctx.addPath(wave)
        ctx.setStrokeColor(color(0xA5F3FC, alpha: alpha))
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
    drawSilkWave(yBase: 410, amp: 52, alpha: 0.18, lineWidth: 16)
    drawSilkWave(yBase: 325, amp: 42, alpha: 0.11, lineWidth: 10)
    drawSilkWave(yBase: 610, amp: -36, alpha: 0.12, lineWidth: 12)

    // Delicate inner glass rim highlight
    ctx.saveGState()
    let rimRect = iconRect.insetBy(dx: 3, dy: 3)
    ctx.addPath(makeContinuousRoundedRect(rimRect, radius: 183))
    ctx.setStrokeColor(color(0xE0F2FE, alpha: 0.28))
    ctx.setLineWidth(6)
    ctx.strokePath()
    ctx.restoreGState()

    // 3. Minimalist Bluetooth mouse body centered inside the squircle
    let mouseRect = CGRect(x: 356, y: 262, width: 312, height: 500)
    let mousePath = makeContinuousRoundedRect(mouseRect, radius: 156)

    // Mouse drop shadow for crisp depth
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -20),
        blur: 42,
        color: color(0x030712, alpha: 0.50)
    )
    ctx.addPath(mousePath)
    ctx.setFillColor(color(0xF8FAFC))
    ctx.fillPath()
    ctx.restoreGState()

    // Mouse surface gradient (silver-white porcelain feel)
    ctx.saveGState()
    ctx.addPath(mousePath)
    ctx.clip()

    let mouseGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0xCBD5E1),
            color(0xEEF2F7),
            color(0xFFFFFF)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(
        mouseGrad,
        start: CGPoint(x: 512, y: mouseRect.minY),
        end: CGPoint(x: 512, y: mouseRect.maxY),
        options: []
    )

    // Side subtle sheen
    let sideGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x94A3B8, alpha: 0.20),
            color(0xFFFFFF, alpha: 0.0),
            color(0x94A3B8, alpha: 0.16)
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawLinearGradient(
        sideGrad,
        start: CGPoint(x: mouseRect.minX, y: 512),
        end: CGPoint(x: mouseRect.maxX, y: 512),
        options: []
    )

    // Subtle top button separation seam (left/right clicks)
    ctx.setStrokeColor(color(0x64748B, alpha: 0.22))
    ctx.setLineWidth(5)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 512, y: 762))
    ctx.addLine(to: CGPoint(x: 512, y: 536))
    ctx.strokePath()

    // Subtle inner highlight border on mouse
    ctx.addPath(makeContinuousRoundedRect(mouseRect.insetBy(dx: 2.5, dy: 2.5), radius: 153.5))
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.72))
    ctx.setLineWidth(5)
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Recessed scroll-wheel track + glowing cyan-white wheel pill
    let trackRect = CGRect(x: 486, y: 548, width: 52, height: 142)
    let trackPath = CGPath(roundedRect: trackRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.saveGState()
    ctx.addPath(trackPath)
    ctx.setFillColor(color(0x0F172A, alpha: 0.16))
    ctx.fillPath()
    ctx.restoreGState()

    let wheelRect = CGRect(x: 492, y: 562, width: 40, height: 114)
    let wheelPath = CGPath(roundedRect: wheelRect, cornerWidth: 20, cornerHeight: 20, transform: nil)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: 0),
        blur: 22,
        color: color(0x0EA5E9, alpha: 0.72)
    )
    ctx.addPath(wheelPath)
    ctx.setFillColor(color(0x0EA5E9))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(wheelPath)
    ctx.clip()
    let wheelGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x0284C7),
            color(0x22D3EE),
            color(0xE0F2FE)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        wheelGrad,
        start: CGPoint(x: 512, y: wheelRect.minY),
        end: CGPoint(x: 512, y: wheelRect.maxY),
        options: []
    )
    ctx.restoreGState()

    // 5. Graceful silk motion chevrons / arcs above & below the scroll wheel
    func drawMotionArc(centerY: CGFloat, radius: CGFloat, startDeg: CGFloat, endDeg: CGFloat, colorHex: UInt32, alpha: CGFloat, width: CGFloat) {
        let path = CGMutablePath()
        path.addArc(
            center: CGPoint(x: 512, y: centerY),
            radius: radius,
            startAngle: startDeg * .pi / 180.0,
            endAngle: endDeg * .pi / 180.0,
            clockwise: false
        )
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color(colorHex, alpha: alpha))
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Subtle fluid glide arcs inside lower body of mouse
    drawMotionArc(centerY: 510, radius: 118, startDeg: 222, endDeg: 318, colorHex: 0x0EA5E9, alpha: 0.42, width: 12)
    drawMotionArc(centerY: 468, radius: 118, startDeg: 234, endDeg: 306, colorHex: 0x38BDF8, alpha: 0.28, width: 9)

    // Delicate motion chevrons above and below the scroll wheel inside track
    func drawChevron(y: CGFloat, direction: CGFloat, alpha: CGFloat) {
        let p = CGMutablePath()
        let hw: CGFloat = 13
        let hh: CGFloat = 8 * direction
        p.move(to: CGPoint(x: 512 - hw, y: y - hh))
        p.addLine(to: CGPoint(x: 512, y: y + hh))
        p.addLine(to: CGPoint(x: 512 + hw, y: y - hh))
        ctx.saveGState()
        ctx.addPath(p)
        ctx.setStrokeColor(color(0x0284C7, alpha: alpha))
        ctx.setLineWidth(5)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }
    drawChevron(y: 706, direction: 1, alpha: 0.65)
    drawChevron(y: 526, direction: -1, alpha: 0.65)

    // Subtle outer bottom gloss curve on squircle
    ctx.restoreGState() // end squircle clip

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    let data = drawIcon(size: px)
    try data.write(to: outputDir.appendingPathComponent(name))
}
