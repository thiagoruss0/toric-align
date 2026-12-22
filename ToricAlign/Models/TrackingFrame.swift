import Foundation
import CoreGraphics

/// Um quadro do vídeo, reduzido, nas duas formas que o rastreio lê: tons de
/// cinza (a borda íris→esclera) e vermelhidão (os vasos da esclera).
struct TrackingFrame: Equatable {
    let gray: GrayImage
    /// Nil quando não há foto de referência com que comparar os vasos.
    let redness: RednessImage?

    init?(cgImage: CGImage, readsVessels: Bool) {
        guard let gray = GrayImage(cgImage: cgImage, maxWidth: LimbusDetector.trackingWidth) else {
            return nil
        }
        self.gray = gray
        redness = readsVessels ? RednessImage(cgImage: cgImage) : nil
    }
}

/// Quanto cada pixel é mais vermelho que a média dos outros dois canais, de
/// −1 a 1. É onde os vasos aparecem; a primeira linha é o topo da imagem.
struct RednessImage: Equatable {
    let width: Int
    let height: Int
    let pixels: [Float]

    /// Com `maxWidth`, a imagem maior que isso é reduzida, na mesma proporção.
    init?(cgImage: CGImage, maxWidth: Int? = nil) {
        guard cgImage.width > 1, cgImage.height > 1 else { return nil }
        let scale = min(1, Double(maxWidth ?? cgImage.width) / Double(cgImage.width))
        let width = Int((Double(cgImage.width) * scale).rounded())
        let height = Int((Double(cgImage.height) * scale).rounded())
        guard width > 1, height > 1 else { return nil }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.width = width
        self.height = height
        pixels = (0..<(width * height)).map { index in
            let red = Float(buffer[index * 4])
            let others = Float(buffer[index * 4 + 1]) + Float(buffer[index * 4 + 2])
            return (red - others / 2) / 255
        }
    }
}

/// Onde o anel do overlay está no quadro da câmera, nas unidades do detector,
/// e quanto a foto de referência está girada nele.
struct RingInFrame: Equatable {
    /// Centro em fração da largura e da altura do quadro (0–1).
    var centerX: Double
    var centerY: Double
    /// Raio em fração da LARGURA do quadro.
    var radiusFraction: Double
    /// Giro da foto sobre o quadro (graus, anti-horário positivo).
    var rotationDeg: Double
}

extension PreviewGeometry {
    /// O caminho de volta de `viewPoint` e `viewLength`: um círculo da tela
    /// nas unidades do quadro. Com a imagem girada 180°, o que a tela mostra
    /// a θ está no quadro a θ + 180°.
    func ringInFrame(_ circle: LimbusOnScreen, rotationDeg: Double) -> RingInFrame {
        let rect = frameRect
        let point = flip180
            ? CGPoint(x: viewSize.width - circle.center.x, y: viewSize.height - circle.center.y)
            : circle.center
        guard rect.width > 0, rect.height > 0 else {
            return RingInFrame(centerX: 0.5, centerY: 0.5, radiusFraction: 0, rotationDeg: rotationDeg)
        }
        return RingInFrame(centerX: Double((point.x - rect.minX) / rect.width),
                           centerY: Double((point.y - rect.minY) / rect.height),
                           radiusFraction: Double(circle.radius / rect.width),
                           rotationDeg: rotationDeg + (flip180 ? 180 : 0))
    }
}
