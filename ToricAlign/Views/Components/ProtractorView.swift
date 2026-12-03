import SwiftUI

enum AngleMath {
    /// Ponto na tela para um meridiano TABO (0° à direita, anti-horário
    /// positivo, 90° em cima). Y da tela cresce para baixo.
    static func point(center: CGPoint, radius: CGFloat, meridianDeg: Double) -> CGPoint {
        let rad = meridianDeg * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(cos(rad)),
                       y: center.y - radius * CGFloat(sin(rad)))
    }
}

/// Transferidor límbico 0–180° (convenção TABO), estilo VERION/Mendez digital.
struct ProtractorView: View {
    var radius: CGFloat
    var lineColor: Color = .white
    /// Cruz dos meridianos principais: 0–180° (horizontal) e 90–270° (vertical).
    var showCross: Bool = true
    /// De quantos em quantos graus a escala leva número. 30 na cirurgia (menos
    /// tinta sobre o olho); 10 nas telas da referência, onde o número serve
    /// para conferir o alinhamento.
    var labelStepDeg: Int = 30
    /// Giro da escala inteira (graus, anti-horário): onde cai o 0°. Usado na
    /// captura para o 0–180° acompanhar o horizonte verdadeiro. Os números
    /// continuam em pé.
    var zeroOffsetDeg: Double = 0

    /// Abaixo deste raio (pontos) os números de 10 em 10 se sobrepõem.
    static let minRadiusForDenseLabels: CGFloat = 90
    private static let majorStepDeg = 30

    /// Intervalo dos números realmente desenhado: o pedido, ou 30 quando o
    /// anel é pequeno demais para uma escala mais densa.
    static func effectiveLabelStep(requested: Int, radius: CGFloat) -> Int {
        guard requested > 0 else { return majorStepDeg }
        return radius >= minRadiusForDenseLabels ? requested : max(requested, majorStepDeg)
    }

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let labelStep = Self.effectiveLabelStep(requested: labelStepDeg, radius: radius)
            // Todos os números na mesma distância do anel, logo depois do
            // traço mais longo.
            let labelRadius = radius * 1.19

            if showCross {
                for meridian in [0.0, 90.0] {
                    var line = Path()
                    line.move(to: AngleMath.point(center: center, radius: radius,
                                                  meridianDeg: meridian + zeroOffsetDeg))
                    line.addLine(to: AngleMath.point(center: center, radius: radius,
                                                     meridianDeg: meridian + zeroOffsetDeg + 180))
                    ctx.stroke(line, with: .color(lineColor.opacity(0.45)),
                               style: StrokeStyle(lineWidth: 1, dash: [8, 6]))
                }
            }

            // Anel do limbo.
            let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                              width: radius * 2, height: radius * 2))
            ctx.stroke(ring, with: .color(lineColor.opacity(0.85)), lineWidth: 1.2)

            for deg in stride(from: 0, to: 360, by: 5) {
                let isMajor = deg % Self.majorStepDeg == 0
                let isMid = deg % 10 == 0
                let meridian = Double(deg) + zeroOffsetDeg
                let tickLen: CGFloat = isMajor ? radius * 0.10 : (isMid ? radius * 0.065 : radius * 0.04)
                let start = AngleMath.point(center: center, radius: radius, meridianDeg: meridian)
                let end = AngleMath.point(center: center, radius: radius + tickLen, meridianDeg: meridian)
                var tick = Path()
                tick.move(to: start)
                tick.addLine(to: end)
                ctx.stroke(tick, with: .color(lineColor.opacity(isMajor ? 0.95 : 0.6)),
                           lineWidth: isMajor ? 1.6 : 1)

                if deg % labelStep == 0 {
                    let labelPos = AngleMath.point(center: center, radius: labelRadius,
                                                   meridianDeg: meridian)
                    let label = deg % 180
                    // Os de 30 em 30 seguem maiores: a hierarquia ajuda a ler
                    // a escala de relance.
                    let fontSize = isMajor ? max(11, radius * 0.085) : max(9, radius * 0.062)
                    ctx.draw(
                        Text("\(label)")
                            .font(.system(size: fontSize, weight: isMajor ? .semibold : .regular,
                                          design: .rounded))
                            .foregroundColor(lineColor.opacity(isMajor ? 1 : 0.85)),
                        at: labelPos
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Linhas de eixo (alvo, incisão) desenhadas através do centro do limbo.
struct AxisLinesView: View {
    var radius: CGFloat
    var targetAxisDeg: Double?
    var incisionAxisDeg: Double?
    /// Círculo-guia de capsulorrexe (fração do raio do limbo), nil = oculto.
    var rhexisFraction: Double?

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let reach = radius * 1.22

            if let target = targetAxisDeg {
                var line = Path()
                line.move(to: AngleMath.point(center: center, radius: reach, meridianDeg: target))
                line.addLine(to: AngleMath.point(center: center, radius: reach, meridianDeg: target + 180))
                ctx.stroke(line, with: .color(.green), lineWidth: 3)

                let labelPos = AngleMath.point(center: center, radius: reach + radius * 0.16,
                                               meridianDeg: target)
                ctx.draw(
                    Text(String(format: "%.1f°", target))
                        .font(.system(size: max(12, radius * 0.1), weight: .bold, design: .rounded))
                        .foregroundColor(.green),
                    at: labelPos
                )
            }

            if let incision = incisionAxisDeg {
                var line = Path()
                line.move(to: AngleMath.point(center: center, radius: radius * 0.9, meridianDeg: incision))
                line.addLine(to: AngleMath.point(center: center, radius: reach, meridianDeg: incision))
                ctx.stroke(line, with: .color(.orange),
                           style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
            }

            if let rhexis = rhexisFraction {
                let r = radius * CGFloat(rhexis)
                let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r,
                                                    width: r * 2, height: r * 2))
                ctx.stroke(circle, with: .color(.cyan),
                           style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            }
        }
        .allowsHitTesting(false)
    }
}
