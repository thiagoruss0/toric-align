// Gera o ícone do ToricAlign (1024×1024) por código — regenerável e versionado.
// Uso: swift Tools/GenerateAppIcon.swift <saida.png>
// Conceito: íris estilizada + anel-transferidor + eixo alvo verde a 105°,
// o overlay cirúrgico do app transformado em marca.

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let center = CGPoint(x: 512, y: 512)

func deg(_ d: Double) -> Double { d * .pi / 180 }

/// Ponto na convenção TABO (0° à direita, anti-horário; CG tem y para cima,
/// então o desenho sai espelhado verticalmente — irrelevante por simetria).
func point(radius: Double, meridianDeg: Double) -> CGPoint {
    CGPoint(x: center.x + radius * cos(deg(meridianDeg)),
            y: center.y + radius * sin(deg(meridianDeg)))
}

guard let ctx = CGContext(data: nil, width: size, height: size,
                          bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("contexto")
}

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

// Fundo: azul-noite radial (campo cirúrgico).
let bgColors = [color(0.075, 0.11, 0.20), color(0.02, 0.035, 0.08)] as CFArray
let bgGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: bgColors, locations: [0, 1])!
ctx.drawRadialGradient(bgGrad,
                       startCenter: center, startRadius: 0,
                       endCenter: center, endRadius: 760, options: [])

// Anel do transferidor: ticks a cada 5°, maiores a cada 30°.
let tickInner = 396.0
ctx.setStrokeColor(color(1, 1, 1, 0.92))
ctx.setLineCap(.round)
for d in stride(from: 0, to: 360, by: 5) {
    let major = d % 30 == 0
    let len: Double = major ? 46 : 24
    ctx.setLineWidth(major ? 12 : 6)
    ctx.move(to: point(radius: tickInner, meridianDeg: Double(d)))
    ctx.addLine(to: point(radius: tickInner + len, meridianDeg: Double(d)))
    ctx.strokePath()
}
// Círculo fino do limbo.
ctx.setLineWidth(6)
ctx.setStrokeColor(color(1, 1, 1, 0.55))
ctx.strokeEllipse(in: CGRect(x: center.x - tickInner, y: center.y - tickInner,
                             width: tickInner * 2, height: tickInner * 2))

// Íris: gradiente teal com textura radial.
let irisR = 356.0
let irisColors = [color(0.16, 0.62, 0.66), color(0.05, 0.30, 0.42)] as CFArray
let irisGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: irisColors, locations: [0, 1])!
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: center.x - irisR, y: center.y - irisR,
                          width: irisR * 2, height: irisR * 2))
ctx.clip()
ctx.drawRadialGradient(irisGrad,
                       startCenter: center, startRadius: 60,
                       endCenter: center, endRadius: irisR, options: [])
// Estrias da íris.
for i in 0..<96 {
    let a = Double(i) * 3.75
    let dark = i % 3 == 0
    ctx.setStrokeColor(color(0, 0.1, 0.14, dark ? 0.35 : 0.16))
    ctx.setLineWidth(dark ? 7 : 4)
    ctx.move(to: point(radius: 170, meridianDeg: a))
    ctx.addLine(to: point(radius: irisR - 8, meridianDeg: a))
    ctx.strokePath()
}
ctx.restoreGState()

// Pupila + reflexo.
let pupilR = 150.0
ctx.setFillColor(color(0.01, 0.02, 0.04))
ctx.fillEllipse(in: CGRect(x: center.x - pupilR, y: center.y - pupilR,
                           width: pupilR * 2, height: pupilR * 2))
ctx.setFillColor(color(1, 1, 1, 0.85))
ctx.fillEllipse(in: CGRect(x: center.x - 62, y: center.y + 62, width: 52, height: 52))

// Eixo alvo verde a 105° com leve brilho.
let axisDeg = 105.0
let reach = 470.0
ctx.setLineCap(.round)
ctx.setStrokeColor(color(0.20, 0.95, 0.45, 0.35))
ctx.setLineWidth(44)
ctx.move(to: point(radius: reach, meridianDeg: axisDeg))
ctx.addLine(to: point(radius: reach, meridianDeg: axisDeg + 180))
ctx.strokePath()
ctx.setStrokeColor(color(0.22, 0.98, 0.50, 1))
ctx.setLineWidth(20)
ctx.move(to: point(radius: reach, meridianDeg: axisDeg))
ctx.addLine(to: point(radius: reach, meridianDeg: axisDeg + 180))
ctx.strokePath()

// Marcos de vasos (amarelos) perto do limbo.
ctx.setStrokeColor(color(1, 0.85, 0.20, 0.95))
ctx.setLineWidth(10)
for d in [15.0, 170.0, 298.0] {
    let p = point(radius: 378, meridianDeg: d)
    ctx.strokeEllipse(in: CGRect(x: p.x - 20, y: p.y - 20, width: 40, height: 40))
}

guard let image = ctx.makeImage() else { fatalError("imagem") }
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon1024.png"
let url = URL(fileURLWithPath: outPath) as CFURL
guard let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("destino")
}
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("OK: \(outPath)")
