import SwiftUI

/// Painel ao lado do formulário do resultado pós-operatório: o desvio entre o
/// eixo alvo e o eixo final da LIO, a marca manual e o cilindro residual.
///
/// Todo número aparece inteiro. O painel é estreito e baixo (perto de 350 por
/// 290 pt num iPhone 12 Pro), e um texto sem altura para quebrar a linha é
/// cortado com reticências. Por isso, quando não cabe, ele rola.
struct DeviationPanel: View {
    let targetAxisDeg: Double?
    let finalAxisDeg: Double
    /// `nil` = a cirurgia não foi marcada também à mão.
    let manualAxisDeg: Double?
    /// `nil` = refração ainda não medida.
    let residualCylinderD: Double?

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(spacing: 18) {
            if let target = targetAxisDeg {
                readings(target: target)
            } else {
                ContentUnavailableView("Sem eixo alvo",
                                       systemImage: "doc.richtext",
                                       description: Text("Defina o eixo alvo no Planejamento para calcular o desvio."))
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func readings(target: Double) -> some View {
        let deviation = AxisMath.signedDifferenceDeg(from: target, to: finalAxisDeg)
        let onGoal = abs(deviation) <= Validation.goalDeviationDeg

        Text(String(format: "Eixo alvo %.1f°  ·  LIO %.1f°", target, finalAxisDeg))
            .font(.title3.monospacedDigit())
            .foregroundStyle(.secondary)

        VStack(spacing: 4) {
            Text("Desvio app → LIO")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(String(format: "%+.1f°", deviation))
                .font(.system(size: 64, weight: .bold).monospacedDigit())
                .foregroundStyle(onGoal ? .green : .orange)
            Text(String(format: "meta ≤ %.0f° · perda estimada do efeito tórico ≈ %.0f %%",
                        Validation.goalDeviationDeg,
                        AxisMath.estimatedToricLossPercent(forDeviationDeg: deviation)))
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let manual = manualAxisDeg {
            let manualDeviation = AxisMath.signedDifferenceDeg(from: target, to: manual)
            Text(String(format: "Marca manual %.1f° → desvio %+.1f°", manual, manualDeviation))
                .font(.headline.monospacedDigit())
        }

        if let residual = residualCylinderD {
            Text("Cilindro residual \(Self.diopters(residual))")
                .font(.headline.monospacedDigit())
                .foregroundStyle(residual <= Validation.goalResidualCylinderD ? .green : .orange)
        }
    }

    /// Dioptrias com vírgula decimal, como na receita.
    static func diopters(_ value: Double) -> String {
        String(format: "%.2f D", value).replacingOccurrences(of: ".", with: ",")
    }
}
