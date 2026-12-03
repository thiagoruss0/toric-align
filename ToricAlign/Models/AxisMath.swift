import Foundation

/// Aritmética de eixos de astigmatismo (convenção TABO, 0–180°): um eixo e
/// ele mesmo + 180° são o MESMO meridiano, então diferenças têm de ser
/// dobradas num círculo de 180°, nunca de 360°. Sem isso, 175° → 3° daria
/// 172° de "desvio" quando a LIO girou só 8°.
enum AxisMath {

    /// Diferença assinada `to − from` dobrada em [−90°, +90°): o menor giro
    /// que leva `from` a `to`. Positivo = anti-horário, a mesma convenção do
    /// overlay e do transferidor.
    static func signedDifferenceDeg(from: Double, to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 180)
        if d >= 90 { d -= 180 }
        if d < -90 { d += 180 }
        // −180 rem 180 dá −0,0, que sairia como "−0,0" no CSV.
        return d == 0 ? 0 : d
    }

    /// Normaliza um eixo para [0°, 180°).
    static func normalizedAxisDeg(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 180)
        if d < 0 { d += 180 }
        return d == 0 ? 0 : d
    }

    /// Perda estimada do efeito tórico (%) para um desalinhamento, pela regra
    /// clínica de ≈ 3,3 % por grau: a 30° a LIO não corrige nada (100 %).
    static func estimatedToricLossPercent(forDeviationDeg deviation: Double) -> Double {
        min(100, abs(deviation) * (100.0 / 30.0))
    }

    /// Normaliza uma rotação (giro do overlay, ciclotorção) para (−180°, 180°].
    /// Círculo de 360°: ao contrário dos eixos de LIO, 0° e 180° aqui são giros
    /// opostos, não o mesmo meridiano. `MotionService.normalizeDeg` delega aqui.
    static func normalizedRotationDeg(_ deg: Double) -> Double {
        var d = deg.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return d
    }
}
