import Foundation

/// Onde o limbo está numa imagem, em pixels: diz em que pixel cai cada ponto em
/// volta dele.
protocol LimbusOutline {
    var radius: Double { get }
    /// O pixel de um ponto do olho, em raios do limbo a partir do centro dele, com o
    /// y para cima.
    func point(right: Double, up: Double) -> (x: Double, y: Double)
}

/// O limbo visto de frente e sem giro: um círculo.
struct LimbusDisc: LimbusOutline {
    var x: Double
    var y: Double
    var radius: Double

    func point(right: Double, up: Double) -> (x: Double, y: Double) {
        (x + radius * right, y - radius * up)
    }
}

/// A assinatura dos vasos em volta do limbo: quanto há de risca fina e
/// vermelha em cada direção, somado em cinco anéis logo fora do limbo.
enum VesselSignature {
    /// Grau a grau na assinatura fina; de 3 em 3 na grossa, da varredura.
    static let binCount = 360
    static let coarseStepDeg = 3

    /// Meia-largura (graus) da janela que separa vaso de fundo: o que é mais
    /// largo que ela inteira (13°) é pálpebra, íris ou sombra, e é apagado.
    private static let vesselHalfWidthDeg = 6
    /// Suavização antes de separar (contra o ruído) e depois de somar os
    /// anéis (para um círculo quase no lugar ainda se parecer com a foto).
    static let noiseHalfWidthDeg = 1
    private static let fineHalfWidthDeg = 2
    private static let coarseHalfWidthDeg = 4

    private static let minRadiusPixels = 4.0
    private static let minAnglesPerRing = 300
    private static let minRings = 2
    /// Abaixo disto o anel não tem risca nenhuma, só arredondamento.
    private static let minDeviation: Float = 1e-4

    static let cosines: [Double] = (0..<binCount).map { cos(Double($0) * .pi / 180) }
    static let sines: [Double] = (0..<binCount).map { sin(Double($0) * .pi / 180) }

    static func fine(of image: RednessImage, around limbus: some LimbusOutline) -> [Float]? {
        streaks(of: image, around: limbus)
            .flatMap { normalized(smoothed($0, halfWidth: fineHalfWidthDeg)) }
    }

    static func coarse(of image: RednessImage, around limbus: some LimbusOutline) -> [Float]? {
        guard let streaks = streaks(of: image, around: limbus) else { return nil }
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

    /// Que parte da foto entra na conta: o círculo inteiro ou um lado do olho.
    enum Side {
        case both, right, left

        /// Direções da foto, em graus; passam de 360 para não partir o lado.
        var angles: Range<Int> {
            switch self {
            case .both: 0..<360
            case .right: 270..<450
            case .left: 90..<270
            }
        }
    }

    /// Semelhança (−1…1) em cada giro, só com as direções de um lado da foto.
    /// Média e variação são as daquele lado: cada um responde por si.
    static func correlations(reference: [Float], live: [Float], side: Side,
                             shifts: ClosedRange<Int>) -> [Double] {
        let count = reference.count
        let angles = side.angles
        let total = Double(angles.count)
        let photo = angles.map { Double(reference[$0 % count]) }
        let photoMean = photo.reduce(0, +) / total
        let photoSpread = photo.reduce(0) { $0 + ($1 - photoMean) * ($1 - photoMean) }
        return shifts.map { shift in
            var sum = 0.0, squares = 0.0, products = 0.0
            for (index, angle) in angles.enumerated() {
                let value = Double(live[((angle + shift) % count + count) % count])
                sum += value
                squares += value * value
                products += value * (photo[index] - photoMean)
            }
            let scale = (photoSpread * (squares - sum * sum / total)).squareRoot()
            return scale > 1e-9 ? products / scale : -1
        }
    }

    /// Onde está o pico, com fração de grau: a parábola pelos três pontos em
    /// volta do maior. Nil se o maior está na beirada: o pico é outro, mais longe.
    static func peak(of scores: [Double], from firstShift: Int) -> Double? {
        guard let top = scores.indices.max(by: { scores[$0] < scores[$1] }),
              top > scores.startIndex, top < scores.endIndex - 1 else { return nil }
        let before = scores[top - 1], after = scores[top + 1]
        let bend = before - 2 * scores[top] + after
        let fraction = abs(bend) > 1e-9 ? 0.5 * (before - after) / bend : 0
        return Double(firstShift + top) + fraction
    }

    /// Riscas de vaso por direção, somadas nos anéis. Cada anel entra com o
    /// mesmo peso, para a iluminação não escolher por eles.
    private static func streaks(of image: RednessImage, around limbus: some LimbusOutline) -> [Float]? {
        guard limbus.radius > minRadiusPixels else { return nil }
        var combined = [Float](repeating: 0, count: binCount)
        var usedRings = 0
        for fraction in VesselRegistration.defaultRadialFractions {
            guard let samples = samples(of: image, around: limbus, reach: fraction) else {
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

    /// Vermelhidão ao longo de um anel, a `reach` raios do centro. Nil se ele sai
    /// da imagem em muitos ângulos; os que faltam valem zero.
    static func samples(of image: RednessImage, around limbus: some LimbusOutline,
                        reach: Double) -> [Float]? {
        var ring = [Float](repeating: 0, count: binCount)
        var valid = 0
        image.pixels.withUnsafeBufferPointer { pixels in
            for index in 0..<binCount {
                let (x, y) = limbus.point(right: reach * cosines[index], up: reach * sines[index])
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
    static func thinStreaks(of ring: [Float]) -> [Float] {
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
    static func smoothed(_ ring: [Float], halfWidth: Int) -> [Float] {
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
