import Foundation
import CoreGraphics

/// Incisão principal desenhada em escala sobre o limbo: um corte reto (corda)
/// com a largura do bisturi, centrado no meridiano da incisão.
///
/// A escala vem do próprio limbo. O app não conhece o diâmetro da córnea do
/// paciente, então assume a média publicada. É uma guia visual de onde cortar
/// e de quanto o corte ocupa; quem define a largura real é o bisturi.
enum IncisionGeometry {
    /// Larguras de bisturi oferecidas (mm).
    static let widthsMM: [Double] = [2.2, 2.4]
    static let defaultWidthMM = 2.2
    /// Onde a largura escolhida fica guardada. É uma preferência deste iPhone
    /// (vale para todos os casos), não um dado do caso.
    static let widthPreferenceKey = "incisionWidthMM"

    /// Diâmetro do limbo assumido (mm): média do diâmetro horizontal da córnea
    /// (branco a branco) em adultos saudáveis, 11,77 mm em homens e 11,64 mm em
    /// mulheres (Rüfer, Schröder e Erb, Cornea 2005). A faixa normal vai de
    /// ~10,7 a ~12,6 mm, então a largura desenhada pode errar até ~8 % num
    /// olho fora da média.
    static let assumedLimbusDiameterMM = 11.7

    /// Aviso para a tela onde a largura é escolhida: em que medida a escala
    /// se apoia e quanto ela pode errar.
    static var scaleNote: String {
        "O traço em escala assume um limbo de \(decimalComma(assumedLimbusDiameterMM)) mm, "
            + "a média dos adultos. Num olho maior ou menor, a largura desenhada pode errar até uns 8 %."
    }

    /// Metade do ângulo que a incisão ocupa no limbo, vista do centro (graus).
    /// Nil quando a largura não cabe num círculo desse diâmetro.
    static func halfAngleDeg(widthMM: Double,
                             limbusDiameterMM: Double = assumedLimbusDiameterMM) -> Double? {
        guard widthMM > 0, limbusDiameterMM > 0, widthMM < limbusDiameterMM else { return nil }
        return asin(widthMM / limbusDiameterMM) * 180 / .pi
    }

    /// As duas pontas da incisão na tela, sobre o círculo do limbo.
    static func endpoints(center: CGPoint, limbusRadius: CGFloat, meridianDeg: Double,
                          widthMM: Double,
                          limbusDiameterMM: Double = assumedLimbusDiameterMM)
        -> (start: CGPoint, end: CGPoint)? {
        guard limbusRadius > 0,
              let half = halfAngleDeg(widthMM: widthMM, limbusDiameterMM: limbusDiameterMM)
        else { return nil }
        return (AngleMath.point(center: center, radius: limbusRadius, meridianDeg: meridianDeg - half),
                AngleMath.point(center: center, radius: limbusRadius, meridianDeg: meridianDeg + half))
    }

    /// Largura como aparece na tela, com vírgula decimal: "2,2 mm".
    static func label(widthMM: Double) -> String {
        shortLabel(widthMM: widthMM) + " mm"
    }

    /// Só o número, para botões estreitos: "2,2".
    static func shortLabel(widthMM: Double) -> String {
        decimalComma(widthMM)
    }

    /// Incisão por escrito: "Incisão: 120°" ou, com a largura,
    /// "Incisão: 120° · 2,2 mm". Usado na cirurgia e no relatório.
    static func summary(axisDeg: Double, widthMM: Double?) -> String {
        let axis = String(format: "Incisão: %.0f°", axisDeg)
        guard let widthMM else { return axis }
        return axis + " · " + label(widthMM: widthMM)
    }

    /// Milímetros com uma casa e vírgula decimal, como se escreve em português.
    private static func decimalComma(_ millimeters: Double) -> String {
        String(format: "%.1f", millimeters).replacingOccurrences(of: ".", with: ",")
    }
}
