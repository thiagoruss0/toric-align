import SwiftUI

/// O quanto o limbo aparece oval na imagem.
///
/// Só se vê o limbo redondo olhando o olho bem de frente. Com o aparelho ou o olho
/// inclinado ele encolhe num sentido, e as direções mudam junto: o eixo que está a
/// 45° aparece noutro ângulo, e o que está no sentido da inclinação não se mexe.
/// Nenhum giro único acerta todos os eixos; é preciso desenhar o overlay com a
/// mesma forma oval.
struct LimbusStretch: Equatable {
    /// Quanto a imagem alarga na horizontal da foto e estreita na vertical
    /// (fração; negativo é o contrário).
    var horizontal: Double
    /// O mesmo, na direção de 45° da foto e na de 135°.
    var diagonal: Double

    /// Visto de frente.
    static let none = LimbusStretch(horizontal: 0, diagonal: 0)

    private var size: Double { min(hypot(horizontal, diagonal), 1) }

    /// Quantos graus o olho está inclinado em relação à foto.
    var tiltDeg: Double { acos((1 - size) / (1 + size)) * 180 / .pi }

    /// Quanto a linha que na foto está em `degrees` gira na imagem, além do giro do
    /// olho inteiro (graus, anti-horário positivo).
    func turnDeg(atDeg degrees: Double) -> Double {
        let angle = degrees * .pi / 180
        let right = (1 + horizontal) * cos(angle) + diagonal * sin(angle)
        let up = diagonal * cos(angle) + (1 - horizontal) * sin(angle)
        return AxisMath.normalizedRotationDeg(atan2(up, right) * 180 / .pi - degrees)
    }

    /// A caminho de `other`, na fração `share`.
    func moved(toward other: LimbusStretch, share: Double) -> LimbusStretch {
        LimbusStretch(horizontal: horizontal + (other.horizontal - horizontal) * share,
                      diagonal: diagonal + (other.diagonal - diagonal) * share)
    }
}

/// Desenha uma vista com a forma oval do limbo. O ponto `anchor` (o centro do
/// limbo) não sai do lugar. Vai antes do giro do overlay: a forma está nas direções
/// da foto, e gira com ela.
struct LimbusStretchEffect: GeometryEffect {
    var stretch: LimbusStretch
    var anchor: UnitPoint

    /// Para a passagem de uma leitura à outra ser suave, como a do giro.
    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(stretch.horizontal, stretch.diagonal) }
        set { stretch = LimbusStretch(horizontal: newValue.first, diagonal: newValue.second) }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let center = CGPoint(x: anchor.x * size.width, y: anchor.y * size.height)
        // Na tela o y é para baixo: a diagonal troca de sinal.
        let oval = CGAffineTransform(a: 1 + stretch.horizontal, b: -stretch.diagonal,
                                     c: -stretch.diagonal, d: 1 - stretch.horizontal, tx: 0, ty: 0)
        return ProjectionTransform(CGAffineTransform(translationX: -center.x, y: -center.y)
            .concatenating(oval)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
    }
}
