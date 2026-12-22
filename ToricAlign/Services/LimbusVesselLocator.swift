import Foundation
import CoreGraphics

/// Quanto os vasos em volta de um círculo bateram com os da foto.
struct VesselMatch: Equatable {
    /// Semelhança (−1…1); 1 é o mesmo desenho.
    let correlation: Double
    /// Giro do olho em relação à foto, no quadro da câmera (graus,
    /// anti-horário positivo). Serve para conferir e para o registro: NÃO gira
    /// o overlay, que continua sendo da mão ou do Auto.
    let rotationDeg: Double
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
    /// Semelhança mínima para dizer que o olho está girado além da janela. Em
    /// olhos desenhados, os vasos de outra pessoa chegam a 0,73 em algum giro, e
    /// os do próprio olho girado ficam de 0,87 para cima.
    static let correlationToTellTurn = 0.80
    /// Os vasos têm de bater a até tantos graus do giro em que o cirurgião pôs
    /// o overlay: a mesma janela do Auto.
    static let rotationWindowDeg = 15
    /// Quanto a borda pode estar longe do círculo que os vasos apontaram. Com
    /// poucos vasos à vista o palpite deles erra até uns 15 % do raio, e a
    /// borda acerta; por isso eles são conferidos de novo no círculo dela.
    private static let edgeRadiusRatio = 0.88...1.12
    private static let edgeReachOfRadius = 0.2

    private static let referenceRadiusPixels = 200.0

    private let fine: [Float]
    private let coarse: [Float]

    /// Nil se a foto não tem riscas de vaso em volta do limbo.
    init?(reference: CGImage, circle: VesselRegistration.LimbusCircle) {
        // A foto tem muito mais pixels que o vídeo. Reduzida até o limbo ficar
        // num tamanho parecido, os vasos têm a mesma espessura nas duas.
        let scale = min(1, Self.referenceRadiusPixels / max(1, Double(circle.radius)))
        let width = Int((Double(reference.width) * scale).rounded())
        guard let image = RednessImage(cgImage: reference, maxWidth: width) else { return nil }
        let disc = Disc(x: Double(circle.center.x) * scale, y: Double(circle.center.y) * scale,
                        radius: Double(circle.radius) * scale)
        guard let fine = VesselSignature.fine(of: image, around: disc),
              let coarse = VesselSignature.coarse(of: image, around: disc) else { return nil }
        self.fine = fine
        self.coarse = coarse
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
        let ringDisc = Disc(x: ring.centerX * width, y: ring.centerY * height,
                            radius: ring.radiusFraction * width)
        var scanned = scan(image, around: ringDisc, sizes: 0.8...1.25, reach: 3)
        if let edge = LimbusDetector.detect(in: frame.gray) {
            let edgeDisc = Disc(x: edge.centerX * width, y: edge.centerY * height,
                                radius: edge.radiusFraction * width)
            scanned += scan(image, around: edgeDisc, sizes: 0.9...2.7, reach: 2)
        }
        let window = Self.window(around: Int(ring.rotationDeg.rounded()))
        let best = candidates(among: scanned, rotations: window, keeping: Self.candidatesToClimb)
            .compactMap { climbed(image, from: $0.disc, rotationDeg: $0.rotationDeg,
                                  steps: Self.searchSteps, within: window) }
            .max { $0.correlation < $1.correlation }
        var found = reading(of: best, in: frame, atLeast: Self.correlationToFind, within: window)
        if found.estimate == nil {
            found.turnedEye = turnedEye(in: frame, image, among: scanned, outside: window)
        }
        return found
    }

    /// Nada bateu na janela do anel: os vasos batem com o olho girado mais que
    /// ela? As provas são as mesmas duas de `reading(of:)`, com um mínimo mais
    /// alto, porque num círculo inteiro de giros a coincidência é mais fácil.
    private func turnedEye(in frame: TrackingFrame, _ image: RednessImage, among scanned: [ScannedDisc],
                           outside window: ClosedRange<Int>) -> VesselMatch? {
        let others = (window.upperBound + 1)...(window.lowerBound + 359)
        let best = candidates(among: scanned, rotations: others, keeping: Self.turnedCandidatesToClimb)
            .compactMap { climbed(image, from: $0.disc, rotationDeg: $0.rotationDeg,
                                  steps: Self.searchSteps, within: others) }
            .max { $0.correlation < $1.correlation }
        let found = reading(of: best, in: frame, atLeast: Self.correlationToTellTurn, within: others)
        guard let match = found.estimate?.vesselMatch,
              match.correlation >= Self.correlationToTellTurn else { return nil }
        return VesselMatch(correlation: match.correlation,
                           rotationDeg: AxisMath.normalizedRotationDeg(match.rotationDeg))
    }

    /// Segue o olho a partir de onde ele estava no quadro anterior.
    func follow(in frame: TrackingFrame, from previous: LimbusDetector.Estimate) -> LimbusReading {
        guard let image = frame.redness, let match = previous.vesselMatch else {
            return LimbusReading(estimate: nil, correlation: nil)
        }
        let start = Disc(x: previous.centerX * Double(image.width),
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

    fileprivate struct Disc {
        var x: Double
        var y: Double
        var radius: Double
    }

    private struct Candidate {
        let disc: Disc
        let correlation: Double
        let rotationDeg: Int
    }

    /// Um círculo da varredura com a assinatura grossa já lida: é a parte cara,
    /// e serve para comparar com a foto em qualquer giro.
    private struct ScannedDisc {
        let disc: Disc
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
    private func scan(_ image: RednessImage, around seed: Disc, sizes: ClosedRange<Double>,
                      reach: Int) -> [ScannedDisc] {
        let discs = stride(from: log(sizes.lowerBound), through: log(sizes.upperBound),
                           by: log(Self.sizeStep)).flatMap { size -> [Disc] in
            let radius = seed.radius * exp(size)
            return (-reach...reach).flatMap { column in
                (-reach...reach).map { row in
                    Disc(x: seed.x + Double(column) * Self.centerStep * radius,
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
    private func climbed(_ image: RednessImage, from start: Disc, rotationDeg: Int,
                         steps: [Double], within window: ClosedRange<Int>) -> Candidate? {
        guard var best = scored(image, start, near: rotationDeg, within: window) else { return nil }
        for step in steps {
            for _ in 0..<Self.climbsPerStep {
                let delta = step * best.disc.radius
                let neighbors = [(delta, 0, 0), (-delta, 0, 0), (0, delta, 0),
                                 (0, -delta, 0), (0, 0, delta), (0, 0, -delta)]
                let better = neighbors.compactMap { x, y, radius in
                    scored(image, Disc(x: best.disc.x + x, y: best.disc.y + y,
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

    private func scored(_ image: RednessImage, _ disc: Disc, near rotationDeg: Int,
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
        let disc = Disc(x: edge.centerX * width, y: edge.centerY * height,
                        radius: edge.radiusFraction * width)
        guard let confirmed = scored(image, disc, near: candidate.rotationDeg, within: window),
              confirmed.correlation >= Self.correlationToFollow else { return unconfirmed }
        edge.vesselMatch = VesselMatch(correlation: confirmed.correlation,
                                       rotationDeg: Double(confirmed.rotationDeg))
        return LimbusReading(estimate: edge, correlation: confirmed.correlation)
    }
}

/// A assinatura dos vasos em volta de um círculo: quanto há de risca fina e
/// vermelha em cada direção, somado em cinco anéis logo fora do limbo.
private enum VesselSignature {
    /// Grau a grau na assinatura fina; de 3 em 3 na grossa, da varredura.
    private static let binCount = 360
    static let coarseStepDeg = 3

    /// Meia-largura (graus) da janela que separa vaso de fundo: o que é mais
    /// largo que ela inteira (13°) é pálpebra, íris ou sombra, e é apagado.
    private static let vesselHalfWidthDeg = 6
    /// Suavização antes de separar (contra o ruído) e depois de somar os
    /// anéis (para um círculo quase no lugar ainda se parecer com a foto).
    private static let noiseHalfWidthDeg = 1
    private static let fineHalfWidthDeg = 2
    private static let coarseHalfWidthDeg = 4

    private static let minRadiusPixels = 4.0
    private static let minAnglesPerRing = 300
    private static let minRings = 2
    /// Abaixo disto o anel não tem risca nenhuma, só arredondamento.
    private static let minDeviation: Float = 1e-4

    private static let cosines: [Double] = (0..<binCount).map { cos(Double($0) * .pi / 180) }
    private static let sines: [Double] = (0..<binCount).map { sin(Double($0) * .pi / 180) }

    static func fine(of image: RednessImage, around disc: LimbusVesselLocator.Disc) -> [Float]? {
        streaks(of: image, around: disc)
            .flatMap { normalized(smoothed($0, halfWidth: fineHalfWidthDeg)) }
    }

    static func coarse(of image: RednessImage, around disc: LimbusVesselLocator.Disc) -> [Float]? {
        guard let streaks = streaks(of: image, around: disc) else { return nil }
        let smooth = smoothed(streaks, halfWidth: coarseHalfWidthDeg)
        return normalized(stride(from: 0, to: binCount, by: coarseStepDeg).map { smooth[$0] })
    }

    /// Deslocamento que mais aproxima as duas assinaturas. Uma feição que na
    /// foto está em θ aparece ao vivo em θ + deslocamento.
    static func bestShift(reference: [Float], live: [Float],
                          shifts: ClosedRange<Int>) -> (correlation: Double, shift: Int) {
        let count = reference.count
        let doubled = live + live
        var best = (correlation: -1.0, shift: shifts.lowerBound)
        reference.withUnsafeBufferPointer { reference in
            doubled.withUnsafeBufferPointer { doubled in
                for shift in shifts {
                    let offset = ((shift % count) + count) % count
                    var sum: Float = 0
                    for index in 0..<count { sum += reference[index] * doubled[index + offset] }
                    let correlation = Double(sum) / Double(count)
                    if correlation > best.correlation { best = (correlation, shift) }
                }
            }
        }
        return best
    }

    /// Riscas de vaso por direção, somadas nos anéis. Cada anel entra com o
    /// mesmo peso, para a iluminação não escolher por eles.
    private static func streaks(of image: RednessImage,
                                around disc: LimbusVesselLocator.Disc) -> [Float]? {
        guard disc.radius > minRadiusPixels else { return nil }
        var combined = [Float](repeating: 0, count: binCount)
        var usedRings = 0
        for fraction in VesselRegistration.defaultRadialFractions {
            guard let samples = samples(of: image, around: disc, reach: disc.radius * fraction) else {
                continue
            }
            let calm = smoothed(samples, halfWidth: noiseHalfWidthDeg)
            let ring = thinStreaks(of: calm)
            guard let ring = normalized(ring) else { continue }
            for index in 0..<binCount { combined[index] += ring[index] }
            usedRings += 1
        }
        return usedRings >= minRings ? combined : nil
    }

    /// Vermelhidão ao longo de um anel. Nil se ele sai da imagem em muitos
    /// ângulos; os que faltam valem zero.
    private static func samples(of image: RednessImage, around disc: LimbusVesselLocator.Disc,
                                reach: Double) -> [Float]? {
        var ring = [Float](repeating: 0, count: binCount)
        var valid = 0
        image.pixels.withUnsafeBufferPointer { pixels in
            for index in 0..<binCount {
                let x = disc.x + reach * cosines[index]
                let y = disc.y - reach * sines[index]
                guard x >= 0, y >= 0, x < Double(image.width - 1), y < Double(image.height - 1) else {
                    continue
                }
                let column = Int(x)
                let row = Int(y)
                let tx = Float(x - Double(column))
                let ty = Float(y - Double(row))
                let upper = row * image.width + column
                let lower = upper + image.width
                let top = pixels[upper] * (1 - tx) + pixels[upper + 1] * tx
                let bottom = pixels[lower] * (1 - tx) + pixels[lower + 1] * tx
                ring[index] = max(0, top * (1 - ty) + bottom * ty)
                valid += 1
            }
        }
        return valid > minAnglesPerRing ? ring : nil
    }

    /// O que sobra depois de tirar o fundo largo. O fundo é o mínimo e depois
    /// o máximo numa janela: um degrau ou uma mancha larga sai inteiro, uma
    /// risca mais fina que a janela fica.
    private static func thinStreaks(of ring: [Float]) -> [Float] {
        let background = windowed(windowed(ring, min), max)
        return zip(ring, background).map { $0 - $1 }
    }

    private static func windowed(_ ring: [Float], _ pick: (Float, Float) -> Float) -> [Float] {
        let half = vesselHalfWidthDeg
        let padded = Array(ring.suffix(half)) + ring + Array(ring.prefix(half))
        return padded.withUnsafeBufferPointer { padded in
            ring.indices.map { index in
                var value = padded[index]
                for offset in 1...(2 * half) { value = pick(value, padded[index + offset]) }
                return value
            }
        }
    }

    /// Média móvel circular.
    private static func smoothed(_ ring: [Float], halfWidth: Int) -> [Float] {
        let count = ring.count
        let share = 1 / Float(2 * halfWidth + 1)
        var sum = (-halfWidth...halfWidth).reduce(Float(0)) { $0 + ring[($1 + count) % count] }
        return ring.indices.map { index in
            let value = sum * share
            sum += ring[(index + halfWidth + 1) % count] - ring[(index - halfWidth + count) % count]
            return value
        }
    }

    /// Média 0 e desvio 1. Nil se não há variação que se possa comparar.
    private static func normalized(_ values: [Float]) -> [Float]? {
        let count = Float(values.count)
        let mean = values.reduce(0, +) / count
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / count
        let deviation = variance.squareRoot()
        guard deviation > minDeviation else { return nil }
        return values.map { ($0 - mean) / deviation }
    }
}
