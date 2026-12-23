import CoreGraphics
import XCTest
@testable import ToricAlign

/// Um `DrawnEye` visto por uma câmera que não está de frente para ele: o limbo
/// vira uma elipse, e o lado mais perto fica maior.
struct TiltedEye {
    var eye = DrawnEye()
    /// Quantos graus o olho está inclinado, e para que lado da imagem fica a
    /// parte mais longe da câmera (graus, anti-horário).
    var tiltDeg = 0.0
    var towardDeg = 0.0
    /// Raio do limbo ÷ distância da câmera. Perto de 0,24 no iPhone de perto; quase
    /// zero atrás de um microscópio.
    var perspective = 0.24
    /// Os vasos ficam numa esfera, como no olho, e não num plano, como na tela.
    var isCurved = false
    /// Ruído da câmera, em tons de 0 a 255.
    var noise = 0.0

    /// Raio do globo ÷ raio do limbo: 12 mm para 6 mm.
    private static let globeRadius = 2.0
    /// O olho é desenhado neste tamanho a mais e reduzido ao ser visto.
    private static let detail = 2.0

    private var tilt: (x: Double, y: Double) {
        let size = sin(tiltDeg * .pi / 180), toward = towardDeg * .pi / 180
        return (size * cos(toward), size * sin(toward))
    }

    /// Para onde aponta, na imagem, a linha que no olho de frente está em `deg`.
    func seenAngle(_ deg: Double) -> Double {
        let angle = deg * .pi / 180, tilt = tilt
        let away = (cos(angle) * tilt.x + sin(angle) * tilt.y) / (1 + cos(tiltDeg * .pi / 180))
        return atan2(sin(angle) - away * tilt.y, cos(angle) - away * tilt.x) * 180 / .pi
    }

    func image() throws -> CGImage {
        let scale = Self.detail
        let front = eye.with {
            $0.width = Int(Double(eye.width) * scale); $0.height = Int(Double(eye.height) * scale)
            $0.centerX = eye.centerX * scale; $0.centerY = eye.centerY * scale
            $0.limbusRadius = eye.limbusRadius * scale
            $0.noise = 0
        }
        let source = try Bitmap(try front.image())
        var seen = Bitmap(width: eye.width, height: eye.height)
        var random = SeededRandom(state: eye.noiseSeed)
        for row in 0..<seen.height {
            for column in 0..<seen.width {
                let right = (Double(column) + 0.5 - eye.centerX) / eye.limbusRadius
                let up = (eye.centerY - Double(row) - 0.5) / eye.limbusRadius
                let point = pointOnEye(seenAt: (right, up))
                let color = point.map {
                    source.color(x: front.centerX + $0.x * front.limbusRadius - 0.5,
                                 y: front.centerY - $0.y * front.limbusRadius - 0.5)
                } ?? [255, 255, 255]
                seen.set(color.map { $0 + (noise > 0 ? random.gaussian() * noise : 0) },
                         column: column, row: row)
            }
        }
        return try XCTUnwrap(seen.image)
    }

    /// Onde, no olho visto de frente, está o que a câmera vê num ponto. Unidade: o
    /// raio do limbo, com o centro dele na origem e y para cima.
    private func pointOnEye(seenAt seen: (Double, Double)) -> (x: Double, y: Double)? {
        let tilt = tilt, upright = cos(tiltDeg * .pi / 180)
        let vx = tilt.x / (1 + upright) + perspective * seen.0
        let vy = tilt.y / (1 + upright) + perspective * seen.1
        let depth = (seen.0 * tilt.x + seen.1 * tilt.y) / (1 - (vx * tilt.x + vy * tilt.y))
        let flat = (x: seen.0 + depth * vx, y: seen.1 + depth * vy)
        guard isCurved, hypot(flat.x, flat.y) > 1 else { return flat }

        // Além do limbo o raio de visão encontra o globo, atrás do plano do limbo.
        let toCenter = (Self.globeRadius * Self.globeRadius - 1).squareRoot()
        let start = (seen.0 + toCenter * tilt.x, seen.1 + toCenter * tilt.y, -toCenter * upright)
        let along = (perspective * seen.0, perspective * seen.1, 1.0)
        let a = along.0 * along.0 + along.1 * along.1 + 1
        let b = 2 * (start.0 * along.0 + start.1 * along.1 + start.2)
        let c = start.0 * start.0 + start.1 * start.1 + start.2 * start.2 - Self.globeRadius * Self.globeRadius
        let inside = b * b - 4 * a * c
        guard inside > 0 else { return nil }
        let reach = (-b - inside.squareRoot()) / (2 * a)
        let x = seen.0 * (1 + perspective * reach), y = seen.1 * (1 + perspective * reach)
        let behind = -tilt.x * x - tilt.y * y + upright * reach
        let share = (x * tilt.x + y * tilt.y) / (1 + upright)
        let nearer = 1 + perspective * behind
        return ((x - share * tilt.x + reach * tilt.x) / nearer, (y - share * tilt.y + reach * tilt.y) / nearer)
    }
}

/// Pixels RGBA de uma imagem, para ler e escrever um a um.
private struct Bitmap {
    let width: Int
    let height: Int
    private var bytes: [UInt8]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        bytes = [UInt8](repeating: 255, count: width * height * 4)
    }

    init(_ image: CGImage) throws {
        self.init(width: image.width, height: image.height)
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(Self.context(raw.baseAddress, width: image.width, height: image.height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    var image: CGImage? {
        var copy = bytes
        return copy.withUnsafeMutableBytes {
            Self.context($0.baseAddress, width: width, height: height)?.makeImage()
        }
    }

    /// Cor num ponto entre pixels. Fora da imagem é preto.
    func color(x: Double, y: Double) -> [Double] {
        guard x >= 0, y >= 0, x < Double(width - 1), y < Double(height - 1) else { return [0, 0, 0] }
        let column = Int(x), row = Int(y)
        let right = x - Double(column), down = y - Double(row)
        return (0..<3).map { channel in
            func at(_ dx: Int, _ dy: Int) -> Double {
                Double(bytes[((row + dy) * width + column + dx) * 4 + channel])
            }
            return (at(0, 0) * (1 - right) + at(1, 0) * right) * (1 - down)
                + (at(0, 1) * (1 - right) + at(1, 1) * right) * down
        }
    }

    mutating func set(_ color: [Double], column: Int, row: Int) {
        for (channel, value) in color.enumerated() {
            bytes[(row * width + column) * 4 + channel] = UInt8(max(0, min(255, value)))
        }
    }

    private static func context(_ data: UnsafeMutableRawPointer?, width: Int, height: Int) -> CGContext? {
        CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}
