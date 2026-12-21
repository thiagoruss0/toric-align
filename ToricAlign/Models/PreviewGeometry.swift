import Foundation
import CoreGraphics

/// Onde o quadro da câmera aparece na tela. O preview mostra o quadro INTEIRO
/// (aspect-fit), com faixas pretas na sobra, e pode estar girado 180° pelo
/// botão que compensa a inversão do divisor de feixe. Converte uma posição
/// medida no quadro (frações 0–1) no ponto da tela onde ela está desenhada.
struct PreviewGeometry: Equatable {
    let viewSize: CGSize
    /// Largura ÷ altura do quadro da câmera.
    let frameAspect: CGFloat
    let flip180: Bool

    /// Retângulo que o quadro ocupa na tela.
    var frameRect: CGRect {
        guard viewSize.width > 0, viewSize.height > 0, frameAspect > 0 else { return .zero }
        let viewAspect = viewSize.width / viewSize.height
        let size = frameAspect > viewAspect
            ? CGSize(width: viewSize.width, height: viewSize.width / frameAspect)
            : CGSize(width: viewSize.height * frameAspect, height: viewSize.height)
        return CGRect(x: (viewSize.width - size.width) / 2,
                      y: (viewSize.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    func viewPoint(normalizedX: Double, normalizedY: Double) -> CGPoint {
        let rect = frameRect
        let point = CGPoint(x: rect.minX + CGFloat(normalizedX) * rect.width,
                            y: rect.minY + CGFloat(normalizedY) * rect.height)
        guard flip180 else { return point }
        return CGPoint(x: viewSize.width - point.x, y: viewSize.height - point.y)
    }

    /// Comprimento na tela de algo medido em fração da largura do quadro.
    func viewLength(frameWidthFraction: Double) -> CGFloat {
        CGFloat(frameWidthFraction) * frameRect.width
    }
}

/// Círculo do limbo em pontos da tela: onde desenhar o que acompanha o olho.
struct LimbusOnScreen: Equatable {
    var center: CGPoint
    var radius: CGFloat
}

extension LimbusTrackState {
    /// Onde o limbo rastreado aparece na tela. Nil enquanto o rastreio não
    /// travou ou depois que soltou: aí quem desenha decide o que fazer sem o
    /// olho. Durante uma piscada (até duas leituras perdidas) continua
    /// devolvendo a última posição.
    func limbusOnScreen(viewSize: CGSize, flip180: Bool) -> LimbusOnScreen? {
        guard isLocked, let estimate, viewSize.width > 0, viewSize.height > 0 else { return nil }
        let geometry = PreviewGeometry(viewSize: viewSize,
                                       frameAspect: CGFloat(estimate.aspect),
                                       flip180: flip180)
        return LimbusOnScreen(
            center: geometry.viewPoint(normalizedX: estimate.centerX,
                                       normalizedY: estimate.centerY),
            radius: geometry.viewLength(frameWidthFraction: estimate.radiusFraction))
    }
}

extension LimbusOnScreen {
    /// O mesmo círculo depois de o zoom digital da câmera mudar. O zoom
    /// amplia a imagem a partir do centro do quadro, que é o centro da tela:
    /// o círculo cresce e se afasta do centro na mesma proporção. Uma razão
    /// que não é positiva não muda nada.
    func rescaled(byZoomRatio ratio: CGFloat, around viewCenter: CGPoint) -> LimbusOnScreen {
        guard ratio > 0 else { return self }
        return LimbusOnScreen(
            center: CGPoint(x: viewCenter.x + (center.x - viewCenter.x) * ratio,
                            y: viewCenter.y + (center.y - viewCenter.y) * ratio),
            radius: radius * ratio)
    }
}
