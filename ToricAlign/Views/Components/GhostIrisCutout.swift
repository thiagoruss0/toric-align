import SwiftUI

/// O recorte da foto de referência sobreposta na Cirurgia: a foto inteira
/// menos um disco no meio do olho.
///
/// Na cirurgia a pupila está dilatada. A íris da foto, tirada sem
/// dilatação, não casa mais com a íris ao vivo, e por cima dela ficam o
/// cristalino e a capsulorrexe, que o cirurgião precisa ver limpos. O que
/// alinha a foto com o olho são os vasos da esclera e a borda do limbo, e
/// esses ficam.
///
/// Serve de máscara, preenchida pela regra par-ímpar: o retângulo aparece,
/// o disco de dentro não.
struct GhostIrisCutout: Shape {
    /// Quanto do raio do limbo fica limpo. O anel fino que sobra por dentro
    /// do limbo mantém à vista a borda do limbo da foto, para ela poder ser
    /// conferida contra o limbo ao vivo.
    static let clearFractionOfLimbus: CGFloat = 0.95

    /// Centro do limbo, nas coordenadas da foto desenhada (pontos).
    let limbusCenter: CGPoint
    /// Raio do limbo na foto desenhada (pontos).
    let limbusRadius: CGFloat

    static func clearRadius(forLimbusRadius limbusRadius: CGFloat) -> CGFloat {
        max(0, limbusRadius) * clearFractionOfLimbus
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        let radius = Self.clearRadius(forLimbusRadius: limbusRadius)
        guard radius > 0 else { return path }
        path.addEllipse(in: CGRect(x: limbusCenter.x - radius, y: limbusCenter.y - radius,
                                   width: radius * 2, height: radius * 2))
        return path
    }
}
