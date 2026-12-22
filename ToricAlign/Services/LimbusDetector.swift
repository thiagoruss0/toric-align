import Foundation
import CoreGraphics

/// Imagem pequena em tons de cinza: uma linha depois da outra, a primeira é o
/// TOPO. É o que o detector do limbo lê — a cor não ajuda a achar a borda
/// íris/esclera, e a imagem reduzida deixa a busca rápida o bastante para
/// rodar várias vezes por segundo.
struct GrayImage: Equatable {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init?(width: Int, height: Int, pixels: [UInt8]) {
        guard width > 1, height > 1, pixels.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Reduz um CGImage para no máximo `maxWidth` pixels de largura, mantendo
    /// a proporção. Áreas transparentes (cantos da foto girada) viram preto.
    init?(cgImage: CGImage, maxWidth: Int) {
        guard cgImage.width > 1, cgImage.height > 1, maxWidth > 1 else { return nil }
        let scale = min(1, Double(maxWidth) / Double(cgImage.width))
        let width = max(2, Int((Double(cgImage.width) * scale).rounded()))
        let height = max(2, Int((Double(cgImage.height) * scale).rounded()))
        var buffer = [UInt8](repeating: 0, count: width * height)
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                return false
            }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, pixels: buffer)
    }
}

/// Acha o limbo — o círculo onde a íris encontra a esclera — numa imagem do
/// olho. Serve a duas coisas na captura da referência: o anel de graus seguir
/// o olho no vídeo ao vivo, e a foto chegar à marcação com o círculo já
/// posicionado.
///
/// Método, em três passos:
/// 1. **Busca** (o operador de Daugman, do reconhecimento de íris, em forma
///    simples): para cada centro candidato mede-se o brilho médio ao longo de
///    círculos de raio crescente e procura-se o raio em que a faixa logo de
///    FORA é mais clara que a faixa logo de DENTRO — íris escura, esclera
///    clara. Só entram os arcos laterais (±40° em torno das 3 h e das 9 h): em
///    cima e embaixo as pálpebras cobrem o limbo. A grade de centros é grossa,
///    então guardam-se VÁRIOS candidatos, não só o melhor.
/// 2. **Refino** de cada candidato numa grade de 1 px.
/// 3. **Ajuste por pontos de borda**: em cada raio lateral acha-se onde o
///    brilho sobe e ajusta-se um círculo por esses pontos. Um raio encoberto
///    pela pálpebra não tem borda e fica de fora — se entrasse na média,
///    puxaria o centro para o lado descoberto.
///
/// O que ele NÃO faz: não mede rotação (isso é o registro de vasos da
/// cirurgia) e não substitui a conferência do cirurgião — o círculo proposto é
/// sempre mostrado e ajustável.
enum LimbusDetector {

    struct Estimate: Equatable {
        /// Centro do limbo em fração da largura e da altura do quadro (0–1).
        var centerX: Double
        var centerY: Double
        /// Raio do limbo como fração da LARGURA — mesma unidade de `ReferenceData`.
        var radiusFraction: Double
        /// Largura ÷ altura do quadro analisado.
        var aspect: Double
        /// Degrau médio de brilho íris→esclera nos arcos laterais (0–1).
        var contrast: Double
        /// Fração dos ângulos laterais em que o degrau aparece (0–1).
        var coverage: Double
        /// Quanto os vasos em volta deste círculo bateram com os da foto de
        /// referência. Nil quando só a borda o apontou (`LimbusVesselLocator`).
        var vesselMatch: VesselMatch?
    }

    /// Largura de trabalho do vídeo ao vivo e da foto (refino).
    static let trackingWidth = 160
    static let photoWidth = 400

    /// Abaixo disto o círculo não conta como limbo: degrau fraco demais, ou
    /// presente em poucos ângulos (borda de um lado só, reflexo, pálpebra).
    static let minContrast = 0.08
    static let minCoverage = 0.6

    /// Raio procurado, em fração do lado menor do quadro.
    private static let radiusOfShortSide = 0.12...0.60
    /// Região onde o centro é procurado quando não há pista (fração do quadro).
    private static let centerRegion = 0.2...0.8
    /// Com pista do quadro anterior: quanto o centro e o raio podem ter mudado.
    static let nearReachOfWidth = 0.08
    private static let nearRadiusRatio = 0.8...1.2
    /// Candidatos da busca grossa que seguem para o refino.
    private static let candidatesWithoutHint = 6
    private static let candidatesWithHint = 3
    /// Pupila × limbo: ver `outerRing`.
    private static let outerRingShare = 0.4
    private static let outerRingRadiusRatio = 1.3...4.0
    private static let outerRingReachOfRadius = 0.3

    // MARK: API

    /// Procura o limbo. Com `hint` (a estimativa do quadro anterior) a busca
    /// fica restrita à vizinhança dela — mais rápida e mais estável; sem pista,
    /// varre o quadro. Com `accepted`, só valem raios nessa faixa (fração da
    /// largura): quem já sabe o tamanho do limbo deixa a pupila de fora.
    /// `nearReach` é o quanto o centro pode estar longe da pista.
    static func detect(in image: GrayImage, near hint: Estimate? = nil,
                       radii accepted: ClosedRange<Double>? = nil,
                       reach nearReach: Double = nearReachOfWidth) -> Estimate? {
        let width = Double(image.width)
        let height = Double(image.height)
        let shortSide = min(width, height)
        guard shortSide >= 32 else { return nil }

        let possible = Int((radiusOfShortSide.lowerBound * shortSide).rounded(.up))
            ... Int((radiusOfShortSide.upperBound * shortSide).rounded(.down))
        let wantedSizes = accepted.map {
            Int(($0.lowerBound * width).rounded(.down))...Int(($0.upperBound * width).rounded(.up))
        }
        guard let limits = wantedSizes.map({ clamped($0, to: possible) }) ?? possible else { return nil }
        let step: Double
        let xs: StrideThrough<Double>
        let ys: StrideThrough<Double>
        let radii: ClosedRange<Int>
        let keep: Int

        if let hint {
            step = max(1, (width / 80).rounded())
            let radius = hint.radiusFraction * width
            let wanted = Int((radius * nearRadiusRatio.lowerBound).rounded(.down))
                ... Int((radius * nearRadiusRatio.upperBound).rounded(.up))
            guard let near = clamped(wanted, to: limits) else { return nil }
            let reach = nearReach * width
            xs = stride(from: hint.centerX * width - reach, through: hint.centerX * width + reach, by: step)
            ys = stride(from: hint.centerY * height - reach, through: hint.centerY * height + reach, by: step)
            radii = near
            keep = candidatesWithHint
        } else {
            step = max(2, (width / 53).rounded())
            xs = stride(from: centerRegion.lowerBound * width,
                        through: centerRegion.upperBound * width, by: step)
            ys = stride(from: centerRegion.lowerBound * height,
                        through: centerRegion.upperBound * height, by: step)
            radii = limits
            keep = candidatesWithoutHint
        }

        let sizes = accepted.map { ($0.lowerBound * width)...($0.upperBound * width) }
        let scanner = RingScanner(image: image, sizes: sizes)
        let rings = scanner.candidates(xs: xs, ys: ys, radii: radii, keeping: keep)
            .map { scanner.measured(scanner.fitted(scanner.refined($0, reach: Int(step), limits: limits))) }
            .filter { $0.contrast >= minContrast && $0.coverage >= minCoverage }
            .filter { sizes?.contains($0.circle.radius) ?? true }
        guard let best = rings.max(by: { $0.contrast < $1.contrast }) else { return nil }
        // Com o tamanho conhecido não há pupila entre os candidatos.
        let chosen = accepted == nil ? outerRing(of: best, among: rings) ?? best : best

        return Estimate(centerX: chosen.circle.x / width, centerY: chosen.circle.y / height,
                        radiusFraction: chosen.circle.radius / width, aspect: width / height,
                        contrast: chosen.contrast, coverage: chosen.coverage)
    }

    /// Limbo numa foto inteira: acha na imagem pequena e refina numa maior,
    /// para a posição não ficar presa à grade de 160 px.
    static func detect(inPhoto cgImage: CGImage) -> Estimate? {
        guard let small = GrayImage(cgImage: cgImage, maxWidth: trackingWidth),
              let coarse = detect(in: small) else { return nil }
        guard let large = GrayImage(cgImage: cgImage, maxWidth: photoWidth) else { return coarse }
        return detect(in: large, near: coarse) ?? coarse
    }

    /// Pupila × limbo. Em íris clara com pupila dilatada, o degrau pupila→íris
    /// é maior que o degrau íris→esclera e o melhor círculo é a PUPILA. Se
    /// entre os candidatos existe outro, bem maior e quase concêntrico, com
    /// degrau comparável, o limbo é o de fora. (O contrário não acontece: fora
    /// do limbo vêm pálpebra e pele, mais escuras que a esclera.)
    private static func outerRing(of inner: RingScanner.Measured,
                                  among rings: [RingScanner.Measured]) -> RingScanner.Measured? {
        rings.filter { other in
            outerRingRadiusRatio.contains(other.circle.radius / inner.circle.radius)
                && hypot(other.circle.x - inner.circle.x, other.circle.y - inner.circle.y)
                    <= outerRingReachOfRadius * inner.circle.radius
                && other.contrast >= outerRingShare * inner.contrast
        }
        .max { $0.contrast < $1.contrast }
    }

    fileprivate static func clamped(_ range: ClosedRange<Int>,
                                    to limits: ClosedRange<Int>) -> ClosedRange<Int>? {
        let lower = max(range.lowerBound, limits.lowerBound)
        let upper = min(range.upperBound, limits.upperBound)
        return lower <= upper ? lower...upper : nil
    }
}

/// A conta do detector sobre uma imagem. Coordenadas contínuas, em pixels, com
/// o centro do pixel (0,0) em (0,5; 0,5).
private struct RingScanner {

    struct Circle {
        var x: Double
        var y: Double
        var radius: Double
        /// Brilho médio da faixa de fora menos o da faixa de dentro (0–1).
        var score: Double
    }

    struct Measured {
        let circle: Circle
        let contrast: Double
        let coverage: Double
    }

    private struct Direction {
        let x: Double
        let y: Double
    }

    /// Largura das faixas de dentro e de fora, em fração do raio. A busca
    /// grossa usa faixas largas para o pico não cair entre dois pontos da
    /// grade; o refino usa faixas estreitas, que localizam melhor.
    private struct Band {
        let share: Double
        let minPixels: Int

        func width(for radius: Int) -> Int {
            max(minPixels, Int((share * Double(radius)).rounded()))
        }

        static let coarse = Band(share: 0.15, minPixels: 3)
        static let fine = Band(share: 0.10, minPixels: 2)
    }

    /// Meia-abertura dos arcos laterais; amostras por arco na busca e no ajuste.
    private static let arcHalfWidthDeg = 40.0
    private static let searchSamplesPerArc = 14
    private static let fitSamplesPerArc = 33
    /// Parte das amostras que precisa cair dentro da imagem.
    private static let minValidShare = 0.75
    /// Um centro pode abrigar dois círculos (pupila e limbo): guarda os dois.
    private static let peaksPerCenter = 2
    private static let candidateFloor = LimbusDetector.minContrast / 2
    /// Ajuste por pontos: quanto a borda pode estar longe do círculo de
    /// partida (fração do raio) e mínimo de pontos em cada lado.
    private static let edgeWindowOfRadius = 0.15
    private static let minEdgePointsPerSide = 4

    let image: GrayImage
    /// Raios que interessam (pixels). Nil = todos. A pupila dilatada pode estar
    /// a poucos pixels do limbo, e o ajuste por pontos não pode ir até ela.
    let sizes: ClosedRange<Double>?
    private let directions: [Direction]
    private let rightDirections: [Direction]
    private let leftDirections: [Direction]
    private let fitDirections: [Direction]

    init(image: GrayImage, sizes: ClosedRange<Double>? = nil) {
        self.image = image
        self.sizes = sizes
        directions = Self.lateralDirections(perArc: Self.searchSamplesPerArc)
        rightDirections = directions.filter { $0.x > 0 }
        leftDirections = directions.filter { $0.x < 0 }
        fitDirections = Self.lateralDirections(perArc: Self.fitSamplesPerArc)
    }

    private static func lateralDirections(perArc count: Int) -> [Direction] {
        let spacing = 2 * arcHalfWidthDeg / Double(count - 1)
        return (0..<count).flatMap { index -> [Direction] in
            let radians = (-arcHalfWidthDeg + Double(index) * spacing) * .pi / 180
            // Lado direito (3 h) e o espelho no lado esquerdo (9 h).
            return [Direction(x: cos(radians), y: sin(radians)),
                    Direction(x: -cos(radians), y: sin(radians))]
        }
    }

    // MARK: amostragem

    /// Brilho 0–1 por interpolação bilinear; −1 fora da imagem.
    @inline(__always)
    private func sample(_ buffer: UnsafeBufferPointer<UInt8>, _ x: Double, _ y: Double) -> Double {
        let fx = x - 0.5
        let fy = y - 0.5
        guard fx >= 0, fy >= 0,
              fx <= Double(image.width - 1), fy <= Double(image.height - 1) else { return -1 }
        let x0 = min(Int(fx), image.width - 2)
        let y0 = min(Int(fy), image.height - 2)
        let tx = fx - Double(x0)
        let ty = fy - Double(y0)
        let upper = y0 * image.width + x0
        let lower = upper + image.width
        let top = Double(buffer[upper]) * (1 - tx) + Double(buffer[upper + 1]) * tx
        let bottom = Double(buffer[lower]) * (1 - tx) + Double(buffer[lower + 1]) * tx
        return (top * (1 - ty) + bottom * ty) / 255
    }

    /// Brilho médio nos arcos dados para cada raio (1 px de passo). NaN onde
    /// amostras demais caem fora da imagem.
    private func profile(x: Double, y: Double, radii: ClosedRange<Int>,
                         along directions: [Direction]) -> [Double] {
        var result = [Double](repeating: .nan, count: radii.count)
        let needed = Int((Double(directions.count) * Self.minValidShare).rounded(.up))
        image.pixels.withUnsafeBufferPointer { buffer in
            for (slot, radius) in radii.enumerated() {
                let reach = Double(radius)
                var sum = 0.0
                var valid = 0
                for direction in directions {
                    let value = sample(buffer, x + reach * direction.x, y + reach * direction.y)
                    if value >= 0 {
                        sum += value
                        valid += 1
                    }
                }
                if valid >= needed { result[slot] = sum / Double(valid) }
            }
        }
        return result
    }

    /// Degrau médio dos arcos laterais para cada raio de `radii`, num centro
    /// fixo; −∞ onde a medida não cabe na imagem.
    ///
    /// Com o tamanho limitado, os dois lados são medidos separados e a diferença
    /// de claridade logo POR DENTRO deles é descontada. No limbo a íris tem a
    /// mesma claridade nos dois lados. Um círculo torto, que toca a borda da
    /// pupila dilatada de um lado e o limbo do outro, soma mais degrau que o
    /// próprio limbo, mas tem pupila preta num lado e íris no outro.
    private func steps(x: Double, y: Double, radii: ClosedRange<Int>, band: Band) -> [Double] {
        guard sizes != nil else {
            return rises(x: x, y: y, radii: radii, band: band, along: directions).map(\.step)
        }
        let right = rises(x: x, y: y, radii: radii, band: band, along: rightDirections)
        let left = rises(x: x, y: y, radii: radii, band: band, along: leftDirections)
        return zip(right, left).map { right, left in
            guard right.step.isFinite, left.step.isFinite else { return -.infinity }
            return (right.step + left.step) / 2 - abs(right.inside - left.inside)
        }
    }

    /// Degrau (faixa de fora − faixa de dentro) para cada raio de `radii`, num
    /// centro fixo; −∞ onde a medida não cabe na imagem. Num degrau de brilho
    /// essa diferença tem pico único na borda e vale a altura do degrau.
    /// `inside` é a claridade média da faixa de dentro.
    private func rises(x: Double, y: Double, radii: ClosedRange<Int>, band: Band,
                       along directions: [Direction]) -> [(step: Double, inside: Double)] {
        let widest = band.width(for: radii.upperBound)
        let first = max(1, radii.lowerBound - widest)
        let ring = profile(x: x, y: y, radii: first...(radii.upperBound + widest), along: directions)

        // Somas acumuladas: a média de qualquer faixa sai em tempo constante.
        var sums = [Double](repeating: 0, count: ring.count + 1)
        var gaps = [Int](repeating: 0, count: ring.count + 1)
        for index in ring.indices {
            let missing = ring[index].isNaN
            sums[index + 1] = sums[index] + (missing ? 0 : ring[index])
            gaps[index + 1] = gaps[index] + (missing ? 1 : 0)
        }

        var result = [(step: Double, inside: Double)](repeating: (-.infinity, 0), count: radii.count)
        for (slot, radius) in radii.enumerated() {
            let width = band.width(for: radius)
            let inner = radius - width - first
            let edge = radius - first
            let outer = radius + width - first
            guard inner >= 0, outer < ring.count, gaps[outer + 1] - gaps[inner] == 0 else { continue }
            let inside = sums[edge] - sums[inner]
            let outside = sums[outer + 1] - sums[edge + 1]
            result[slot] = ((outside - inside) / Double(width), inside / Double(width))
        }
        return result
    }

    // MARK: busca

    /// Até dois círculos por centro: o de maior degrau e, longe dele no raio,
    /// o seguinte. É o que permite achar o limbo quando a pupila ganha.
    private func peaks(x: Double, y: Double, radii: ClosedRange<Int>) -> [Circle] {
        let scores = steps(x: x, y: y, radii: radii, band: .coarse)
        var found: [Circle] = []
        var taken: [ClosedRange<Int>] = []
        while found.count < Self.peaksPerCenter {
            let open = edges(in: scores).filter { slot in !taken.contains { $0.contains(slot) } }
            guard let peak = open.max(by: { scores[$0] < scores[$1] }),
                  scores[peak] >= Self.candidateFloor else { break }
            let radius = radii.lowerBound + peak
            found.append(Circle(x: x, y: y, radius: Double(radius), score: scores[peak]))
            let guardWidth = max(2 * Band.coarse.width(for: radius), radius / 4)
            taken.append((peak - guardWidth)...(peak + guardWidth))
        }
        return found
    }

    /// Os melhores círculos DISTINTOS de uma grade de centros. Num ponto da
    /// grade deslocado do centro verdadeiro o degrau medido cai bastante, então
    /// o maior valor da grade grossa não é necessariamente o melhor círculo:
    /// quem decide é o refino de cada candidato.
    func candidates(xs: StrideThrough<Double>, ys: StrideThrough<Double>,
                    radii: ClosedRange<Int>, keeping limit: Int) -> [Circle] {
        var found: [Circle] = []
        for y in ys {
            for x in xs {
                found.append(contentsOf: peaks(x: x, y: y, radii: radii))
            }
        }
        found.sort { $0.score > $1.score }
        var kept: [Circle] = []
        for circle in found where !kept.contains(where: { Self.isSameCircle($0, circle) }) {
            kept.append(circle)
            if kept.count == limit { break }
        }
        return kept
    }

    private static func isSameCircle(_ a: Circle, _ b: Circle) -> Bool {
        let ratio = a.radius / b.radius
        return hypot(a.x - b.x, a.y - b.y) < 0.5 * min(a.radius, b.radius) && (0.8...1.25).contains(ratio)
    }

    /// Refina um candidato da grade grossa: centros de 1 em 1 px em volta
    /// dele, com as faixas estreitas.
    func refined(_ coarse: Circle, reach: Int, limits: ClosedRange<Int>) -> Circle {
        let center = Int(coarse.radius.rounded())
        guard let radii = LimbusDetector.clamped((center - reach - 2)...(center + reach + 2),
                                                 to: limits) else { return coarse }
        var best: Circle?
        for dy in -reach...reach {
            for dx in -reach...reach {
                let x = coarse.x + Double(dx)
                let y = coarse.y + Double(dy)
                let scores = steps(x: x, y: y, radii: radii, band: .fine)
                guard let peak = edges(in: scores).max(by: { scores[$0] < scores[$1] }),
                      scores[peak] > (best?.score ?? -.infinity) else { continue }
                best = Circle(x: x, y: y, radius: Double(radii.lowerBound + peak), score: scores[peak])
            }
        }
        return best ?? coarse
    }

    // MARK: ajuste por pontos de borda

    /// Em cada raio lateral acha onde o brilho sobe (íris→esclera) e ajusta um
    /// círculo por esses pontos. Devolve o círculo de partida quando não há
    /// borda dos dois lados ou quando o ajuste foge dele.
    func fitted(_ circle: Circle) -> Circle {
        let band = Band.fine.width(for: Int(circle.radius.rounded()))
        let window = max(band + 2, Int((Self.edgeWindowOfRadius * circle.radius).rounded()))
        let threshold = max(0.02, 0.5 * circle.score)

        var points: [CGPoint] = []
        image.pixels.withUnsafeBufferPointer { buffer in
            for direction in fitDirections {
                guard let edge = edge(buffer, from: circle, along: direction, band: band, window: window),
                      edge.step >= threshold else { continue }
                points.append(CGPoint(x: circle.x + edge.radius * direction.x,
                                      y: circle.y + edge.radius * direction.y))
            }
        }
        guard Self.coversBothSides(points, of: circle), var fit = Self.circle(through: points) else {
            return circle
        }

        // Uma rodada de limpeza: pontos longe do círculo ajustado (margem da
        // pálpebra, reflexo) saem e o ajuste é refeito sem eles.
        let residuals = points.map { abs(hypot($0.x - fit.x, $0.y - fit.y) - fit.radius) }
        let limit = max(1.0, 2.5 * Self.median(residuals))
        let inliers = zip(points, residuals).filter { $0.1 <= limit }.map(\.0)
        if inliers.count < points.count, Self.coversBothSides(inliers, of: circle),
           let refit = Self.circle(through: inliers) {
            fit = refit
        }

        // Um ajuste que foge do círculo de partida não é refinamento.
        let reach = Double(window)
        guard hypot(fit.x - circle.x, fit.y - circle.y) <= reach,
              abs(fit.radius - circle.radius) <= reach else { return circle }
        return Circle(x: fit.x, y: fit.y, radius: fit.radius, score: circle.score)
    }

    /// Posição da borda ao longo de um raio: onde a faixa seguinte é mais
    /// clara que a anterior, com ajuste de fração de pixel. nil se o trecho
    /// examinado sai da imagem.
    private func edge(_ buffer: UnsafeBufferPointer<UInt8>, from circle: Circle,
                      along direction: Direction, band: Int,
                      window: Int) -> (radius: Double, step: Double)? {
        let span = window + band
        guard circle.radius - Double(span) > 1 else { return nil }
        var sums = [Double](repeating: 0, count: 2 * span + 2)
        for index in 0...(2 * span) {
            let reach = circle.radius + Double(index - span)
            let value = sample(buffer, circle.x + reach * direction.x, circle.y + reach * direction.y)
            guard value >= 0 else { return nil }
            sums[index + 1] = sums[index] + value
        }
        // rises[k] ↔ borda em (raio − window + k).
        let rises = (0...(2 * window)).map { offset -> Double in
            let at = offset + band
            let inside = sums[at] - sums[at - band]
            let outside = sums[at + band + 1] - sums[at + 1]
            return (outside - inside) / Double(band)
        }
        let allowed = edges(in: rises).filter { offset in
            sizes?.contains(circle.radius + Double(offset - window)) ?? true
        }
        guard let peak = allowed.max(by: { rises[$0] < rises[$1] }) else { return nil }
        var position = Double(peak - window)
        if peak > 0, peak < rises.count - 1 {
            position += Self.parabolicOffset(rises[peak - 1], rises[peak], rises[peak + 1])
        }
        return (circle.radius + position, rises[peak])
    }

    private static func coversBothSides(_ points: [CGPoint], of circle: Circle) -> Bool {
        let right = points.filter { $0.x > circle.x }.count
        return right >= minEdgePointsPerSide && points.count - right >= minEdgePointsPerSide
    }

    /// Círculo de mínimos quadrados por um conjunto de pontos (ajuste
    /// algébrico de Kåsa). Com as coordenadas centradas na média dos pontos,
    /// o sistema 3×3 cai num 2×2.
    private static func circle(through points: [CGPoint]) -> (x: Double, y: Double, radius: Double)? {
        guard points.count >= 3 else { return nil }
        let count = Double(points.count)
        let meanX = points.reduce(0) { $0 + Double($1.x) } / count
        let meanY = points.reduce(0) { $0 + Double($1.y) } / count
        var sxx = 0.0, syy = 0.0, sxy = 0.0, sxz = 0.0, syz = 0.0, sz = 0.0
        for point in points {
            let u = Double(point.x) - meanX
            let v = Double(point.y) - meanY
            let z = u * u + v * v
            sxx += u * u
            syy += v * v
            sxy += u * v
            sxz += u * z
            syz += v * z
            sz += z
        }
        let determinant = sxx * syy - sxy * sxy
        guard abs(determinant) > 1e-9 else { return nil }
        let a = (sxz * syy - syz * sxy) / (2 * determinant)
        let b = (syz * sxx - sxz * sxy) / (2 * determinant)
        let radiusSquared = a * a + b * b + sz / count
        guard radiusSquared > 0 else { return nil }
        return (meanX + a, meanY + b, radiusSquared.squareRoot())
    }

    // MARK: medida final

    /// Degrau médio e fração dos ângulos laterais em que ele aparece, no
    /// círculo exato. Um limbo de verdade mostra o degrau dos dois lados; uma
    /// borda qualquer, um reflexo ou uma pálpebra aparecem em poucos ângulos.
    func measured(_ circle: Circle) -> Measured {
        let band = Band.fine.width(for: Int(circle.radius.rounded()))
        var differences: [Double] = []
        image.pixels.withUnsafeBufferPointer { buffer in
            for direction in directions {
                var inside = 0.0
                var outside = 0.0
                var complete = true
                for offset in 1...band {
                    let near = circle.radius - Double(offset)
                    let far = circle.radius + Double(offset)
                    let inner = sample(buffer, circle.x + near * direction.x, circle.y + near * direction.y)
                    let outer = sample(buffer, circle.x + far * direction.x, circle.y + far * direction.y)
                    guard inner >= 0, outer >= 0 else {
                        complete = false
                        break
                    }
                    inside += inner
                    outside += outer
                }
                if complete { differences.append((outside - inside) / Double(band)) }
            }
        }
        guard Double(differences.count) >= Double(directions.count) * Self.minValidShare else {
            return Measured(circle: circle, contrast: 0, coverage: 0)
        }
        let contrast = differences.reduce(0, +) / Double(differences.count)
        let floor = max(0.02, 0.3 * contrast)
        let positive = differences.filter { $0 > floor }.count
        return Measured(circle: circle, contrast: contrast,
                        coverage: Double(positive) / Double(directions.count))
    }

    // MARK: utilidades

    /// Onde pode haver uma borda numa lista de degraus. Procurando em todos os
    /// tamanhos, em qualquer ponto. Com o tamanho limitado, só num pico de
    /// verdade: perto do limite, a encosta da borda da pupila sobe até o último
    /// raio permitido, e o maior valor ali não é borda nenhuma.
    private func edges(in steps: [Double]) -> [Int] {
        guard sizes != nil else { return Array(steps.indices) }
        return steps.indices.dropFirst().dropLast().filter {
            steps[$0] >= steps[$0 - 1] && steps[$0] >= steps[$0 + 1]
        }
    }

    /// Deslocamento do pico (−0,5…0,5) pela parábola que passa por três
    /// valores vizinhos; 0 se eles não formam um pico.
    private static func parabolicOffset(_ before: Double, _ peak: Double, _ after: Double) -> Double {
        guard before.isFinite, peak.isFinite, after.isFinite else { return 0 }
        let curvature = before - 2 * peak + after
        guard curvature < -1e-12 else { return 0 }
        return min(0.5, max(-0.5, 0.5 * (before - after) / curvature))
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
