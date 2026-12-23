import Foundation
import CoreGraphics

/// Uma leitura do rastreio: o círculo achado (nil se nenhum serviu) e quanto
/// os vasos bateram com a foto, também quando não bateram o bastante.
struct LimbusReading: Equatable {
    let estimate: LimbusDetector.Estimate?
    /// Semelhança dos vasos com a foto (−1…1). Nil quando não há foto.
    let correlation: Double?
}

/// Como a tela de cirurgia acha o limbo em cada quadro.
///
/// Com foto de referência, quem decide são os vasos em volta do limbo
/// (`LimbusVesselLocator`): a pupila dilatada pode ter a borda mais nítida da
/// imagem e não engana, porque em volta dela não há vaso da foto. Sem foto,
/// resta a borda, procurada só no tamanho que o cirurgião pôs.
enum LimbusReader {
    case byVessels(LimbusVesselLocator)
    /// `knownRadius` é o raio do limbo em fração da largura do quadro, como o
    /// cirurgião o deixou. Nil antes de ele definir um.
    case byEdge(knownRadius: Double?)

    /// Tamanho aceito ÷ tamanho conhecido. A pupila mais dilatada tem 0,77 do
    /// limbo e fica fora mesmo com o anel um pouco menor que ele.
    static let knownSizeRatio = 0.85...1.18

    /// `previous` é a estimativa que o rastreio guarda; `wholeFrame` pede para
    /// a busca não ficar presa ao que já vinha sendo seguido.
    func read(_ frame: TrackingFrame, after previous: LimbusDetector.Estimate?,
              wholeFrame: Bool, ring: RingInFrame) -> LimbusReading {
        switch self {
        case let .byVessels(locator):
            if let previous {
                let followed = locator.follow(in: frame, from: previous)
                let provesRotation = followed.estimate?.vesselMatch?.isRotationReliable == true
                if followed.estimate != nil, provesRotation || !wholeFrame { return followed }
                // Segue o limbo sem provar o giro: de tempos em tempos procura de
                // novo, para não ficar preso num giro que é coincidência.
                let found = locator.find(in: frame, around: ring)
                let isBetter = found.estimate?.vesselMatch?.isRotationReliable == true
                return isBetter || followed.estimate == nil ? found : followed
            }
            return locator.find(in: frame, around: ring)
        case let .byEdge(knownRadius):
            let accepted = knownRadius.map {
                ($0 * Self.knownSizeRatio.lowerBound)...($0 * Self.knownSizeRatio.upperBound)
            }
            let estimate = LimbusDetector.detect(in: frame.gray, near: wholeFrame ? nil : previous,
                                                 radii: accepted)
            return LimbusReading(estimate: estimate, correlation: nil)
        }
    }
}

/// O que a tela de cirurgia sabe no instante em que um quadro vai ser lido:
/// onde está o anel, quanto ele está girado e com que se compara o olho.
/// Valor imutável, para a leitura poder rodar fora da fila principal.
struct SurgeryFrameReader {
    /// Nil sem foto de referência, ou se ela não tem vasos que sirvam.
    let locator: LimbusVesselLocator?
    let placement: SurgeryOverlayPlacement
    let rotationDeg: Double
    let viewSize: CGSize
    let flip180: Bool

    func read(_ frame: TrackingFrame, after previous: LimbusDetector.Estimate?,
              wholeFrame: Bool) -> LimbusReading {
        reader(for: frame).read(frame, after: previous, wholeFrame: wholeFrame, ring: ring(in: frame))
    }

    /// O anel nas unidades do quadro.
    func ring(in frame: TrackingFrame) -> RingInFrame {
        geometry(of: frame).ringInFrame(placement.circle, rotationDeg: rotationDeg)
    }

    private func reader(for frame: TrackingFrame) -> LimbusReader {
        if let locator { return .byVessels(locator) }
        let frameWidth = geometry(of: frame).frameRect.width
        guard let known = placement.knownRadius, frameWidth > 0 else { return .byEdge(knownRadius: nil) }
        return .byEdge(knownRadius: Double(known / frameWidth))
    }

    private func geometry(of frame: TrackingFrame) -> PreviewGeometry {
        PreviewGeometry(viewSize: viewSize,
                        frameAspect: CGFloat(frame.gray.width) / CGFloat(frame.gray.height),
                        flip180: flip180)
    }
}
