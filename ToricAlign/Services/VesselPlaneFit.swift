import Foundation

/// O limbo como a câmera o vê: girado, inclinado e, de perto, com um lado maior que
/// o outro.
struct LimbusPlane: LimbusOutline {
    /// Centro e raio em pixels, com o y para baixo.
    private(set) var x: Double
    private(set) var y: Double
    private(set) var radius: Double
    /// Giro do olho em relação à foto (radianos, anti-horário positivo).
    private var rotation: Double
    private(set) var stretch = LimbusStretch.none
    /// Quanto os pontos à direita e em cima (na foto) aparecem mais perto do centro,
    /// por estarem mais longe da câmera.
    private var fartherRight = 0.0
    private var fartherUp = 0.0

    var rotationDeg: Double { rotation * 180 / .pi }

    init(_ disc: LimbusDisc, rotationDeg: Double = 0) {
        x = disc.x
        y = disc.y
        radius = disc.radius
        rotation = rotationDeg * .pi / 180
    }

    func point(right: Double, up: Double) -> (x: Double, y: Double) {
        let distance = 1 + fartherRight * right + fartherUp * up
        let ovalRight = ((1 + stretch.horizontal) * right + stretch.diagonal * up) / distance
        let ovalUp = (stretch.diagonal * right + (1 - stretch.horizontal) * up) / distance
        let cosine = cos(rotation), sine = sin(rotation)
        return (x + radius * (ovalRight * cosine - ovalUp * sine),
                y - radius * (ovalRight * sine + ovalUp * cosine))
    }

    /// O mesmo plano depois de um passo do ajuste. As oito medidas, nesta ordem:
    /// giro, tamanho, centro (direita, cima), forma oval (horizontal, diagonal) e lado
    /// mais longe (direita, cima). Um passo grande é cortado: a conta só vale por perto.
    func moved(by step: [Double]) -> LimbusPlane {
        func limited(_ index: Int, to limit: Double) -> Double { max(-limit, min(limit, step[index])) }
        var next = self
        next.rotation += limited(0, to: 0.05)
        next.radius *= exp(limited(1, to: 0.05))
        let right = limited(2, to: 0.05) * next.radius, up = limited(3, to: 0.05) * next.radius
        next.x += right * cos(next.rotation) - up * sin(next.rotation)
        next.y -= right * sin(next.rotation) + up * cos(next.rotation)
        next.stretch.horizontal += limited(4, to: 0.03)
        next.stretch.diagonal += limited(5, to: 0.03)
        next.fartherRight += limited(6, to: 0.05)
        next.fartherUp += limited(7, to: 0.05)
        return next
    }

    /// Quanto cada medida, menos o giro, se afastou do círculo de partida.
    func offsets(from start: LimbusPlane) -> [Double] {
        let right = (x - start.x) / start.radius, up = (start.y - y) / start.radius
        return [0, log(radius / start.radius),
                right * cos(rotation) + up * sin(rotation), up * cos(rotation) - right * sin(rotation),
                stretch.horizontal, stretch.diagonal, fartherRight, fartherUp]
    }
}

/// Acha o plano do limbo comparando os vasos da foto com os do vídeo ponto a ponto.
///
/// A assinatura (`VesselSignature`) soma os anéis e só enxerga giro; serve para dizer
/// se é o olho certo. Aqui cada ponto da malha em volta do limbo diz para onde o
/// desenho da foto teria de andar para cair no do vídeo, e o plano é o que melhor
/// explica todos eles juntos (mínimos quadrados, repetidos a partir do círculo que a
/// borda deu, primeiro com a imagem borrada e depois nítida).
///
/// Limites conhecidos: supõe os vasos num plano, e no olho eles estão numa esfera; e
/// foi medido em olhos desenhados, nenhum de verdade.
struct VesselPlaneFit {
    /// Distâncias dos anéis da malha, em raios do limbo.
    private static let reaches: [Double] = (0..<12).map { 1.07 + 0.03 * Double($0) }
    /// Meia-largura do borrão (graus) em cada fase, e passos em cada uma.
    private static let halfWidthsDeg = [3, 2, 1]
    private static let stepsPerPhase = 4
    /// Quanto cada medida costuma se afastar do círculo da borda, na ordem de
    /// `LimbusPlane.moved(by:)`. Segura as que os vasos à vista não definem.
    private static let usualOffsets = [Double.infinity, 0.05, 0.05, 0.05, 0.03, 0.03, 0.06, 0.06]
    /// Quantas vezes a dúvida é maior que a do ruído da imagem. O que mais engana o
    /// ajuste não é ruído: é a pálpebra, a curva do olho, o vaso que mudou. Com
    /// poucos vasos à vista ele inventava uma inclinação que os explicava; assim, só
    /// diz que o olho está inclinado quando muitos vasos mostram isso.
    private static let doubtOverNoise = 30.0
    /// A foto é nítida e o vídeo não. Borrada tantos pixels do vídeo (com o limbo a
    /// `videoRadiusPixels`), a comparação é justa; sem isso, o borrão da câmera
    /// passava por inclinação.
    private static let videoBlurPixels = 1.5
    private static let videoRadiusPixels = 80.0
    /// Peso de um ponto que destoa: cai à metade quando o quadrado da diferença
    /// chega a tantas vezes o normal. Tira da conta pálpebra, reflexo e instrumento.
    private static let outlierVariances = 6.0

    private struct Phase {
        let halfWidthDeg: Int
        let photo: [Float]
    }

    private let phases: [Phase]

    init(photo: RednessImage, limbus: LimbusDisc) {
        let rings = Self.reaches.map { Self.softened(photo, around: limbus, reach: $0) }
        phases = Self.halfWidthsDeg.map { halfWidth in
            Phase(halfWidthDeg: halfWidth,
                  photo: rings.flatMap { Self.vessels(in: $0, halfWidthDeg: halfWidth) })
        }
    }

    /// O plano do limbo no vídeo, e quanto os vasos batem nele ponto a ponto (−1…1).
    struct Fit {
        let plane: LimbusPlane
        let correlation: Double
    }

    /// A partir do círculo da borda e do giro em graus inteiros. Nil se não há vasos
    /// que definam o plano.
    func fitted(to image: RednessImage, from disc: LimbusDisc, rotationDeg: Double) -> Fit? {
        let start = LimbusPlane(disc, rotationDeg: rotationDeg)
        var plane = start
        for phase in phases {
            for _ in 0..<Self.stepsPerPhase {
                guard let step = Self.step(from: plane, startedAt: start, phase, image) else { return nil }
                plane = plane.moved(by: step)
            }
        }
        guard let sharpest = phases.last else { return nil }
        let live = Self.grid(of: image, on: plane, halfWidthDeg: sharpest.halfWidthDeg)
        return Fit(plane: plane, correlation: Self.correlation(sharpest.photo, live))
    }

    private static func correlation(_ photo: [Float], _ live: [Float]) -> Double {
        var shared: Float = 0, photoPower: Float = 0, livePower: Float = 0
        for index in photo.indices {
            shared += photo[index] * live[index]
            photoPower += photo[index] * photo[index]
            livePower += live[index] * live[index]
        }
        let power = (photoPower * livePower).squareRoot()
        return power > 0 ? Double(shared / power) : -1
    }

    /// Vermelhidão dos vasos na malha (anéis × graus), sem o fundo largo.
    private static func grid(of image: RednessImage, on limbus: some LimbusOutline,
                             halfWidthDeg: Int) -> [Float] {
        reaches.flatMap { reach -> [Float] in
            let ring = VesselSignature.samples(of: image, around: limbus, reach: reach)
                ?? [Float](repeating: 0, count: VesselSignature.binCount)
            return vessels(in: ring, halfWidthDeg: halfWidthDeg)
        }
    }

    private static func vessels(in ring: [Float], halfWidthDeg: Int) -> [Float] {
        let calm = VesselSignature.smoothed(ring, halfWidth: VesselSignature.noiseHalfWidthDeg)
        return VesselSignature.smoothed(VesselSignature.thinStreaks(of: calm), halfWidth: halfWidthDeg)
    }

    /// Um anel da foto com o borrão do vídeo: a média dele e dos vizinhos, com menos
    /// peso para os mais longe.
    private static func softened(_ photo: RednessImage, around limbus: LimbusDisc, reach: Double) -> [Float] {
        let blur = videoBlurPixels * limbus.radius / videoRadiusPixels
        var ring = [Float](repeating: 0, count: VesselSignature.binCount)
        var total: Float = 0
        for column in -2...2 {
            for row in -2...2 {
                let near = LimbusDisc(x: limbus.x + Double(column) * blur, y: limbus.y + Double(row) * blur,
                                      radius: limbus.radius)
                guard let samples = VesselSignature.samples(of: photo, around: near, reach: reach) else { continue }
                let weight = Float(exp(-Double(column * column + row * row) / 2))
                for index in ring.indices { ring[index] += weight * samples[index] }
                total += weight
            }
        }
        return total > 0 ? ring.map { $0 / total } : ring
    }

    private static func step(from plane: LimbusPlane, startedAt start: LimbusPlane, _ phase: Phase,
                             _ image: RednessImage) -> [Double]? {
        let photo = phase.photo
        let live = grid(of: image, on: plane, halfWidthDeg: phase.halfWidthDeg)
        // Os vasos do vídeo podem ser mais claros que os da foto: o mesmo desenho,
        // multiplicado por um ganho.
        var photoPower = 0.0, shared = 0.0
        for index in photo.indices {
            photoPower += Double(photo[index] * photo[index])
            shared += Double(photo[index] * live[index])
        }
        guard photoPower > 0, shared > 0 else { return nil }
        let gain = shared / photoPower
        let variance = photo.indices.reduce(0.0) { sum, index in
            let difference = Double(photo[index]) - Double(live[index]) / gain
            return sum + difference * difference
        } / Double(photo.count)

        var equations = PlaneEquations()
        addPoints(to: &equations, photo: photo, live: live, gain: gain, variance: variance)
        // Vizinhos dentro do borrão repetem a mesma medida.
        let noise = doubtOverNoise * variance * Double(2 * phase.halfWidthDeg + 1)
        let offsets = plane.offsets(from: start)
        for index in offsets.indices where usualOffsets[index].isFinite {
            equations.hold(index, at: -offsets[index], weight: noise / (usualOffsets[index] * usualOffsets[index]))
        }
        return equations.solved()
    }

    /// Cada ponto da malha entra com a diferença entre a foto e o vídeo e com quanto
    /// ela mudaria para um passo pequeno em cada medida do plano.
    private static func addPoints(to equations: inout PlaneEquations, photo: [Float], live: [Float],
                                  gain: Double, variance: Double) {
        let count = VesselSignature.binCount
        let radiansPerStep = 2 * Double.pi / 180
        var change = [Double](repeating: 0, count: PlaneEquations.unknowns)
        for ring in 1..<(reaches.count - 1) {
            let reach = reaches[ring]
            let reachPerStep = reaches[ring + 1] - reaches[ring - 1]
            for angle in 0..<count {
                let index = ring * count + angle
                let before = live[ring * count + (angle + count - 1) % count]
                let after = live[ring * count + (angle + 1) % count]
                let turning = Double(after - before) / gain / radiansPerStep
                let growing = Double(live[index + count] - live[index - count]) / gain / reachPerStep * reach
                let cosine = VesselSignature.cosines[angle], sine = VesselSignature.sines[angle]
                let doubleCosine = cosine * cosine - sine * sine, doubleSine = 2 * sine * cosine
                change[0] = turning
                change[1] = growing
                change[2] = (growing * cosine - turning * sine) / reach
                change[3] = (growing * sine + turning * cosine) / reach
                change[4] = growing * doubleCosine - turning * doubleSine
                change[5] = growing * doubleSine + turning * doubleCosine
                change[6] = -growing * reach * cosine
                change[7] = -growing * reach * sine
                let difference = Double(photo[index]) - Double(live[index]) / gain
                let weight = 1 / (1 + difference * difference / (outlierVariances * max(variance, 1e-12)))
                equations.add(change, difference: difference, weight: weight)
            }
        }
    }
}

/// Mínimos quadrados com as oito medidas do plano.
private struct PlaneEquations {
    static let unknowns = 8

    private var matrix = [Double](repeating: 0, count: unknowns * unknowns)
    private var target = [Double](repeating: 0, count: unknowns)

    mutating func add(_ change: [Double], difference: Double, weight: Double) {
        for row in 0..<Self.unknowns {
            let weighted = weight * change[row]
            target[row] += weighted * difference
            for column in 0...row { matrix[row * Self.unknowns + column] += weighted * change[column] }
        }
    }

    /// Puxa uma medida para um valor.
    mutating func hold(_ index: Int, at value: Double, weight: Double) {
        matrix[index * Self.unknowns + index] += weight
        target[index] += weight * value
    }

    /// Cholesky. Nil se alguma medida não está definida pelos pontos.
    func solved() -> [Double]? {
        let count = Self.unknowns
        var lower = matrix, solution = target
        for row in 0..<count {
            for column in 0...row {
                var value = lower[row * count + column]
                for index in 0..<column { value -= lower[row * count + index] * lower[column * count + index] }
                if row == column {
                    guard value > 1e-9 else { return nil }
                    lower[row * count + row] = value.squareRoot()
                } else {
                    lower[row * count + column] = value / lower[column * count + column]
                }
            }
        }
        for row in 0..<count {
            for index in 0..<row { solution[row] -= lower[row * count + index] * solution[index] }
            solution[row] /= lower[row * count + row]
        }
        for row in (0..<count).reversed() {
            for index in (row + 1)..<count { solution[row] -= lower[index * count + row] * solution[index] }
            solution[row] /= lower[row * count + row]
        }
        return solution
    }
}
