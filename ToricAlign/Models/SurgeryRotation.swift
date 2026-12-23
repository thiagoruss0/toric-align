import Foundation

/// O giro do overlay da cirurgia, e quem manda nele.
///
/// Com o olho rastreado e o giro medido pelos vasos, manda o rastreio: o eixo
/// desenhado gira junto com o olho. O cirurgião corrige nos botões finos, e a
/// correção (`trimDeg`) fica por cima da medida enquanto o olho se mexe. Sem
/// medida, o overlay fica onde estava e o giro volta para a mão e para o Auto.
/// Valor imutável: cada acontecimento devolve um giro novo.
struct SurgeryRotation: Equatable {
    /// O giro que o registro dos vasos propôs, pelo rastreio ou pelo Auto. Vai
    /// para o caso em "Gravar", como covariável da validação.
    struct Proposal: Equatable {
        let rotationDeg: Double
        /// Semelhança dos vasos com a foto (−1…1).
        let correlation: Double
        let quality: VesselRegistration.Quality
    }

    /// Giro aplicado (graus, anti-horário positivo na tela). Não é cortado em
    /// ±180°: um corte no meio de uma transição daria uma volta inteira na tela.
    private(set) var appliedDeg = 0.0
    /// Correção do cirurgião por cima do giro medido.
    private(set) var trimDeg = 0.0
    /// O overlay está girando com o olho.
    private(set) var followsEye = false
    /// Forma oval do limbo inclinado, com que o overlay é desenhado. Fica como estava
    /// quando a medida some, e volta a ser redonda quando a mão ou o Auto giram.
    private(set) var stretch = LimbusStretch.none
    /// Nil enquanto nenhum registro foi aceito.
    private(set) var proposal: Proposal?

    /// Uma leitura do rastreio. `eye` é o giro do olho na tela; nil quando ele
    /// não foi medido.
    func afterTrackerReading(_ eye: VesselMatch?) -> SurgeryRotation {
        var next = self
        guard let eye else {
            next.followsEye = false
            return next
        }
        let target = eye.rotationDeg + trimDeg
        next.appliedDeg += AxisMath.normalizedRotationDeg(target - appliedDeg)
        next.stretch = eye.stretch
        next.followsEye = true
        // As provas do giro são mais duras que as da confiança alta do Auto.
        next.proposal = Proposal(rotationDeg: eye.rotationDeg, correlation: eye.correlation, quality: .alta)
        return next
    }

    /// Botões finos (±0,1° e ±1°). Com o olho seguido é uma correção que fica;
    /// sem ele, é só o giro à mão.
    func nudged(byDeg delta: Double) -> SurgeryRotation {
        var next = self
        next.appliedDeg += delta
        // Em décimos de grau, como os botões: somar e tirar o mesmo dá zero.
        next.trimDeg = followsEye ? ((trimDeg + delta) * 10).rounded() / 10 : 0
        return next
    }

    /// Giro de dois dedos. Só acontece sem o rastreio no giro, e não deixa
    /// correção para somar à próxima medida.
    func turnedByHand(toDeg degrees: Double) -> SurgeryRotation {
        var next = self
        next.appliedDeg = degrees
        next.trimDeg = 0
        next.stretch = .none
        next.followsEye = false
        return next
    }

    /// Tira a correção do cirurgião: volta ao giro medido.
    func withoutTrim() -> SurgeryRotation {
        var next = self
        next.appliedDeg -= trimDeg
        next.trimDeg = 0
        return next
    }

    /// O resultado do Auto, aceito.
    func applying(_ proposal: Proposal) -> SurgeryRotation {
        var next = turnedByHand(toDeg: proposal.rotationDeg)
        next.proposal = proposal
        return next
    }

    /// O giroscópio compensou o giro do aparelho desde a última referência: a
    /// compensação entra no giro aplicado, e não é correção de ninguém.
    func absorbingGyro(_ degrees: Double) -> SurgeryRotation {
        var next = self
        next.appliedDeg += degrees
        return next
    }

    /// Letreiro do topo. `totalDeg` é o giro na tela, com a compensação do
    /// giroscópio.
    func label(totalDeg: Double) -> String {
        let value = String(format: "Rotação (ciclotorção): %+.1f°", totalDeg)
        guard followsEye else { return value }
        return trimDeg == 0 ? value + " · segue o olho"
            : value + String(format: " · segue o olho, ajuste %+.1f°", trimDeg)
    }
}
