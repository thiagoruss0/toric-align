import Foundation
import CoreGraphics

/// Registro automático de rotação (ciclotorção) por correlação do padrão de
/// vasos perilímbicos entre a foto de referência (sentado) e o quadro ao vivo
/// (deitado).
///
/// Método: amostra um anel de 1,08–1,40× o raio do limbo em ambas as imagens,
/// converte cada uma numa assinatura angular de 360 bins (1°/bin) usando
/// "vermelhidão" (R − (G+B)/2) como resposta a vasos, e procura o deslocamento
/// angular que maximiza a correlação circular numa janela de busca (±15° por
/// padrão — a ciclotorção publicada chega a ±12°). Interpolação parabólica dá
/// resolução subgraduada. Pré-requisito: o círculo do limbo já posicionado
/// corretamente nas duas imagens (o cirurgião ajusta posição/escala; o
/// algoritmo resolve SÓ a rotação).
///
/// Ponderar a correlação pelos marcos do cirurgião foi implementado, medido e
/// REMOVIDO: em quatro rounds de crítica não demonstrou ganho de precisão e
/// abriu três caminhos distintos para elevar indevidamente a confiança. Os
/// marcos seguem servindo como âncora visual para o ajuste manual.
enum VesselRegistration {

    struct LimbusCircle {
        var center: CGPoint   // pixels da imagem
        var radius: CGFloat   // pixels da imagem
    }

    enum Quality: String {
        case alta, media, baixa
    }

    struct Result {
        /// Rotação estimada do olho ao vivo em relação à referência
        /// (graus, anti-horário positivo, mesma convenção do overlay).
        let rotationDeg: Double
        /// Correlação de pico (−1…1).
        let peakCorrelation: Double
        /// Margem sobre o segundo pico não adjacente.
        let margin: Double
        let quality: Quality
        /// O pico encostou na borda da janela de busca: a rotação verdadeira
        /// provavelmente está FORA dela e o valor devolvido é o limite, não um
        /// casamento. Distingue esta recusa da recusa por falta de textura —
        /// as duas viram `.baixa`, mas a ação do cirurgião é diferente.
        let outsideSearchWindow: Bool
    }

    static let defaultRadialFractions: [Double] = [1.08, 1.16, 1.24, 1.32, 1.40]

    /// Tamanho da assinatura angular: 360 bins de 1°, o que faz o deslocamento
    /// de correlação já sair em graus. Contrato entre `angularSignature`, que
    /// produz esse tamanho, e `correlate`, que o exige.
    private static let binCount = 360

    // MARK: assinatura angular

    /// Assinatura angular de 360 bins do anel perilímbico. `angleOffsetDeg`
    /// permite compensar um preview girado em 180° (beam splitter invertido).
    static func angularSignature(of image: CGImage,
                                 circle: LimbusCircle,
                                 angleOffsetDeg: Double = 0,
                                 radialFractions: [Double] = defaultRadialFractions) -> [Double]? {
        guard let sampler = PixelSampler(image: image), circle.radius > 4 else { return nil }

        var combined = [Double](repeating: 0, count: binCount)
        var usableRings = 0

        for fraction in radialFractions {
            let r = circle.radius * CGFloat(fraction)
            var ring = [Double](repeating: 0, count: binCount)
            var valid = 0
            for deg in 0..<binCount {
                let theta = (Double(deg) + angleOffsetDeg) * .pi / 180
                let x = Double(circle.center.x) + Double(r) * cos(theta)
                let y = Double(circle.center.y) - Double(r) * sin(theta)
                if let px = sampler.sample(x: x, y: y) {
                    // Resposta a vaso: vermelho acima da média dos outros canais.
                    ring[deg] = max(0, px.r - (px.g + px.b) / 2)
                    valid += 1
                }
            }
            guard valid > 300 else { continue }  // anel majoritariamente fora da imagem

            // Normaliza o anel (média 0, desvio 1) para ser robusto a iluminação.
            let mean = ring.reduce(0, +) / Double(binCount)
            let variance = ring.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(binCount)
            let std = sqrt(variance)
            guard std > 1e-6 else { continue }  // anel sem textura
            for i in 0..<binCount { combined[i] += (ring[i] - mean) / std }
            usableRings += 1
        }

        return usableRings >= 2 ? combined : nil
    }

    // MARK: estimativa de rotação

    /// Procura, na janela `searchCenterDeg ± searchHalfWidthDeg`, a rotação do
    /// olho ao vivo relativa à referência que maximiza a correlação circular.
    static func estimateRotation(reference: CGImage,
                                 referenceCircle: LimbusCircle,
                                 live: CGImage,
                                 liveCircle: LimbusCircle,
                                 searchCenterDeg: Double,
                                 searchHalfWidthDeg: Double = 15,
                                 liveAngleOffsetDeg: Double = 0) -> Result? {
        guard let refSig = angularSignature(of: reference, circle: referenceCircle),
              let liveSig = angularSignature(of: live, circle: liveCircle,
                                             angleOffsetDeg: liveAngleOffsetDeg) else {
            return nil
        }
        return correlate(reference: refSig, live: liveSig,
                         searchCenterDeg: searchCenterDeg,
                         searchHalfWidthDeg: searchHalfWidthDeg)
    }

    /// Correlação circular normalizada em deslocamentos inteiros + pico
    /// refinado por parábola. Exposta para testes.
    ///
    /// Pré-condição: `searchHalfWidthDeg` precisa ser largo o bastante para o
    /// pico verdadeiro cair no interior — com janela estreita quase todo pico é
    /// borda e a guarda recusaria tudo. O app usa 15°.
    static func correlate(reference: [Double], live: [Double],
                          searchCenterDeg: Double,
                          searchHalfWidthDeg: Double) -> Result? {
        guard reference.count == binCount, live.count == binCount else { return nil }

        let refNorm = normalized(reference)
        let liveNorm = normalized(live)
        guard let refNorm, let liveNorm else { return nil }

        let center = Int(searchCenterDeg.rounded())
        let half = max(1, Int(searchHalfWidthDeg.rounded()))
        var shifts: [Int] = []
        var scores: [Double] = []

        // Feature em θ0 na referência aparece em θ0+δ no vivo (CCW positivo):
        // correlacionamos ref[θ] com live[θ+s]; o pico ocorre em s = δ.
        for s in (center - half)...(center + half) {
            var acc = 0.0
            for i in 0..<binCount {
                let j = ((i + s) % binCount + binCount) % binCount
                acc += refNorm[i] * liveNorm[j]
            }
            shifts.append(s)
            scores.append(acc / Double(binCount))
        }

        guard let peakIdx = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return nil }
        let peak = scores[peakIdx]

        // Refinamento subgrau por interpolação parabólica (dentro da janela).
        var refined = Double(shifts[peakIdx])
        if peakIdx > 0, peakIdx < scores.count - 1 {
            let c0 = scores[peakIdx - 1], c1 = scores[peakIdx], c2 = scores[peakIdx + 1]
            let denom = c0 - 2 * c1 + c2
            if abs(denom) > 1e-9 {
                refined += 0.5 * (c0 - c2) / denom
            }
        }

        // Margem: pico vs melhor score a ≥3° de distância do pico.
        let rival = scores.indices
            .filter { abs(shifts[$0] - shifts[peakIdx]) >= 3 }
            .map { scores[$0] }
            .max() ?? -1
        let margin = peak - rival

        // Pico na BORDA da janela = a rotação verdadeira provavelmente está
        // FORA dela, e o número devolvido é o limite da busca, não um
        // casamento. A janela é ±searchHalfWidthDeg em torno de
        // `searchCenterDeg` (o ajuste atual do cirurgião), não em torno de
        // zero. Um caso medido: rotação real −27,5° devolvia +15,0° com
        // confiança alta — 42,5° de erro aplicados em verde. A resposta honesta
        // é recusar; recentrar a janela e repetir recupera a maioria dos casos.
        let peakAtWindowEdge = peakIdx == 0 || peakIdx == scores.count - 1

        let quality: Quality
        if peakAtWindowEdge {
            quality = .baixa
        } else if peak >= 0.55 && margin >= 0.08 {
            quality = .alta
        } else if peak >= 0.30 && margin >= 0.03 {
            quality = .media
        } else {
            quality = .baixa
        }

        return Result(rotationDeg: refined, peakCorrelation: peak,
                      margin: margin, quality: quality,
                      outsideSearchWindow: peakAtWindowEdge)
    }

    private static func normalized(_ signal: [Double]) -> [Double]? {
        let mean = signal.reduce(0, +) / Double(signal.count)
        let variance = signal.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(signal.count)
        let std = sqrt(variance)
        guard std > 1e-9 else { return nil }
        return signal.map { ($0 - mean) / std }
    }
}

/// Amostrador bilinear RGBA de um CGImage (buffer próprio, thread-safe após init).
final class PixelSampler {
    private let width: Int
    private let height: Int
    private var buffer: [UInt8]

    init?(image: CGImage) {
        width = image.width
        height = image.height
        guard width > 0, height > 0 else { return nil }
        buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &buffer, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Amostra bilinear; coordenadas em pixels da imagem (origem no topo-esquerdo).
    /// Devolve canais 0–1.
    func sample(x: Double, y: Double) -> (r: Double, g: Double, b: Double)? {
        guard x >= 0, y >= 0, x < Double(width - 1), y < Double(height - 1) else { return nil }
        let x0 = Int(x), y0 = Int(y)
        let fx = x - Double(x0), fy = y - Double(y0)

        func channel(_ px: Int, _ py: Int, _ c: Int) -> Double {
            Double(buffer[(py * width + px) * 4 + c]) / 255.0
        }
        func bilinear(_ c: Int) -> Double {
            let top = channel(x0, y0, c) * (1 - fx) + channel(x0 + 1, y0, c) * fx
            let bottom = channel(x0, y0 + 1, c) * (1 - fx) + channel(x0 + 1, y0 + 1, c) * fx
            return top * (1 - fy) + bottom * fy
        }
        return (bilinear(0), bilinear(1), bilinear(2))
    }
}
