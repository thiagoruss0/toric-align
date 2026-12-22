import Foundation

/// Acompanha, de uma leitura do rastreio para a outra, se o olho está girado
/// em relação à foto além do que o overlay já compensa.
///
/// Vale nos dois casos em que o eixo desenhado está longe do olho:
/// - nada foi confirmado, e os vasos batem com o olho muito girado
///   (`LimbusReading.turnedEye`): o anel está parado;
/// - o anel segue o limbo, e o olho girou depois que ele travou: posição e
///   tamanho estão certos, e o giro ficou para trás.
///
/// Só diz: quem gira o overlay é a mão do cirurgião ou o Auto.
/// Valor imutável: cada leitura produz um acompanhamento novo.
struct TurnedEyeWatch: Equatable {
    /// Leituras seguidas que concordam para dizer o giro, e sem ele para calar.
    /// Uma leitura sozinha pode ser coincidência; duas falhas são uma piscada.
    static let readingsToTell = 2
    static let missesToForget = 3
    /// Duas leituras concordam se o giro mudou no máximo isto entre elas.
    static let agreementDeg = 6.0

    private var latestDeg: Double?
    private var agreeing = 0
    private var misses = 0

    /// Giro do olho no quadro da câmera (graus). Nil enquanto não há o que dizer.
    var eyeRotationDeg: Double? { agreeing >= Self.readingsToTell ? latestDeg : nil }

    init() {}

    private init(latestDeg: Double, agreeing: Int, misses: Int) {
        self.latestDeg = latestDeg
        self.agreeing = agreeing
        self.misses = misses
    }

    /// O acompanhamento depois de mais uma leitura, feita com o anel em `ring`.
    func after(_ reading: LimbusReading, ring: RingInFrame) -> TurnedEyeWatch {
        guard let seen = (reading.estimate?.vesselMatch ?? reading.turnedEye)?.rotationDeg else {
            guard let latestDeg, misses + 1 < Self.missesToForget else { return TurnedEyeWatch() }
            return TurnedEyeWatch(latestDeg: latestDeg, agreeing: agreeing, misses: misses + 1)
        }
        guard Self.distanceDeg(seen, ring.rotationDeg) > Double(LimbusVesselLocator.rotationWindowDeg) else {
            return TurnedEyeWatch()
        }
        let agrees = latestDeg.map { Self.distanceDeg($0, seen) <= Self.agreementDeg } ?? false
        return TurnedEyeWatch(latestDeg: seen, agreeing: agrees ? agreeing + 1 : 1, misses: 0)
    }

    private static func distanceDeg(_ a: Double, _ b: Double) -> Double {
        abs(AxisMath.normalizedRotationDeg(a - b))
    }
}
