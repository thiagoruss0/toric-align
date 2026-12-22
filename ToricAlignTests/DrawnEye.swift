import CoreGraphics
import Foundation
import XCTest
@testable import ToricAlign

/// Olho colorido DESENHADO para os testes do rastreio pelos vasos: esclera com
/// vasos, limbo com a passagem suave que tem num olho de verdade, íris, pupila
/// do tamanho que se quiser e pálpebras.
///
/// `person` troca a pessoa (outros vasos); o resto muda as condições da
/// imagem. Prova que a conta acha o que foi desenhado; não prova o
/// comportamento num olho de verdade, sob o microscópio.
struct DrawnEye {
    var width = 480
    var height = 360
    var centerX = 240.0
    var centerY = 180.0
    var limbusRadius = 86.0
    /// Raio da pupila ÷ raio do limbo. Dilatada fica entre 0,6 e 0,8.
    var pupilShare = 0.38
    /// Largura da passagem íris→esclera, em fração do raio.
    var limbusSoftness = 0.06
    /// Claridade da íris, 0–1 (0,3 é castanho escuro; 0,55 é clara).
    var irisTone = 0.3
    /// Quanto o olho girou, em graus, anti-horário positivo.
    var torsionDeg = 0.0
    var person: UInt64 = 1
    /// 1 = vasos nítidos; 0 = sem vasos (contraídos ou encobertos).
    var vesselStrength = 1.0
    /// Quanto do limbo cada pálpebra cobre, em fração do raio. Nil = aberto.
    var lidOverlap: Double?
    /// Ganho da câmera; acima de 1 estoura as áreas claras.
    var exposure = 1.0
    /// Ruído da câmera, em tons de 0 a 255.
    var noise = 0.0
    var noiseSeed: UInt64 = 7

    /// Quanto a esclera aparece em volta do limbo, em raios.
    private static let scleraReach = 1.6
    private static let vesselCount = 16

    var limbusCircle: VesselRegistration.LimbusCircle {
        .init(center: CGPoint(x: centerX, y: centerY), radius: limbusRadius)
    }

    func with(_ change: (inout DrawnEye) -> Void) -> DrawnEye {
        var copy = self
        change(&copy)
        return copy
    }

    func image() throws -> CGImage {
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        try draw(into: &buffer)
        applyCamera(to: &buffer)
        return try XCTUnwrap(Self.cgImage(from: &buffer, width: width, height: height))
    }

    // MARK: desenho

    private func draw(into buffer: inout [UInt8]) throws {
        let context = try XCTUnwrap(Self.context(for: &buffer, width: width, height: height))
        // Origem no alto à esquerda, y para baixo, como nas coordenadas do app.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        fillDisc(context, radius: limbusRadius * Self.scleraReach, color: Self.sclera)
        drawVessels(context)
        drawIris(context)
        fillDisc(context, radius: limbusRadius * pupilShare, color: (0.03, 0.02, 0.02))
        drawLids(context)
    }

    private static let sclera = (0.93, 0.88, 0.85)

    private var iris: (Double, Double, Double) {
        (irisTone * 1.15, irisTone * 0.85, irisTone * 0.5)
    }

    private func fillDisc(_ context: CGContext, radius: Double,
                          color: (Double, Double, Double)) {
        context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
        context.fillEllipse(in: CGRect(x: centerX - radius, y: centerY - radius,
                                       width: 2 * radius, height: 2 * radius))
    }

    /// Discos de fora para dentro, cada um um pouco mais perto da cor da íris.
    private func drawIris(_ context: CGContext) {
        let steps = 24
        for step in 0...steps {
            let share = Double(step) / Double(steps)
            let radius = limbusRadius * (1 + limbusSoftness / 2 - limbusSoftness * share)
            let color = (Self.sclera.0 + (iris.0 - Self.sclera.0) * share,
                         Self.sclera.1 + (iris.1 - Self.sclera.1) * share,
                         Self.sclera.2 + (iris.2 - Self.sclera.2) * share)
            // O primeiro disco é da cor da esclera e apaga a ponta dos vasos.
            fillDisc(context, radius: radius, color: color)
        }
    }

    /// Vasos que saem de perto do limbo e serpenteiam para fora.
    private func drawVessels(_ context: CGContext) {
        guard vesselStrength > 0 else { return }
        var random = SeededRandom(state: person &* 7919 &+ 17)
        context.setLineCap(.round)
        for _ in 0..<Self.vesselCount {
            var angle = random.next() * 360
            var reach = 1.03 + random.next() * 0.12
            let end = 1.3 + random.next() * 0.28
            context.setLineWidth(1.2 + random.next() * 1.6)
            context.setStrokeColor(red: 0.75, green: 0.13, blue: 0.12, alpha: vesselStrength)
            context.move(to: point(angleDeg: angle, reach: reach))
            while reach < end {
                reach += 0.04 + random.next() * 0.04
                angle += (random.next() - 0.5) * 9
                context.addLine(to: point(angleDeg: angle, reach: reach))
            }
            context.strokePath()
        }
    }

    private func point(angleDeg: Double, reach: Double) -> CGPoint {
        let radians = (angleDeg + torsionDeg) * .pi / 180
        return CGPoint(x: centerX + limbusRadius * reach * cos(radians),
                       y: centerY - limbusRadius * reach * sin(radians))
    }

    /// Pálpebras em amêndoa: um arco em cima e outro embaixo, sem girar com o
    /// olho, com a margem mais escura e avermelhada.
    private func drawLids(_ context: CGContext) {
        guard let lidOverlap else { return }
        let half = limbusRadius * Self.scleraReach
        let opening = limbusRadius * (1 - lidOverlap)
        for side in [-1.0, 1.0] {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: centerX - half, y: centerY))
            path.addQuadCurve(to: CGPoint(x: centerX + half, y: centerY),
                              control: CGPoint(x: centerX, y: centerY + side * opening * 2))
            let margin = path.mutableCopy()
            path.addLine(to: CGPoint(x: centerX + half, y: centerY + side * half * 1.2))
            path.addLine(to: CGPoint(x: centerX - half, y: centerY + side * half * 1.2))
            path.closeSubpath()
            context.addPath(path)
            context.setFillColor(red: 0.79, green: 0.61, blue: 0.5, alpha: 1)
            context.fillPath()
            if let margin {
                context.addPath(margin)
                context.setStrokeColor(red: 0.65, green: 0.42, blue: 0.36, alpha: 1)
                context.setLineWidth(3)
                context.strokePath()
            }
        }
    }

    // MARK: câmera

    private func applyCamera(to buffer: inout [UInt8]) {
        guard exposure != 1 || noise > 0 else { return }
        var random = SeededRandom(state: noiseSeed)
        buffer.withUnsafeMutableBufferPointer { pixels in
            for index in pixels.indices where index % 4 != 3 {
                let grain = noise > 0 ? random.gaussian() * noise : 0
                let value = Double(pixels[index]) * exposure + grain
                pixels[index] = UInt8(max(0, min(255, value)))
            }
        }
    }

    private static func context(for buffer: inout [UInt8], width: Int, height: Int) -> CGContext? {
        CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func cgImage(from buffer: inout [UInt8], width: Int, height: Int) -> CGImage? {
        context(for: &buffer, width: width, height: height)?.makeImage()
    }
}

/// Sorteio com semente: o mesmo olho e o mesmo ruído em toda execução.
struct SeededRandom {
    var state: UInt64

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(UInt64(1) << 53)
    }

    mutating func gaussian() -> Double {
        let first = max(next(), 1e-12)
        let second = next()
        return (-2 * log(first)).squareRoot() * cos(2 * .pi * second)
    }
}
