import Foundation
import CoreGraphics

/// Quanto os vasos em volta de um círculo bateram com os da foto.
struct VesselMatch: Equatable {
    /// Semelhança (−1…1); 1 é o mesmo desenho.
    let correlation: Double
    /// Giro do olho em relação à foto, no quadro da câmera (graus, com fração,
    /// anti-horário positivo).
    let rotationDeg: Double
    /// O giro passou nas provas para o overlay girar por ele (ver
    /// `LimbusVesselLocator.measuredRotation`). Sem elas o círculo pode estar
    /// certo e o giro não: as pálpebras tapam vasos e uma coincidência basta.
    var isRotationReliable = false
    /// Forma oval do limbo, por o olho estar inclinado em relação à foto.
    var stretch = LimbusStretch.none
    /// Semelhança ponto a ponto (−1…1), com o olho já endireitado. Nil se nem deu
    /// para endireitar.
    var pointCorrelation: Double?
}

/// Acha o limbo no vídeo pelos vasos da foto de referência.
///
/// A borda sozinha não distingue o limbo da pupila dilatada: a pupila tem
/// borda seca, o limbo é uma passagem suave, e o detector fica com a de maior
/// contraste. O desenho dos vasos distingue: em volta do limbo ele é o da
/// foto; em volta de qualquer outro círculo, não é. Aqui os vasos dizem QUAL é
/// o círculo, e a borda diz exatamente ONDE ele passa.
///
/// Cada círculo candidato vira uma assinatura de 360 valores, um por grau,
/// como no registro do Auto (`VesselRegistration`), com uma diferença: só
/// contam as riscas finas de vermelho. Tudo que é mais largo que um vaso
/// (pálpebra, íris, sombra) é apagado antes. Sem isso, a pálpebra na foto fazia
/// círculos fora do limbo passarem por ele.
///
/// Limites conhecidos:
/// - os números foram medidos em olhos desenhados, nenhum num olho de verdade;
/// - colírio que contrai os vasos, sangue ou afastador sobre a esclera podem
///   impedir a confirmação. Aí nada é confirmado e o anel fica onde está;
/// - não confere identidade: com pálpebra na foto e ao vivo, o limbo de outra
///   pessoa pode ser aceito.
struct LimbusVesselLocator {
    /// Semelhança mínima para aceitar um círculo achado agora, e para
    /// continuar num que já vinha sendo seguido (a busca ali é estreita, e uma
    /// coincidência é bem mais rara).
    static let correlationToFind = 0.70
    static let correlationToFollow = 0.60
    /// Semelhança mínima para aceitar um olho girado além da janela, e para um
    /// giro ainda maior, que nenhum olho faz sozinho (só o aparelho ou a ótica
    /// virados). Quanto mais longe, mais prova: com pálpebras sobre os vasos, uma
    /// coincidência a 141° passava com 0,80. Em 160 olhos desenhados fora dos
    /// testes, nenhuma passa de 0,88, e o próprio olho girado passa em 99 % das
    /// leituras.
    static let correlationToFindTurned = 0.80
    static let correlationToFindFarTurned = 0.88
    static let farTurnDeg = 45.0
    /// Para o overlay girar pelo giro medido, as quatro provas de `measuredRotation`.
    /// Calibradas em olhos desenhados fora dos testes: com o olho aberto e inclinado
    /// até 15°, passam 99 % das leituras. Com pálpebras sobre os vasos, em que o limbo
    /// vinha certo com até 26° de erro no giro, 9 em cada 10 são recusadas, mas uma ou
    /// outra das que passam ainda erra mais de 2° (números no README).
    ///
    /// 1. Os vasos batem mais do que é preciso para só seguir o círculo.
    static let correlationToTurn = 0.75
    /// 2. O lado direito e o esquerdo do olho, cada um por si, batem com a foto
    /// (`correlationToFind`) e concordam com o olho inteiro até tantos graus.
    /// Vasos de verdade giram juntos; pálpebra e coincidência não.
    static let sidesAgreementDeg = 1.5
    /// 3. Nenhum outro giro chega perto: a folga mínima da semelhança sobre o
    /// melhor giro a pelo menos `rivalDistanceDeg` dele.
    static let marginOverRivals = 0.30
    static let rivalDistanceDeg = 6
    /// 4. Os vasos batem ponto a ponto, e não só somados por direção: uma
    /// coincidência de direções quase nunca é também de forma. Em olhos desenhados
    /// fora dos testes, 99 % das leituras do olho aberto passam.
    static let pointCorrelationToTurn = 0.70
    /// Até tantos graus do giro do overlay vale o limite de `correlationToFind`: a
    /// mesma janela do Auto. Além dela, `correlationToFindTurned` e o giro provado.
    static let rotationWindowDeg = 15
    /// Quanto a borda pode estar longe do círculo que os vasos apontaram. Com
    /// poucos vasos à vista o palpite deles erra até uns 15 % do raio, e a
    /// borda acerta; por isso eles são conferidos de novo no círculo dela.
    private static let edgeRadiusRatio = 0.88...1.12
    private static let edgeReachOfRadius = 0.2

    private static let referenceRadiusPixels = 200.0

    private let fine: [Float]
    private let coarse: [Float]
    private let planeFit: VesselPlaneFit

    /// Nil se a foto não tem riscas de vaso em volta do limbo.
    init?(reference: CGImage, circle: VesselRegistration.LimbusCircle) {
        // A foto tem muito mais pixels que o vídeo. Reduzida até o limbo ficar
        // num tamanho parecido, os vasos têm a mesma espessura nas duas.
        let scale = min(1, Self.referenceRadiusPixels / max(1, Double(circle.radius)))
        let width = Int((Double(reference.width) * scale).rounded())
        guard let image = RednessImage(cgImage: reference, maxWidth: width) else { return nil }
        let disc = LimbusDisc(x: Double(circle.center.x) * scale, y: Double(circle.center.y) * scale,
                        radius: Double(circle.radius) * scale)
        guard let fine = VesselSignature.fine(of: image, around: disc),
              let coarse = VesselSignature.coarse(of: image, around: disc) else { return nil }
        self.fine = fine
        self.coarse = coarse
        planeFit = VesselPlaneFit(photo: image, limbus: disc)
    }

    /// A partir da foto do caso e do limbo que o cirurgião marcou nela.
    init?(photo: CGImage, reference: ReferenceData) {
        let width = Double(photo.width)
        let limbus = VesselRegistration.LimbusCircle(
            center: CGPoint(x: reference.limbusCenterX * width,
                            y: reference.limbusCenterY * Double(photo.height)),
            radius: CGFloat(reference.limbusRadiusFraction * width))
        self.init(reference: photo, circle: limbus)
    }

    // MARK: API

    /// Procura o limbo sem saber onde ele estava: em volta do anel, como o
    /// cirurgião o deixou, e em volta do círculo que a borda aponta, que com a
    /// pupila dilatada costuma ser a pupila, quase concêntrica com o limbo.
    func find(in frame: TrackingFrame, around ring: RingInFrame) -> LimbusReading {
        guard let image = frame.redness else { return LimbusReading(estimate: nil, correlation: nil) }
        let width = Double(image.width)
        let height = Double(image.height)
        let ringDisc = LimbusDisc(x: ring.centerX * width, y: ring.centerY * height,
                            radius: ring.radiusFraction * width)
        var scanned = scan(image, around: ringDisc, sizes: 0.8...1.25, reach: 3)
        if let edge = LimbusDetector.detect(in: frame.gray) {
            let edgeDisc = LimbusDisc(x: edge.centerX * width, y: edge.centerY * height,
                                radius: edge.radiusFraction * width)
            scanned += scan(image, around: edgeDisc, sizes: 0.9...2.7, reach: 2)
        }
        let window = Self.window(around: Int(ring.rotationDeg.rounded()))
        let best = candidates(among: scanned, rotations: window, keeping: Self.candidatesToClimb)
            .compactMap { climbed(image, from: $0.disc, rotationDeg: $0.rotationDeg,
                                  steps: Self.searchSteps, within: window) }
            .max { $0.correlation < $1.correlation }
        let near = reading(of: best, in: frame, atLeast: Self.correlationToFind, within: window)
        // Achado perto, com o giro provado: nada mais a procurar. Sem isso, um
        // olho girado além da janela, com o giro provado, vale mais.
        guard near.estimate?.vesselMatch?.isRotationReliable != true else { return near }
        return turnedEye(in: frame, image, among: scanned, outside: window) ?? near
    }

    /// Os vasos batem com o olho girado mais que a janela do anel? As provas do
    /// círculo são as mesmas duas de `reading(of:)`, com um mínimo mais alto,
    /// porque num círculo inteiro de giros a coincidência é mais fácil. E só serve
    /// com o giro provado: é ele que vai levar o overlay para longe.
    private func turnedEye(in frame: TrackingFrame, _ image: RednessImage, among scanned: [ScannedDisc],
                           outside window: ClosedRange<Int>) -> LimbusReading? {
        let others = (window.upperBound + 1)...(window.lowerBound + 359)
        let best = candidates(among: scanned, rotations: others, keeping: Self.turnedCandidatesToClimb)
            .compactMap { climbed(image, from: $0.disc, rotationDeg: $0.rotationDeg,
                                  steps: Self.searchSteps, within: others) }
            .max { $0.correlation < $1.correlation }
        let found = reading(of: best, in: frame, atLeast: Self.correlationToFindTurned, within: others)
        guard let match = found.estimate?.vesselMatch, match.isRotationReliable else { return nil }
        let ringRotation = Double(window.lowerBound + Self.rotationWindowDeg)
        let turn = abs(AxisMath.normalizedRotationDeg(match.rotationDeg - ringRotation))
        let minimum = turn > Self.farTurnDeg
            ? Self.correlationToFindFarTurned : Self.correlationToFindTurned
        return match.correlation >= minimum ? found : nil
    }

    /// Segue o olho a partir de onde ele estava no quadro anterior.
    func follow(in frame: TrackingFrame, from previous: LimbusDetector.Estimate) -> LimbusReading {
        guard let image = frame.redness, let match = previous.vesselMatch else {
            return LimbusReading(estimate: nil, correlation: nil)
        }
        let start = LimbusDisc(x: previous.centerX * Double(image.width),
                         y: previous.centerY * Double(image.height),
                         radius: previous.radiusFraction * Double(image.width))
        let rotation = Int(match.rotationDeg.rounded())
        let window = Self.window(around: rotation)
        let best = climbed(image, from: start, rotationDeg: rotation,
                           steps: [0.06, 0.03, 0.015, 0.0075],
                           within: window)
        return reading(of: best, in: frame, atLeast: Self.correlationToFollow, within: window)
    }

    // MARK: busca

    private struct Candidate {
        let disc: LimbusDisc
        let correlation: Double
        let rotationDeg: Int
    }

    /// Um círculo da varredura com a assinatura grossa já lida: é a parte cara,
    /// e serve para comparar com a foto em qualquer giro.
    private struct ScannedDisc {
        let disc: LimbusDisc
        let signature: [Float]
    }

    private static let candidatesToClimb = 6
    private static let turnedCandidatesToClimb = 3
    /// Passos da subida numa busca nova, em fração do raio.
    private static let searchSteps = [0.04, 0.02, 0.01]
    /// Passos da varredura: centro em fração do raio, raio em proporção.
    private static let centerStep = 0.08
    private static let sizeStep = 1.06

    private static func window(around rotationDeg: Int) -> ClosedRange<Int> {
        (rotationDeg - rotationWindowDeg)...(rotationDeg + rotationWindowDeg)
    }

    /// Varredura grossa em volta de um círculo de partida: `reach` passos de
    /// centro para cada lado, em cada tamanho da faixa.
    private func scan(_ image: RednessImage, around seed: LimbusDisc, sizes: ClosedRange<Double>,
                      reach: Int) -> [ScannedDisc] {
        let discs = stride(from: log(sizes.lowerBound), through: log(sizes.upperBound),
                           by: log(Self.sizeStep)).flatMap { size -> [LimbusDisc] in
            let radius = seed.radius * exp(size)
            return (-reach...reach).flatMap { column in
                (-reach...reach).map { row in
                    LimbusDisc(x: seed.x + Double(column) * Self.centerStep * radius,
                         y: seed.y + Double(row) * Self.centerStep * radius,
                         radius: radius)
                }
            }
        }
        return discs.compactMap { disc in
            VesselSignature.coarse(of: image, around: disc).map { ScannedDisc(disc: disc, signature: $0) }
        }
    }

    /// Os círculos da varredura em que os vasos mais bateram, nos giros dados.
    private func candidates(among scanned: [ScannedDisc], rotations: ClosedRange<Int>,
                            keeping limit: Int) -> [Candidate] {
        let step = VesselSignature.coarseStepDeg
        let shifts = Int((Double(rotations.lowerBound) / Double(step)).rounded(.down))
            ... Int((Double(rotations.upperBound) / Double(step)).rounded(.up))
        let compared = scanned.map { item in
            let best = VesselSignature.bestShift(reference: coarse, live: item.signature, shifts: shifts)
            return Candidate(disc: item.disc, correlation: best.correlation, rotationDeg: best.shift * step)
        }
        return Array(compared.sorted { $0.correlation > $1.correlation }.prefix(limit))
    }

    /// Sobe, passo a passo, para o vizinho em que os vasos batem melhor,
    /// diminuindo o passo quando nenhum vizinho melhora.
    private func climbed(_ image: RednessImage, from start: LimbusDisc, rotationDeg: Int,
                         steps: [Double], within window: ClosedRange<Int>) -> Candidate? {
        guard var best = scored(image, start, near: rotationDeg, within: window) else { return nil }
        for step in steps {
            for _ in 0..<Self.climbsPerStep {
                let delta = step * best.disc.radius
                let neighbors = [(delta, 0, 0), (-delta, 0, 0), (0, delta, 0),
                                 (0, -delta, 0), (0, 0, delta), (0, 0, -delta)]
                let better = neighbors.compactMap { x, y, radius in
                    scored(image, LimbusDisc(x: best.disc.x + x, y: best.disc.y + y,
                                       radius: best.disc.radius + radius),
                           near: best.rotationDeg, within: window)
                }.max { $0.correlation < $1.correlation }
                guard let better, better.correlation > best.correlation else { break }
                best = better
            }
        }
        return best
    }

    private static let climbsPerStep = 8
    /// Quanto o giro pode mudar de um passo da subida para o outro.
    private static let climbRotationDeg = 9

    private func scored(_ image: RednessImage, _ disc: LimbusDisc, near rotationDeg: Int,
                        within window: ClosedRange<Int>) -> Candidate? {
        let lower = max(window.lowerBound, rotationDeg - Self.climbRotationDeg)
        let upper = min(window.upperBound, rotationDeg + Self.climbRotationDeg)
        guard lower <= upper,
              let live = VesselSignature.fine(of: image, around: disc) else { return nil }
        let best = VesselSignature.bestShift(reference: fine, live: live, shifts: lower...upper)
        return Candidate(disc: disc, correlation: best.correlation, rotationDeg: best.shift)
    }

    // MARK: confirmação

    /// O limbo que os vasos apontaram: a passagem escuro→claro que há ali, desde
    /// que os vasos batam também em volta DELA. O círculo que sai é sempre um que
    /// passou nas duas provas; sem uma delas, não há círculo.
    ///
    /// `minimum` vale para o melhor círculo que os vasos acharam. Em volta da
    /// borda, medida pixel a pixel numa imagem pequena, a semelhança é sempre um
    /// pouco menor, e o mínimo é o de quem já está sendo seguido.
    private func reading(of candidate: Candidate?, in frame: TrackingFrame,
                         atLeast minimum: Double, within window: ClosedRange<Int>) -> LimbusReading {
        guard let candidate, let image = frame.redness else {
            return LimbusReading(estimate: nil, correlation: candidate?.correlation)
        }
        let unconfirmed = LimbusReading(estimate: nil, correlation: candidate.correlation)
        guard candidate.correlation >= minimum else { return unconfirmed }

        let width = Double(image.width)
        let height = Double(image.height)
        let size = candidate.disc.radius / width
        let pointed = LimbusDetector.Estimate(
            centerX: candidate.disc.x / width, centerY: candidate.disc.y / height,
            radiusFraction: size, aspect: width / height, contrast: 0, coverage: 0)
        let sizes = (size * Self.edgeRadiusRatio.lowerBound)...(size * Self.edgeRadiusRatio.upperBound)
        guard var edge = LimbusDetector.detect(in: frame.gray, near: pointed, radii: sizes,
                                               reach: Self.edgeReachOfRadius * size) else { return unconfirmed }
        let disc = LimbusDisc(x: edge.centerX * width, y: edge.centerY * height,
                        radius: edge.radiusFraction * width)
        guard let confirmed = scored(image, disc, near: candidate.rotationDeg, within: window),
              confirmed.correlation >= Self.correlationToFollow else { return unconfirmed }
        edge.vesselMatch = measuredRotation(of: image, around: disc, near: confirmed)
        return LimbusReading(estimate: edge, correlation: confirmed.correlation)
    }

    // MARK: giro

    /// O giro do olho no círculo confirmado, com fração de grau, e se ele vale
    /// para girar o overlay.
    ///
    /// O círculo é só o ponto de partida: `VesselPlaneFit` acha de que lado o olho
    /// está inclinado, e as provas são feitas com ele já endireitado. Num círculo, a
    /// inclinação faz um lado do olho parecer girar para cá e o outro para lá. O giro
    /// vale quando:
    /// - os vasos batem bem (`correlationToTurn`), e no giro medido, não ao lado;
    /// - nenhum giro longe dele chega perto (`marginOverRivals`);
    /// - o lado direito e o esquerdo do olho, cada um por si, batem com a foto e dão
    ///   o mesmo giro que o olho inteiro (`sidesAgreementDeg`);
    /// - os vasos batem também ponto a ponto (`pointCorrelationToTurn`).
    private func measuredRotation(of image: RednessImage, around disc: LimbusDisc,
                                  near confirmed: Candidate) -> VesselMatch {
        let unproven = VesselMatch(correlation: confirmed.correlation,
                                   rotationDeg: AxisMath.normalizedRotationDeg(Double(confirmed.rotationDeg)))
        guard let fit = planeFit.fitted(to: image, from: disc, rotationDeg: Double(confirmed.rotationDeg)),
              let live = VesselSignature.fine(of: image, around: fit.plane) else { return unproven }
        // No plano ajustado o giro já foi descontado: o pico tem de estar no zero.
        func scores(_ side: VesselSignature.Side, _ shifts: ClosedRange<Int>) -> [Double] {
            VesselSignature.correlations(reference: fine, live: live, side: side, shifts: shifts)
        }
        let circle = scores(.both, -180...179)
        let correlation = circle[180]
        let rival = circle.indices.filter { abs($0 - 180) >= Self.rivalDistanceDeg }
            .map { circle[$0] }.max() ?? 1
        let window = Self.window(around: 0)
        let sidesAgree = [VesselSignature.Side.both, .right, .left].allSatisfy { side in
            let sideScores = scores(side, window)
            guard let best = sideScores.max(), best >= Self.correlationToFind,
                  let peak = VesselSignature.peak(of: sideScores, from: window.lowerBound)
            else { return false }
            return abs(peak) <= Self.sidesAgreementDeg
        }
        return VesselMatch(correlation: correlation,
                           rotationDeg: AxisMath.normalizedRotationDeg(fit.plane.rotationDeg),
                           isRotationReliable: sidesAgree && correlation >= Self.correlationToTurn
                               && correlation - rival >= Self.marginOverRivals
                               && fit.correlation >= Self.pointCorrelationToTurn,
                           stretch: fit.plane.stretch, pointCorrelation: fit.correlation)
    }
}
