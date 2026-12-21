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

/// Contorno escuro em volta de tudo o que for desenhado. Mantém traços e
/// números legíveis tanto sobre fundo claro (esclera, foto fantasma) quanto
/// sobre fundo escuro (íris, pupila) — na cirurgia o overlay passa pelos dois.
enum OverlayContrast {
    private static let outlineRadius: CGFloat = 1.6
    private static let outlineColor = Color.black.opacity(0.95)

    static func drawOutlined(in context: inout GraphicsContext,
                             _ content: (inout GraphicsContext) -> Void) {
        context.drawLayer { layer in
            // Duas passadas: uma só deixa o contorno fraco em traços finos.
            layer.addFilter(.shadow(color: outlineColor, radius: outlineRadius))
            layer.addFilter(.shadow(color: outlineColor, radius: outlineRadius))
            content(&layer)
        }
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
    /// Cirurgia: cor cheia, traços mais grossos e contorno escuro, para o anel
    /// continuar visível sobre a foto fantasma e sobre o olho iluminado.
    var highContrast: Bool = false

    /// Abaixo deste raio (pontos) os números de 10 em 10 se sobrepõem.
    static let minRadiusForDenseLabels: CGFloat = 90
    private static let majorStepDeg = 30
    /// Quanto os traços engrossam no alto contraste.
    private static let highContrastWidthScale: CGFloat = 1.8
    /// Cruz dos meridianos: discreta no modo normal, firme no alto contraste
    /// (sem chegar à cor cheia, porque ela atravessa a pupila).
    private static let crossOpacity = 0.45
    private static let highContrastCrossOpacity = 0.85

    /// Intervalo dos números realmente desenhado: o pedido, ou 30 quando o
    /// anel é pequeno demais para uma escala mais densa.
    static func effectiveLabelStep(requested: Int, radius: CGFloat) -> Int {
        guard requested > 0 else { return majorStepDeg }
        return radius >= minRadiusForDenseLabels ? requested : max(requested, majorStepDeg)
    }

    var body: some View {
        Canvas { ctx, size in
            if highContrast {
                OverlayContrast.drawOutlined(in: &ctx) { layer in draw(in: &layer, size: size) }
            } else {
                draw(in: &ctx, size: size)
            }
        }
        .allowsHitTesting(false)
    }

    /// Cor de uma parte do anel: no alto contraste entra cheia; no modo normal
    /// cada parte tem a sua transparência.
    private func tone(_ opacity: Double) -> Color {
        highContrast ? lineColor : lineColor.opacity(opacity)
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let labelStep = Self.effectiveLabelStep(requested: labelStepDeg, radius: radius)
        let widthScale = highContrast ? Self.highContrastWidthScale : 1
        // Todos os números na mesma distância do anel, logo depois do
        // traço mais longo.
        let labelRadius = radius * 1.19

        if showCross {
            let opacity = highContrast ? Self.highContrastCrossOpacity : Self.crossOpacity
            for meridian in [0.0, 90.0] {
                var line = Path()
                line.move(to: AngleMath.point(center: center, radius: radius,
                                              meridianDeg: meridian + zeroOffsetDeg))
                line.addLine(to: AngleMath.point(center: center, radius: radius,
                                                 meridianDeg: meridian + zeroOffsetDeg + 180))
                ctx.stroke(line, with: .color(lineColor.opacity(opacity)),
                           style: StrokeStyle(lineWidth: widthScale, dash: [8, 6]))
            }
        }

        // Anel do limbo.
        let ring = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                          width: radius * 2, height: radius * 2))
        ctx.stroke(ring, with: .color(tone(0.85)), lineWidth: 1.2 * widthScale)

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
            ctx.stroke(tick, with: .color(tone(isMajor ? 0.95 : 0.6)),
                       lineWidth: (isMajor ? 1.6 : 1) * widthScale)

            if deg % labelStep == 0 {
                let labelPos = AngleMath.point(center: center, radius: labelRadius,
                                               meridianDeg: meridian)
                let label = deg % 180
                // Os de 30 em 30 seguem maiores: a hierarquia ajuda a ler
                // a escala de relance.
                let fontSize = isMajor ? max(11, radius * 0.085) : max(9, radius * 0.062)
                let weight: Font.Weight = highContrast
                    ? (isMajor ? .bold : .semibold)
                    : (isMajor ? .semibold : .regular)
                ctx.draw(
                    Text("\(label)")
                        .font(.system(size: fontSize, weight: weight, design: .rounded))
                        .foregroundColor(tone(isMajor ? 1 : 0.85)),
                    at: labelPos
                )
            }
        }
    }
}

/// Linhas de eixo (alvo, incisão) desenhadas através do centro do limbo.
struct AxisLinesView: View {
    var radius: CGFloat
    var targetAxisDeg: Double?
    var incisionAxisDeg: Double?
    /// Largura do bisturi (mm), para desenhar a incisão em escala sobre o
    /// limbo. Nil = só a marca do meridiano.
    var incisionWidthMM: Double? = nil
    /// Círculo-guia de capsulorrexe (fração do raio do limbo), nil = oculto.
    var rhexisFraction: Double?
    /// Cirurgia: contorno escuro em volta das linhas (ver `OverlayContrast`).
    var highContrast: Bool = false

    /// Amarelo da incisão principal, o mesmo na tela e no relatório.
    static let incisionColor = Color(red: 1.0, green: 0.86, blue: 0.0)

    var body: some View {
        Canvas { ctx, size in
            if highContrast {
                OverlayContrast.drawOutlined(in: &ctx) { layer in draw(in: &layer, size: size) }
            } else {
                draw(in: &ctx, size: size)
            }
        }
        .allowsHitTesting(false)
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize) {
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
            drawIncision(in: &ctx, center: center, meridianDeg: incision)
        }

        if let rhexis = rhexisFraction {
            let r = radius * CGFloat(rhexis)
            let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r,
                                                width: r * 2, height: r * 2))
            ctx.stroke(circle, with: .color(.cyan),
                       style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        }
    }

    /// Incisão principal, em amarelo. Com a largura do bisturi: um traço reto
    /// em escala sobre o limbo, com batentes nas duas pontas. Sem a largura:
    /// só a marca tracejada do meridiano. A medida não vai escrita aqui: com a
    /// incisão no meridiano do eixo alvo (o caso comum) ela cairia em cima do
    /// rótulo do eixo. Quem mostra o número é a tela (`IncisionGeometry.summary`).
    private func drawIncision(in ctx: inout GraphicsContext, center: CGPoint, meridianDeg: Double) {
        let color = Self.incisionColor

        guard let width = incisionWidthMM,
              let half = IncisionGeometry.halfAngleDeg(widthMM: width),
              let ends = IncisionGeometry.endpoints(center: center, limbusRadius: radius,
                                                    meridianDeg: meridianDeg, widthMM: width)
        else {
            var mark = Path()
            mark.move(to: AngleMath.point(center: center, radius: radius * 0.9, meridianDeg: meridianDeg))
            mark.addLine(to: AngleMath.point(center: center, radius: radius * 1.22, meridianDeg: meridianDeg))
            ctx.stroke(mark, with: .color(color), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
            return
        }

        // O corte: reto, de uma ponta à outra, como o bisturi faz.
        var cut = Path()
        cut.move(to: ends.start)
        cut.addLine(to: ends.end)
        ctx.stroke(cut, with: .color(color),
                   style: StrokeStyle(lineWidth: max(4, radius * 0.035), lineCap: .butt))

        // Batentes: onde a incisão começa e onde termina.
        for edgeDeg in [meridianDeg - half, meridianDeg + half] {
            var stop = Path()
            stop.move(to: AngleMath.point(center: center, radius: radius * 0.93, meridianDeg: edgeDeg))
            stop.addLine(to: AngleMath.point(center: center, radius: radius * 1.07, meridianDeg: edgeDeg))
            ctx.stroke(stop, with: .color(color), lineWidth: 2)
        }
    }
}
