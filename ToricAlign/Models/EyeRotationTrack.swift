import Foundation

/// Quanto o olho está girado em relação à foto, de uma leitura do rastreio para
/// a outra: é por aqui que o overlay gira junto com o olho.
///
/// Só entram giros que passaram nas provas (`VesselMatch.isRotationReliable`).
/// Uma leitura sozinha pode ser coincidência, e aqui ela viraria erro no eixo da
/// LIO: o giro só vale com duas que concordam. Os vasos somem por um instante
/// atrás de um instrumento ou de uma piscada: até duas falhas o giro fica como
/// estava. Depois disso ninguém mais o sabe, e ele volta para a mão.
/// Valor imutável: cada leitura produz um acompanhamento novo.
struct EyeRotationTrack: Equatable {
    static let readingsToTrust = LimbusTrackState.hitsToLock
    static let missesToForget = LimbusTrackState.missesToDrop
    /// Duas leituras concordam se o giro mudou no máximo isto entre elas.
    static let agreementDeg = 6.0
    /// Peso da medida nova na média, que tira o tremor de uma leitura para outra.
    static let smoothing = LimbusTrackState.smoothing

    private var latest: VesselMatch?
    private var hits = 0
    private var misses = 0

    /// O giro do olho no quadro da câmera. Nil enquanto não se sabe.
    var match: VesselMatch? { hits >= Self.readingsToTrust ? latest : nil }

    init() {}

    private init(latest: VesselMatch, hits: Int, misses: Int = 0) {
        self.latest = latest
        self.hits = hits
        self.misses = misses
    }

    func updated(with reading: VesselMatch?) -> EyeRotationTrack {
        guard let reading, reading.isRotationReliable else {
            guard let latest, misses + 1 < Self.missesToForget else { return EyeRotationTrack() }
            return EyeRotationTrack(latest: latest, hits: hits, misses: misses + 1)
        }
        guard let latest else { return EyeRotationTrack(latest: reading, hits: 1) }
        // Pelo caminho curto: de 179° para −179° são 2°.
        let change = AxisMath.normalizedRotationDeg(reading.rotationDeg - latest.rotationDeg)
        guard abs(change) <= Self.agreementDeg else { return EyeRotationTrack(latest: reading, hits: 1) }
        let averaged = VesselMatch(
            correlation: reading.correlation,
            rotationDeg: AxisMath.normalizedRotationDeg(latest.rotationDeg + change * Self.smoothing),
            isRotationReliable: true,
            stretch: latest.stretch.moved(toward: reading.stretch, share: Self.smoothing),
            pointCorrelation: reading.pointCorrelation)
        return EyeRotationTrack(latest: averaged, hits: hits + 1)
    }
}

extension LimbusTrackState {
    /// O giro do olho como aparece na tela, para o overlay girar junto. Nil sem
    /// trava ou sem giro provado. Na imagem girada 180° a tela está a 180° do
    /// quadro.
    func eyeRotationOnScreen(flip180: Bool) -> VesselMatch? {
        guard isLocked, let match = rotation.match else { return nil }
        return VesselMatch(
            correlation: match.correlation,
            rotationDeg: AxisMath.normalizedRotationDeg(match.rotationDeg - (flip180 ? 180 : 0)),
            isRotationReliable: true,
            stretch: match.stretch,
            pointCorrelation: match.pointCorrelation)
    }
}
