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
